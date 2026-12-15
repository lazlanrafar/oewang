import { fail, redirect, type Actions } from '@sveltejs/kit';

import {
	deleteAccount,
	readDeletionPlan,
	readMe,
	type WorkspaceDecision
} from '$lib/server/account';
import { ApiError } from '$lib/server/api';
import { clearSession } from '$lib/server/session';

import type { PageServerLoad } from './$types';

/**
 * Deleting the account (AUTH-15, D140), at a URL of its own because Google
 * Play links to it. Signed out, the guard in hooks.server.ts sends the
 * visitor to sign in with this address as `next`; signed in, it works with
 * or without a workspace, which is why the page resets past the account
 * layout (`+page@.svelte`): that layout needs a workspace and would send a
 * workspace-less session to `/sync` first.
 */
export const load: PageServerLoad = async ({ locals }) => {
	const [me, plan] = await Promise.all([
		readMe(locals.accessToken),
		readDeletionPlan(locals.accessToken)
	]);
	return {
		email: me.data?.user.email ?? '',
		workspaces: plan.data?.workspaces ?? []
	};
};

export const actions: Actions = {
	/**
	 * One decision per shared workspace the person owns, read from the form;
	 * the API checks each against what it listed and refuses the whole
	 * request if one is missing or names someone who is not a member. On
	 * success every token of the person is dead, so the cookies go too.
	 */
	default: async ({ request, locals, cookies }) => {
		const form = await request.formData();
		const decisions: WorkspaceDecision[] = [];
		for (const id of form.getAll('workspace').map(String)) {
			const action = String(form.get(`action_${id}`) ?? '');
			if (action === 'delete') decisions.push({ id, action });
			if (action === 'transfer') {
				decisions.push({ id, action, to_user_id: String(form.get(`to_${id}`) ?? '') });
			}
		}

		try {
			await deleteAccount(String(form.get('confirm') ?? ''), decisions, locals.accessToken);
		} catch (error) {
			if (error instanceof ApiError) return fail(error.status, { code: error.code });
			throw error;
		}

		clearSession(cookies);
		redirect(303, '/login?deleted=1');
	}
};
