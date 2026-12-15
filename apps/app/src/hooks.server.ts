/**
 * The auth guard.
 *
 * Verification happens twice on purpose. Here, so an unauthenticated visitor
 * is redirected without a round trip; and again in the API, which trusts
 * nothing this layer decides. See docs/security/auth.md#request-flow.
 */

import { redirect } from '@sveltejs/kit';
import type { Handle } from '@sveltejs/kit/hooks';

import { dev } from '$app/env';

import { api, ApiError } from '$lib/server/api';
import { accessAllowed, hostServes, isConsoleHost } from '$lib/server/console';
import { isCrossSiteForm } from '$lib/server/csrf';
import { securityHeaders } from '$lib/security-headers';
import {
	clearSession,
	readAccessToken,
	readRefreshToken,
	setSession,
	tokenHasWorkspace,
	type IssuedSession
} from '$lib/server/session';

/** Routes a signed-out visitor may see. Everything else needs a session. */
const PUBLIC_PREFIXES = [
	'/login',
	'/register',
	'/forgot-password',
	'/reset-password',
	// The design system renders primitives and reads no data. Its own load
	// returns 404 outside development.
	'/design-system',
	// Liveness, for the container health check. A health check that has to
	// log in is not one, and this route reads nothing.
	'/health',
	// MCP clients bring their own bearer token, checked by the API (D106).
	'/mcp',
	// OAuth for MCP connector apps: discovery, registration and the token
	// endpoint are called by apps, not people. The consent page,
	// `/oauth/authorize`, is not listed: it needs the person signed in.
	'/.well-known/oauth-',
	// Fetched by Apple for the iOS app's links and passkeys (D113).
	'/.well-known/apple-app-site-association',
	// Fetched by Google for the Android app's links and passkeys (D119).
	'/.well-known/assetlinks.json',
	'/oauth/register',
	'/oauth/token'
];

function isPublic(pathname: string): boolean {
	return PUBLIC_PREFIXES.some((prefix) => pathname.startsWith(prefix));
}

/**
 * Routes a signed-in person may see before they have a workspace (D109):
 * the check page, creating one, joining one by invitation, signing out, and
 * deleting the account (AUTH-15), which needs no workspace to do.
 */
const ONBOARDING_PREFIXES = [
	'/sync',
	'/workspace-create',
	'/accept-invite',
	'/logout',
	'/account/delete'
];

function isOnboarding(pathname: string): boolean {
	return ONBOARDING_PREFIXES.some((prefix) => pathname.startsWith(prefix));
}

/**
 * One rotation per refresh token. The API treats a second use of a refresh
 * token as theft and revokes the whole family, so parallel requests (several
 * uploads, two tabs, a preload and its click) must share the first one's
 * result. It is kept a few seconds after it settles, for a request that
 * left the browser with the old cookie just before the new one arrived.
 *
 * shortcut: module state dedupes within one app process only, move it to a
 * shared store if the app ever runs more than one replica.
 */
const refreshes = new Map<string, Promise<IssuedSession | null>>();
const REFRESH_REUSE_MS = 10_000;

function refreshOnce(refreshToken: string): Promise<IssuedSession | null> {
	const shared = refreshes.get(refreshToken);
	if (shared) return shared;

	const pending = api<IssuedSession>({
		method: 'POST',
		path: '/v1/auth/refresh',
		body: { refresh_token: refreshToken }
	}).then((result) => result.data);
	refreshes.set(refreshToken, pending);
	const forget = () => setTimeout(() => refreshes.delete(refreshToken), REFRESH_REUSE_MS);
	pending.then(forget, forget);
	return pending;
}

export const handle: Handle = async ({ event, resolve }) => {
	const { cookies, url } = event;

	// First, before any cookie is read: SvelteKit's own check is off so the
	// OAuth token endpoint can be exempt (src/lib/server/csrf.ts).
	if (isCrossSiteForm(event.request, url)) {
		return new Response(`Cross-site ${event.request.method} form submissions are forbidden`, {
			status: 403
		});
	}

	// The console lives on its own host, and only there (CSL-1, D124). Both
	// checks come before any cookie is read, so a refused request never
	// starts a refresh.
	const onConsole = isConsoleHost(url.host);
	// The console host's front door is the console itself.
	if (onConsole && url.pathname === '/') redirect(303, '/console');
	if (!hostServes(onConsole, url.pathname)) {
		return new Response('Not found', { status: 404 });
	}
	if (onConsole && !(await accessAllowed(event.request.headers))) {
		return new Response('Forbidden', { status: 403 });
	}

	let accessToken = readAccessToken(cookies);

	// The access token lasts fifteen minutes, so an ordinary session spends
	// most of its life here: refresh transparently rather than bouncing the
	// user to a login form every quarter of an hour.
	if (!accessToken) {
		const refreshToken = readRefreshToken(cookies);
		if (refreshToken) {
			try {
				const session = await refreshOnce(refreshToken);
				if (session) {
					setSession(cookies, session);
					accessToken = session.access_token;
				}
			} catch (error) {
				if (!(error instanceof ApiError)) throw error;
				// Revoked, expired or reused is a 401, and a session whose workspace
				// dropped the user is NOT_A_MEMBER: both end in signing in again.
				// Anything else (a 5xx, a rate limit, a crypto hiccup) is transient,
				// so the cookies stay and the next request tries again.
				if (
					(error.status === 401 && !error.code.startsWith('CRYPTO_')) ||
					error.code === 'NOT_A_MEMBER'
				) {
					clearSession(cookies);
				}
			}
		}
	}

	event.locals.accessToken = accessToken;

	if (!accessToken && !isPublic(url.pathname)) {
		// Carry where they were going, so signing in lands them there.
		const target = url.pathname + url.search;
		redirect(303, `/login?next=${encodeURIComponent(target)}`);
	}

	if (accessToken && (url.pathname === '/login' || url.pathname === '/register')) {
		redirect(303, onConsole ? '/console' : '/sync');
	}

	// Everything else in the app reads a workspace. A session without one
	// goes to the check page, which sends it on to create one, and back here
	// afterwards (D109).
	// The console reads across workspaces and needs none of its own.
	if (
		accessToken &&
		!onConsole &&
		!isPublic(url.pathname) &&
		!isOnboarding(url.pathname) &&
		!tokenHasWorkspace(accessToken)
	) {
		redirect(303, `/sync?next=${encodeURIComponent(url.pathname + url.search)}`);
	}

	const response = await resolve(event);

	// The Content-Security-Policy is issued by SvelteKit itself, configured
	// in vite.config.ts, because only it can nonce its own inline bootstrap
	// script. Setting it here instead blocks that script and the app stops
	// hydrating without any visible error (SEC-15).
	//
	// The rest are plain headers with nothing for SvelteKit to sign. Their
	// values live in $lib/security-headers beside the CSP directives, so
	// one file answers what this app sends and one test snapshots it.
	for (const [name, value] of Object.entries(securityHeaders(!dev))) {
		response.headers.set(name, value);
	}

	return response;
};
