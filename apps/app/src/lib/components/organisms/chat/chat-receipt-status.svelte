<script lang="ts" module>
	export type ReceiptStatus = 'reading' | 'queued' | 'failed';
</script>

<script lang="ts">
	/**
	 * The conversation's side of a receipt the queue is reading (OEW-135, OEW-142).
	 *
	 * A photo sent with no words starts no turn, and auto-save takes up to a
	 * minute, so this line shows progress while the queue reads and saves it,
	 * or offers manual entry and retry when a receipt cannot be saved.
	 */
	import { messageForCode } from '$lib/errors.js';
	import { t } from '$lib/i18n';
	import { isReceiptRetryable } from '$lib/receipt.js';

	import { Button } from '../../atoms/button/index.js';
	import { Spinner } from '../../atoms/spinner/index.js';

	let {
		status,
		code = null,
		feature,
		onManualEntry,
		onRetry
	}: {
		status: ReceiptStatus;
		code?: string | null;
		feature?: string;
		onManualEntry?: () => void;
		onRetry?: () => void;
	} = $props();

	const text = $derived(
		status === 'failed'
			? messageForCode(code ?? 'AI_UNAVAILABLE', feature)
			: status === 'queued'
				? t('chat.receipt_status_queued')
				: t('chat.receipt_status_reading')
	);

	const canRetry = $derived(status === 'failed' && onRetry !== undefined && isReceiptRetryable(code));
</script>

<div class="space-y-2" role={status === 'failed' ? 'alert' : 'status'} aria-live="polite">
	<p
		class="text-body flex items-center gap-2 {status === 'failed'
			? 'text-destructive'
			: 'text-subtle'}"
	>
		{#if status === 'reading'}
			<Spinner size={16} />
		{/if}
		{text}
	</p>

	{#if status === 'failed' && (onManualEntry || canRetry)}
		<div class="flex flex-wrap gap-2">
			{#if onManualEntry}
				<Button type="button" size="sm" variant="outline" onclick={onManualEntry}>
					{t('receipt.manual_entry')}
				</Button>
			{/if}
			{#if canRetry}
				<Button type="button" size="sm" variant="outline" onclick={onRetry}>
					{t('common.retry')}
				</Button>
			{/if}
		</div>
	{/if}
</div>
