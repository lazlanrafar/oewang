import { fail, redirect } from '@sveltejs/kit';

import { readMe, switchWorkspace } from '$lib/server/account';
import { ApiError } from '$lib/server/api';
import { setSession } from '$lib/server/session';
import { acceptInvite } from '$lib/server/workspaces';

import type { Actions, PageServerLoad } from './$types';

/**
 * Where an invitation email lands (WS-3).
 *
 * Signed out, the guard in hooks.server.ts has already sent the visitor to
 * sign in with this address as `next`, so they come back here. Signed in,
 * the page asks them to join; joining accepts the invitation and moves the
 * session into the workspace it was for, the way creating one does. Only
 * the address the invitation was sent to may accept it; anyone else sees
 * why it did not work.
 *
 * Accepting is a POST action, not the load: a GET must change nothing, or a
 * link prefetcher, a mail scanner or a cross-site `<img>` could join the
 * signed-in reader to a workspace and switch their session without asking.
 * The action is covered by the cross-site form check in hooks.server.ts.
 *
 * Reachable without a workspace (D109): accepting is how someone who has
 * just signed up joins the workspace they were invited to.
 */
export const load: PageServerLoad = async ({ url, locals }) => {
	const token = url.searchParams.get('token') ?? '';
	if (!token) return { error: 'missing' as const, email: '' };

	const me = await readMe(locals.accessToken);
	return { error: null, email: me.data?.user.email ?? '' };
};

export const actions: Actions = {
	default: async ({ url, locals, cookies }) => {
		const token = url.searchParams.get('token') ?? '';
		if (!token) return fail(400, { error: 'missing' as const });

		try {
			const accepted = await acceptInvite(token, locals.accessToken);
			const session = await switchWorkspace(accepted.data!.workspace_id, locals.accessToken);
			if (session.data) setSession(cookies, session.data);
		} catch (error) {
			if (error instanceof ApiError) return fail(error.status, { error: 'invalid' as const });
			throw error;
		}

		redirect(303, '/overview');
	}
};
