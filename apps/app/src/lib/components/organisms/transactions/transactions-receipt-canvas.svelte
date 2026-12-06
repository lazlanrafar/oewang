<script lang="ts">
	/**
	 * Auto-save status panel for a receipt uploaded on the web (OEW-142).
	 *
	 * Enqueues the vault file immediately via `/transactions/receipt` (no long
	 * blocking HTTP request that a proxy can cut off) and polls the job until
	 * the API saves the expense or reports a refusal that needs manual entry.
	 */
	import { messageForCode } from '$lib/errors.js';
	import { t } from '$lib/i18n';
	import {
		fetchReceiptJobs,
		isReceiptRetryable,
		scanReceipt,
		type ReceiptJobState
	} from '$lib/receipt.js';

	import { Button } from '../../atoms/button/index.js';
	import { Spinner } from '../../atoms/spinner/index.js';

	const POLL_MS = 2000;

	let {
		fileId,
		sessionId,
		initialJob = null,
		onCancel,
		onManualEntry,
		onSaved
	}: {
		/** The vault file the panel is open on, or null while it is closed. */
		fileId: string | null;
		/** Optional chat session id so the queue posts the saved card there. */
		sessionId?: string;
		/** Already-known job state from the server load, avoiding a duplicate enqueue. */
		initialJob?: ReceiptJobState | null;
		onCancel: () => void;
		/** Give up on auto-save and type it by hand, image still attached. */
		onManualEntry: () => void;
		/** Fired once the queue saves the expense. */
		onSaved?: (transactionId: string, jobId: string) => void;
	} = $props();

	let job = $state<ReceiptJobState | null>(null);
	let refusal = $state<{ code: string; feature?: string } | null>(null);
	let requestedFor = '';
	let notifiedSavedFor = '';

	$effect(() => {
		const id = fileId;
		if (id === null) {
			requestedFor = '';
			notifiedSavedFor = '';
			job = null;
			refusal = null;
			return;
		}
		if (requestedFor === id) return;
		requestedFor = id;
		notifiedSavedFor = '';
		if (initialJob && initialJob.vault_file_id === id) {
			job = initialJob;
			refusal = null;
			if (initialJob.status === 'done' && initialJob.transaction_id) {
				notifySaved(id, initialJob.transaction_id, initialJob.id);
			}
			return;
		}
		void start(id);
	});

	$effect(() => {
		const id = fileId;
		const current = job;
		if (!id || !current || (current.status !== 'pending' && current.status !== 'processing')) {
			return;
		}

		let stopped = false;
		const timer = setInterval(async () => {
			if (stopped) return;
			const rows = await fetchReceiptJobs([id], fetch);
			if (stopped) return;
			const found = rows.find((row) => row.vault_file_id === id);
			if (!found) return;
			job = found;
			if (found.status === 'done' && found.transaction_id) {
				notifySaved(id, found.transaction_id, found.id);
			}
		}, POLL_MS);

		return () => {
			stopped = true;
			clearInterval(timer);
		};
	});

	function notifySaved(id: string, transactionId: string, jobId: string) {
		if (notifiedSavedFor === id) return;
		notifiedSavedFor = id;
		onSaved?.(transactionId, jobId);
	}

	async function start(id: string) {
		job = null;
		refusal = null;

		const outcome = await scanReceipt(id, { sessionId }, fetch);
		if (requestedFor !== id) return;

		if (outcome.ok) {
			job = outcome.job;
			if (outcome.job.status === 'done' && outcome.job.transaction_id) {
				notifySaved(id, outcome.job.transaction_id, outcome.job.id);
			}
		} else {
			refusal = { code: outcome.code, feature: outcome.feature };
		}
	}

	const failureCode = $derived(refusal?.code ?? (job?.status === 'failed' ? job.code : null));
	const failureFeature = $derived(refusal?.feature);
	const isQueuedRetry = $derived(job?.status === 'pending' && Boolean(job.code));
	const canRetry = $derived(failureCode !== null && isReceiptRetryable(failureCode));
</script>

{#if failureCode}
	<div class="space-y-4 px-6 py-6">
		<p class="text-destructive text-small" role="alert">
			{messageForCode(failureCode, failureFeature)}
		</p>
		<div class="flex flex-wrap gap-2">
			<Button type="button" variant="outline" onclick={onManualEntry}>
				{t('receipt.manual_entry')}
			</Button>
			{#if canRetry}
				<Button type="button" variant="outline" onclick={() => fileId && start(fileId)}>
					{t('common.retry')}
				</Button>
			{/if}
		</div>
	</div>
{:else if isQueuedRetry}
	<div class="space-y-4 px-6 py-6" role="status">
		<p class="text-small font-medium">{t('receipt.queued_title')}</p>
		<p class="text-subtle text-small">{t('receipt.queued_body')}</p>
		<div class="flex flex-wrap gap-2">
			<Button type="button" variant="outline" onclick={onManualEntry}>
				{t('receipt.manual_entry')}
			</Button>
			<Button type="button" variant="outline" onclick={onCancel}>
				{t('receipt.queued_close')}
			</Button>
		</div>
	</div>
{:else}
	<div class="flex items-center gap-2 px-6 py-6" role="status" aria-live="polite">
		<Spinner size={16} />
		<p class="text-subtle text-small">{t('chat.receipt_status_reading')}</p>
	</div>
{/if}
