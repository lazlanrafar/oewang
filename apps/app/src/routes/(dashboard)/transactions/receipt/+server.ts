import { error, json } from '@sveltejs/kit';

import { ApiError } from '$lib/server/api';
import { queueReceipt, receiptJobs } from '$lib/server/receipts';

import type { RequestHandler } from './$types';

/**
 * Queue an uploaded receipt for immediate auto-save (OEW-142).
 *
 * The file is already in the vault (D23). Enqueuing immediately into
 * `receipt_jobs` returns in milliseconds so no browser, proxy or server
 * timeout cuts off a long OCR read, and the API's worker saves the expense
 * once (avoiding duplicates) and posts the saved table into `session_id`.
 */
export const POST: RequestHandler = async ({ locals, request }) => {
	const body = (await request.json().catch(() => null)) as {
		vault_file_id?: unknown;
		session_id?: unknown;
	} | null;
	const fileId = typeof body?.vault_file_id === 'string' ? body.vault_file_id.trim() : '';
	const sessionId =
		typeof body?.session_id === 'string' && body.session_id.trim() !== ''
			? body.session_id.trim()
			: undefined;

	if (fileId === '') error(400, 'VALIDATION_FAILED');

	try {
		const queued = await queueReceipt(fileId, locals.accessToken, {
			sessionId,
			immediate: true
		});
		return json(queued.data, { status: 202 });
	} catch (failure) {
		if (failure instanceof ApiError) {
			error(failure.status, failure.code, { feature: failure.feature });
		}
		// Never leak an unmapped 500 "Internal Error" as "Something went wrong".
		error(503, 'AI_UNAVAILABLE');
	}
};

/**
 * Current receipt job status for one or more vault files, polled while a
 * receipt is being read and saved.
 */
export const GET: RequestHandler = async ({ locals, url }) => {
	const raw = url.searchParams.get('files') ?? '';
	const ids = raw
		.split(',')
		.map((id) => id.trim())
		.filter(Boolean);

	if (ids.length === 0) return json([]);

	try {
		const found = await receiptJobs(ids, locals.accessToken);
		return json(found.data ?? []);
	} catch (failure) {
		if (failure instanceof ApiError) {
			error(failure.status, failure.code, { feature: failure.feature });
		}
		error(503, 'AI_UNAVAILABLE');
	}
};
