<script lang="ts">
	/**
	 * One conversation, with the live turn (US-028, US-031, US-031b).
	 *
	 * The stored messages arrive from the server load, so a reload shows the
	 * conversation without this code running at all. What is added here is
	 * the turn in flight: the question appears at once, the tools the model
	 * reaches for appear as progress, the answer grows as tokens arrive, and
	 * the stop button ends it.
	 *
	 * The browser never talks to the API (D5). `/chat/stream` beside this
	 * route is the only hop it knows about.
	 *
	 * The answer renders as plain text while it arrives and as Markdown once
	 * the turn ends: half a table is not a table. The rendering itself is
	 * `$lib/markdown`, which never parses raw HTML (SEC-11), and what it
	 * renders as an entity link is dispatched by `openEntity` below.
	 *
	 * The canvas is the other half of this page (D31, CHAT-13). A receipt
	 * dropped into the composer opens a side panel holding the real
	 * confirmation sheet, and this column animates its own margin so it
	 * reflows beside it instead of being covered. What is open lives in
	 * `?canvas=` and `?id=`, so a reload reopens it (UI-8).
	 *
	 * The canvas also holds the analyses (D88): the API sends each one on the
	 * stream right after its tool's result, and the panel opens on it while
	 * the answer is still arriving. They are stored on the message, so the
	 * tabs and a reload find them again.
	 *
	 * The layout is the old app's (D87): a header with the way back, the
	 * column in the middle, and the composer floating at the bottom with the
	 * conversation list behind its history button.
	 */
	import { deserialize, enhance, type SubmitFunction } from '$app/forms';
	import { goto, invalidate, invalidateAll } from '$app/navigation';
	import { page } from '$app/state';
	import { getContext, onMount, tick } from 'svelte';

	import { toast } from 'svelte-sonner';

	import { artifactsOf } from '$lib/artifacts';
	import { canvasParams, isArtifactCanvas, readCanvas, type CanvasKind } from '$lib/canvas';
	import { takeHandoff } from '$lib/chat-handoff';
	import {
		advance,
		IDLE_TURN,
		isActive,
		readFrames,
		toolsRunning,
		turnPhase,
		visibleText,
		type Turn
	} from '$lib/chat-stream';
	import {
		CHAT_HISTORY,
		toMessageItem,
		type ChatHistoryContext,
		type MessageItem
	} from '$lib/chat';
	import type { EntityTarget } from '$lib/chat-entities';
	import { invalidateForToolCalls } from '$lib/chat-invalidation';
	import { toolLabel } from '$lib/chat-tools';
	import {
		ArtifactCanvas,
		ArtifactTabs,
		artifactKindTitle,
		ChatCanvas,
		ChatDock,
		ChatHeader,
		ChatHistory,
		ChatInput,
		ChatMessages,
		ChatReceiptSaved,
		ChatReceiptStatus,
		ChatSuggestions,
		type ReceiptStatus
	} from '$lib/components/organisms/chat';
	import {
		emptyDraft,
		ReceiptCanvas,
		TransactionFormSheet,
		type TransactionDraft
	} from '$lib/components/organisms/transactions';
	import * as Dialog from '$lib/components/atoms/dialog';
	import { FilePreview } from '$lib/components/molecules/file-preview';
	import { filePreview } from '$lib/files';
	import type { UploadedFile } from '$lib/components/molecules/file-dropzone';
	import * as Empty from '$lib/components/molecules/empty';
	import FileX from '@lucide/svelte/icons/file-x';
	import { messageForCode, readRefusal } from '$lib/errors';
	import { t } from '$lib/i18n';
	import { pageTitle } from '$lib/page-title';
	import {
		fetchReceiptJobs,
		scanReceipt,
		type ReceiptJobState
	} from '$lib/receipt';
	import { rangeLabel } from '$lib/reports';
	import { receiptCard } from '$lib/transaction-card';
	import type { ChatRole } from '$lib/server/chat';
	import { writeParams } from '$lib/url-state';
	import { featureGate } from '$lib/workspace-data.svelte';

	let { data } = $props();

	const chatHistory = getContext<ChatHistoryContext>(CHAT_HISTORY);
	/** The composer turns itself off without `chat`; the suggestions follow (PLN-7). */
	const gate = featureGate();
	const chatOff = $derived(gate('chat'));

	let draft = $state('');
	/** The files the next turn carries, already in the vault (VLT-1). */
	let attached = $state<UploadedFile[]>([]);
	let turn = $state<Turn>(IDLE_TURN);
	/** The question, shown before the server has a row for it. */
	let asked = $state<MessageItem | null>(null);
	/** One clock reading per turn, so the timestamps do not tick per token. */
	let startedAt = $state('');
	let foot = $state<HTMLDivElement | null>(null);
	/** The attachment the reader asked to see, from a chip or a `#file:` link. */
	let openFileId = $state<string | null>(null);

	let abort: AbortController | null = null;
	let storedBefore = $state(0);

	/**
	 * The tool calls already acted on, by id (D32, CHAT-12).
	 *
	 * It survives the whole conversation rather than the turn: the stream
	 * hands the same call back on every event that follows it, and a second
	 * invalidation buys nothing.
	 */
	const invalidated = new Set<string>();

	const stored = $derived(data.conversation.messages.map((message) => toMessageItem(message)));

	/*
	 * The answer so far: what the model has said, minus the narration the
	 * suppression rule holds back while tools run (CHAT-14), plus the tools
	 * themselves. It appears with the first of either rather than as an
	 * empty bubble; until then the status line says what is happening.
	 */
	const answering = $derived.by(() => {
		const text = visibleText(turn);
		// While the turn works the answer exists even when empty, so its
		// activity lines ("Thinking", each tool) have somewhere to live.
		if (text === '' && turn.toolCalls.length === 0 && !isActive(turn)) return null;

		return { ...local('assistant', text, 'turn-assistant'), toolCalls: turn.toolCalls };
	});

	/*
	 * The question shows from the local copy only until the server has it.
	 * The page's load can run mid-turn, when an analysis opens the canvas and
	 * the URL changes, and the API stored the question when the turn began;
	 * showing both would put the question on screen twice.
	 */
	const askedPending = $derived(
		asked !== null && data.conversation.messages.length <= storedBefore
	);

	/*
	 * The same for the answer: the API stores it when the turn ends, and the
	 * refresh that brings it lands a moment before `settle` drops the local
	 * copy. Two copies of one answer would also mean two copies of each
	 * analysis it made.
	 */
	const answeringPending = $derived(data.conversation.messages.length < storedBefore + 2);

	const messages = $derived([
		...stored,
		...(askedPending && asked ? [asked] : []),
		...(answering && answeringPending ? [answering] : [])
	]);

	const status = $derived(statusLabel(turn));

	/** The file the dialog is showing, if this conversation still has it. */
	const openFile = $derived(openFileId ? (data.files[openFileId] ?? null) : null);

	function local(role: ChatRole, content: string, id: string): MessageItem {
		return toMessageItem({ id, role, content, created_at: startedAt });
	}

	function statusLabel(current: Turn): string {
		// A running tool is more informative than "Answering", and this line
		// is the conversation's live region, so it is what gets announced.
		if (isActive(current) && toolsRunning(current)) {
			const running = current.toolCalls.find((call) => call.status === 'running');
			if (running) return toolLabel(running.name);
		}

		if (current.status === 'sending') return t('chat.status_sending');
		if (current.status === 'streaming') return t('chat.status_streaming');
		if (current.status === 'stopped') return t('chat.status_stopped');
		return '';
	}

	/* Follow the answer down as it grows. */
	$effect(() => {
		// Read what changes, so the effect runs per token.
		void turn.text;
		void turn.toolCalls.length;
		void messages.length;
		foot?.scrollIntoView({ block: 'end', behavior: 'auto' });
	});

	/*
	 * A tool write leaves the rest of the app stale, and there is no
	 * realtime channel to fix it with (D32). Each successful call drops its
	 * keys here once, and SvelteKit reruns whatever load declared them.
	 */
	$effect(() => {
		const calls = turn.toolCalls;
		void invalidateForToolCalls(calls, invalidated, invalidate);
	});

	async function send(message: string) {
		if (isActive(turn)) return;

		const carrying = attached;
		if (message === '' && carrying.length === 0) return;

		startedAt = new Date().toISOString();
		asked = {
			...local('user', message, 'turn-user'),
			files: carrying.map((file) => ({ id: file.id, name: file.name, type: file.type }))
		};
		draft = '';
		attached = [];
		storedBefore = data.conversation.messages.length;

		if (message === '') {
			await storeFiles(carrying);
			return;
		}

		turn = advance(turn, { kind: 'send' });
		abort = new AbortController();

		try {
			const response = await fetch('/chat/stream', {
				method: 'POST',
				headers: { 'content-type': 'application/json' },
				body: JSON.stringify({
					session_id: data.conversation.id,
					message,
					attachment_ids: carrying.map((file) => file.id)
				}),
				signal: abort.signal
			});

			if (!response.ok || !response.body) {
				// A refusal before the stream opens says why, a plan's above all.
				const code = response.ok ? 'STREAM_FAILED' : (await readRefusal(response)).code;
				turn = advance(turn, { kind: 'failed', code });
				return;
			}

			await read(response.body);
		} catch {
			// An abort lands here too, and is not a failure: the stop button
			// has already moved the turn, and `advance` ignores what follows.
			turn = advance(turn, { kind: 'failed', code: 'STREAM_FAILED' });
		} finally {
			abort = null;
			await settle();
		}
	}

	/**
	 * Files with no words start no turn (OEW-135) and auto-save directly like
	 * Telegram (OEW-142). Each uploaded receipt is enqueued immediately with
	 * this session's id so the API saves it and posts the saved table here.
	 */
	async function storeFiles(files: UploadedFile[]) {
		const form = new FormData();
		form.set('session_id', data.conversation.id);
		for (const file of files) form.append('attachment_ids', file.id);

		const result = await postChatAction('files', form);
		if (result?.type !== 'success') {
			const code = result?.type === 'failure' ? String(result.data?.code ?? '') : '';
			turn = { ...IDLE_TURN, status: 'failed', errorCode: code || 'STREAM_FAILED' };
			await settle();
			return;
		}

		await settle();
		for (const file of files) {
			void startReceiptAutoSave(file.id);
		}
	}

	/**
	 * One of `/chat`'s actions, posted the way `use:enhance` would. Null
	 * when the request itself failed.
	 */
	async function postChatAction(name: 'files' | 'card', form: FormData) {
		try {
			const response = await fetch(`/chat?/${name}`, {
				method: 'POST',
				headers: { 'x-sveltekit-action': 'true' },
				body: form
			});
			return deserialize(await response.text());
		} catch {
			return null;
		}
	}

	/** Frames in, turn out. Nothing waits for the stream to finish. */
	async function read(body: ReadableStream<Uint8Array>) {
		const reader = body.getReader();
		const decoder = new TextDecoder();
		let buffer = '';

		for (;;) {
			const { done, value } = await reader.read();
			if (done) break;

			buffer += decoder.decode(value, { stream: true });
			const chunk = readFrames(buffer);
			buffer = chunk.rest;

			for (const frame of chunk.frames) turn = advance(turn, { kind: 'frame', frame });
		}
	}

	function stop() {
		turn = advance(turn, { kind: 'stop' });
		// Dropping the connection is what reaches the API: it stops
		// generating and keeps the partial reply (CHAT-9).
		abort?.abort();
	}

	/**
	 * Hand the turn back to the server.
	 *
	 * The API persists both messages, including a reply that was stopped
	 * part way, so the stored conversation is the truth and the local copies
	 * go. They stay if the refresh brought nothing new. A failed turn keeps
	 * its error either way: the stored question can arrive without an answer,
	 * and the reader still needs to know the answer is not coming.
	 */
	async function settle() {
		const before = storedBefore;
		await invalidateAll();

		if (data.conversation.messages.length > before) {
			asked = null;
			// The API stores the question even when the turn fails, so a
			// longer list is not success: a failure keeps its error on screen.
			turn =
				turn.status === 'failed'
					? { ...IDLE_TURN, status: 'failed', errorCode: turn.errorCode }
					: IDLE_TURN;
		}
	}

	/**
	 * Open what an entity link points at (D33, CHAT-11).
	 *
	 * The target is decided by `$lib/chat-entities`, which refuses anything
	 * that would leave this app. Everything here is an ordinary client-side
	 * navigation to a page of ours, except a file, which the dialog below
	 * shows without leaving the conversation.
	 */
	function openEntity(target: EntityTarget) {
		if (target.kind === 'file') {
			openFileId = target.id;
			return;
		}

		void goto(target.href);
	}

	async function copy(message: MessageItem) {
		try {
			await navigator.clipboard.writeText(message.content);
			toast.success(t('chat.copied'));
		} catch {
			// Clipboard access is refused outside a secure context and in
			// some privacy modes. Saying so beats a button that does nothing.
			toast.error(t('chat.copy_failed'));
		}
	}

	/**
	 * Ask the last question again.
	 *
	 * A new turn rather than a rewrite: nothing in the API replaces an
	 * assistant message, and quietly dropping the previous answer would
	 * lose a reply the user may still want to compare against.
	 */
	function regenerate() {
		// A message of files alone asked nothing (OEW-135).
		const previous = [...messages]
			.reverse()
			.find((message) => message.role === 'user' && message.content !== '');
		if (previous) void send(previous.content);
	}

	// --------------------------------------------------------- the canvas

	/**
	 * What the panel is showing, read from the URL (D31, CHAT-13).
	 *
	 * `?canvas=receipt&id=…` is the confirmation sheet over a parsed
	 * receipt; `?canvas=transaction&id=…` is the real transaction form with
	 * that file attached, which is where an unreadable image lands (AI-3).
	 * Both survive a reload, which is the point of putting them here.
	 */
	const canvas = $derived(readCanvas(page.url));

	let confirming = $state(false);

	const baseCurrency = $derived(data.me.workspace.currency_code);
	const accountItems = $derived(
		data.wallets.map((wallet) => ({ id: wallet.id, label: wallet.name }))
	);
	const categoryItems = $derived(
		data.categories.map((category) => ({ id: category.id, label: category.name }))
	);
	const walletCurrencies = $derived(
		Object.fromEntries(data.wallets.map((wallet) => [wallet.id, wallet.currency_code]))
	);

	const openCanvas = (kind: CanvasKind, id: string) =>
		writeParams(canvasParams({ kind, id }), { push: true });

	/** Every analysis in the conversation, for the tabs and the toggles. */
	const artifacts = $derived(artifactsOf(messages));
	const activeArtifact = $derived(
		isArtifactCanvas(canvas) ? (artifacts.find((entry) => entry.id === canvas.id) ?? null) : null
	);

	/*
	 * A new analysis opens the panel as it arrives, as the old canvas did.
	 * Once per call: closing it is the reader's decision, and the stream
	 * handing the same call back on every later event must not undo it.
	 */
	const opened = new Set<string>();

	$effect(() => {
		for (const call of turn.toolCalls) {
			if (!call.artifact || opened.has(call.id)) continue;
			opened.add(call.id);
			void openCanvas(call.artifact.kind, call.id);
		}
	});

	function openArtifact(id: string) {
		const entry = artifacts.find((candidate) => candidate.id === id);
		if (!entry) return;
		if (canvas?.id === id) void closeCanvas();
		else void openCanvas(entry.kind, id);
	}

	/*
	 * A question asked on the overview, sent as this page mounts (D87).
	 * Files first, so the receipt panel opens for them as it would have here.
	 */
	onMount(async () => {
		const handoff = takeHandoff(data.conversation.id);
		if (!handoff) return;

		if (handoff.files.length > 0) attached = handoff.files;
		await tick();
		if (handoff.message || handoff.files.length > 0) void send(handoff.message);
	});

	function closeCanvas() {
		canvasError = null;
		return writeParams(canvasParams(null), { push: true });
	}

	/** The manual form behind `?canvas=transaction`, with the file on it. */
	let manualDraft = $state<TransactionDraft>(emptyDraft());
	let manualAttachments = $state<UploadedFile[]>([]);

	$effect(() => {
		if (canvas?.kind !== 'transaction') return;

		const wallet = data.wallets.find((candidate) => candidate.is_default) ?? data.wallets[0];
		manualDraft = emptyDraft(wallet?.id ?? '', wallet?.currency_code ?? baseCurrency, '');

		const file = data.canvasFile;
		manualAttachments = file
			? [{ id: file.id, name: file.name, type: file.type, size: file.size }]
			: [];
	});

	const manualWalletCurrency = $derived(walletCurrencies[manualDraft.accountId] ?? baseCurrency);

	/**
	 * Live auto-save state per vault file id, seeded from the server load so a
	 * reload keeps showing progress until the saved table lands (OEW-142).
	 */
	let liveJobs = $state<Record<string, ReceiptJobState>>({});
	let receiptRefusals = $state<Record<string, { code: string; feature?: string }>>({});
	const seenJobIds = new Set<string>();

	const receiptJobsByFile = $derived.by(() => {
		const merged: Record<string, ReceiptJobState> = {};
		for (const job of data.receiptJobs ?? []) merged[job.vault_file_id] = job;
		for (const [fileId, job] of Object.entries(liveJobs)) merged[fileId] = job;
		return merged;
	});

	const allCards = $derived(
		messages.flatMap((message) =>
			message.toolCalls.flatMap((call) => (call.card ? [call.card] : []))
		)
	);

	async function markReceiptJobSeen(jobId: string) {
		if (!jobId || seenJobIds.has(jobId)) return;
		seenJobIds.add(jobId);
		await fetch('/receipts/seen', {
			method: 'POST',
			headers: { 'content-type': 'application/json' },
			body: JSON.stringify({ ids: [jobId] })
		}).catch(() => {});
	}

	async function startReceiptAutoSave(fileId: string) {
		if (data.me.role === 'member') {
			receiptRefusals = { ...receiptRefusals, [fileId]: { code: 'INSUFFICIENT_ROLE' } };
			return;
		}
		const { [fileId]: _drop, ...restRefusals } = receiptRefusals;
		receiptRefusals = restRefusals;

		const outcome = await scanReceipt(fileId, { sessionId: data.conversation.id }, fetch);
		if (outcome.ok) {
			liveJobs = { ...liveJobs, [fileId]: outcome.job };
			if (outcome.job.status === 'done') {
				await markReceiptJobSeen(outcome.job.id);
				await invalidateAll();
			}
		} else {
			receiptRefusals = {
				...receiptRefusals,
				[fileId]: { code: outcome.code, feature: outcome.feature }
			};
		}
	}

	const activeReceiptFileIds = $derived(
		Object.values(receiptJobsByFile)
			.filter((job) => job.status === 'pending' || job.status === 'processing')
			.map((job) => job.vault_file_id)
	);

	$effect(() => {
		const ids = activeReceiptFileIds;
		if (ids.length === 0) return;

		let stopped = false;
		const timer = setInterval(async () => {
			if (stopped) return;
			const rows = await fetchReceiptJobs(ids, fetch);
			if (stopped || rows.length === 0) return;

			let finished = false;
			const next = { ...liveJobs };
			for (const row of rows) {
				next[row.vault_file_id] = row;
				if (row.status === 'done') {
					finished = true;
					void markReceiptJobSeen(row.id);
				} else if (row.status === 'failed') {
					void markReceiptJobSeen(row.id);
				}
			}
			liveJobs = next;
			if (finished) await invalidateAll();
		}, 2000);

		return () => {
			stopped = true;
			clearInterval(timer);
		};
	});

	/**
	 * The newest unfinished or refused receipt in the conversation, shown as a
	 * status line under its files-only message until the saved card replaces it.
	 */
	const receiptNote = $derived.by((): {
		messageId: string;
		fileId: string;
		status: ReceiptStatus;
		code?: string | null;
		feature?: string;
	} | null => {
		for (let index = messages.length - 1; index >= 0; index -= 1) {
			const message = messages[index];
			if (message.role !== 'user' || message.content !== '' || message.files.length === 0) continue;

			for (const file of [...message.files].reverse()) {
				if (receiptCard(allCards, file.id)) continue;
				const refusal = receiptRefusals[file.id];
				if (refusal) {
					return {
						messageId: message.id,
						fileId: file.id,
						status: 'failed',
						code: refusal.code,
						feature: refusal.feature
					};
				}
				const job = receiptJobsByFile[file.id];
				if (!job) continue;
				if (job.status === 'failed') {
					return { messageId: message.id, fileId: file.id, status: 'failed', code: job.code };
				}
				if (job.status === 'pending' && job.code) {
					return { messageId: message.id, fileId: file.id, status: 'queued' };
				}
				if (job.status === 'pending' || job.status === 'processing') {
					return { messageId: message.id, fileId: file.id, status: 'reading' };
				}
			}
		}
		return null;
	});

	/** A receipt's chip opens its panel, and closes it when it is showing (UI-8). */
	function toggleReceipt(fileId: string) {
		if (canvas?.kind === 'receipt' && canvas.id === fileId) void closeCanvas();
		else void openCanvas('receipt', fileId);
	}

	/**
	 * The saved card that confirmed the receipt the panel is on, read from
	 * the conversation (OEW-135).
	 */
	const savedReceipt = $derived(
		canvas?.kind === 'receipt' ? receiptCard(allCards, canvas.id) : null
	);

	const activeCanvasJob = $derived(
		canvas?.kind === 'receipt' ? (receiptJobsByFile[canvas.id] ?? null) : null
	);

	async function onCanvasReceiptSaved(_transactionId: string, jobId: string) {
		await markReceiptJobSeen(jobId);
		await invalidateAll();
	}

	/** A refused write, by code, shown in the panel rather than as a toast. */
	let canvasError = $state<string | null>(null);

	/**
	 * A confirmed receipt, or a transaction typed by hand beside one.
	 *
	 * Both post to `/transactions`, which is where every transaction write
	 * in this app happens; confirming a receipt in two places would be two
	 * places for the rules to drift. The default `update()` is not called,
	 * because applying another route's action result to this page would
	 * replace the conversation's own `form` data with a transaction's.
	 *
	 * The conversation then answers with the saved table a chat create gets
	 * (OEW-135), and every load reruns: the new message, and the balances
	 * and totals the transaction moved (D32).
	 */
	const afterCreate: SubmitFunction = () => {
		confirming = true;
		canvasError = null;

		return async ({ result }) => {
			confirming = false;

			if (result.type === 'failure') {
				canvasError = String(result.data?.code ?? 'STREAM_FAILED');
				return;
			}

			if (result.type !== 'success') return;

			await closeCanvas();
			const created = result.data?.data?.data?.id;
			if (typeof created === 'string') {
				const form = new FormData();
				form.set('session_id', data.conversation.id);
				form.set('transaction_id', created);
				// A card that fails to append loses only the card: the
				// transaction is saved, and the toast says so.
				await postChatAction('card', form);
			}
			await invalidateAll();
			toast.success(t('receipt.created'));
		};
	};
</script>

<svelte:head><title>{pageTitle(data.conversation.title)}</title></svelte:head>

<!--
	The conversation column reflows beside the panel rather than being
	covered by it: its own margin animates to the panel's width above the
	medium breakpoint, and below it the panel takes the screen. The page
	scrolls in the shell's one scroll box, and the header and the composer
	stick to its edges.
-->
<div
	class="flex flex-1 flex-col transition-[margin] duration-200 {canvas ? 'md:me-[560px]' : ''}"
>
	<ChatHeader title={data.conversation.title} />

	<div class="mx-auto flex w-full max-w-2xl flex-1 flex-col gap-4 pt-6">
		<ChatMessages
			{messages}
			emptyBody={t('chat.empty_conversation')}
			streamingId={answering?.id ?? null}
			busy={isActive(turn)}
			activeArtifactId={activeArtifact?.id ?? null}
			activity={turnPhase(turn)}
			canEdit={data.me.role !== 'member'}
			onEntity={openEntity}
			onCopy={copy}
			onRegenerate={regenerate}
			onArtifact={openArtifact}
			activeReceiptId={canvas?.kind === 'receipt' ? canvas.id : null}
			onReceipt={toggleReceipt}
			noteFor={receiptNote?.messageId ?? null}
		>
			{#snippet emptyActions()}
				<ChatSuggestions disabled={isActive(turn) || chatOff !== null} onSelect={send} />
			{/snippet}
			{#snippet note()}
				{#if receiptNote}
					<ChatReceiptStatus
						status={receiptNote.status}
						code={receiptNote.code}
						feature={receiptNote.feature}
						onManualEntry={() => openCanvas('transaction', receiptNote.fileId)}
						onRetry={() => startReceiptAutoSave(receiptNote.fileId)}
					/>
				{/if}
			{/snippet}
		</ChatMessages>

		<!-- Announced, not shown: the activity lines in the answer are the
		     visible version of the same thing. -->
		<p class="sr-only" aria-live="polite">{status}</p>

		{#if turn.status === 'failed'}
			<p class="text-destructive text-caption" role="alert">
				<!-- The stream route refuses only `chat` (plans.md), so that is the feature to name. -->
				{messageForCode(turn.errorCode ?? 'STREAM_FAILED', 'chat')}
			</p>
		{/if}

		<!-- The scroll anchor. Its bottom margin is the floating composer's
		     height, so following the answer down stops above the composer
		     rather than behind it. -->
		<div bind:this={foot} class="scroll-mb-44"></div>
	</div>

	<ChatDock>
		{#snippet children()}
			<ChatInput
				bind:value={draft}
				bind:files={attached}
				streaming={isActive(turn)}
				failed={turn.status === 'failed'}
				onSend={send}
				onStop={stop}
			>
				{#snippet history({ close })}
					<ChatHistory
						sessions={chatHistory.sessions}
						activeId={chatHistory.activeId}
						onOpen={close}
						onRename={chatHistory.onRename}
						onDelete={chatHistory.onDelete}
					canEdit={data.me.role !== 'member'}
					/>
				{/snippet}
			</ChatInput>
		{/snippet}
	</ChatDock>
</div>

<!--
	The canvas (D31, CHAT-13).

	It holds the page's own components: the confirmation sheet and the
	transaction form, both in `panel` mode, which is the same markup the
	transactions page mounts in a sheet. A second rendering of either would
	be a second place for a validation rule to live, and the model would
	still have authored neither.
-->
<ChatCanvas
	open={canvas !== null}
	title={isArtifactCanvas(canvas)
		? artifactKindTitle(canvas)
		: canvas?.kind === 'transaction'
			? t('canvas.transaction_title')
			: savedReceipt
				? t('canvas.receipt_saved_title')
				: t('canvas.receipt_title')}
	description={activeArtifact
		? rangeLabel(activeArtifact.payload.from, activeArtifact.payload.to)
		: isArtifactCanvas(canvas)
			? undefined
			: canvas?.kind === 'transaction'
				? t('canvas.transaction_description')
				: savedReceipt
					? t('canvas.receipt_saved_description')
					: t('canvas.receipt_description')}
	onClose={closeCanvas}
	toolbar={isArtifactCanvas(canvas) && artifacts.length > 1 ? tabs : undefined}
>
	{#if isArtifactCanvas(canvas)}
		<!-- An analysis the API built and stored on its message (D88). An id
		     this conversation does not hold says so rather than drawing an
		     empty panel. -->
		{#if activeArtifact}
			{#key activeArtifact.id}
				<ArtifactCanvas entry={activeArtifact} />
			{/key}
		{:else}
			<p class="text-subtle text-body px-6 py-6">{t('canvas.missing')}</p>
		{/if}
	{:else if canvas?.kind === 'transaction'}
		{#if canvasError}
			<p class="text-destructive text-small px-6 pt-4" role="alert">
				{messageForCode(canvasError)}
			</p>
		{/if}

		<!-- The ordinary create, posted to the page that owns it. Without
		     script the browser follows the action and lands there, which is
		     the right place to end up. -->
		<TransactionFormSheet
			container="panel"
			bind:draft={manualDraft}
			bind:attachments={manualAttachments}
			accounts={accountItems}
			categories={categoryItems}
			{baseCurrency}
			walletCurrency={manualWalletCurrency}
			saving={confirming}
			action="/transactions?/create"
			enhance={(node) => enhance(node, afterCreate)}
		/>
	{:else if savedReceipt}
		<ChatReceiptSaved card={savedReceipt} file={data.canvasFile} />
	{:else if canvas?.kind === 'receipt' && !data.canvasFile}
		<!-- The vault cannot describe the file, most often because it was
		     deleted: reading it again could only fail. -->
		<Empty.Root class="h-full">
			<Empty.Header>
				<Empty.Media><FileX /></Empty.Media>
				<Empty.Title>{t('canvas.receipt_gone_title')}</Empty.Title>
				<Empty.Description>{t('canvas.receipt_gone_description')}</Empty.Description>
			</Empty.Header>
		</Empty.Root>
	{:else}
		<ReceiptCanvas
			fileId={canvas?.kind === 'receipt' ? canvas.id : null}
			sessionId={data.conversation.id}
			initialJob={activeCanvasJob}
			onCancel={closeCanvas}
			onManualEntry={() => openCanvas('transaction', canvas?.id ?? '')}
			onSaved={onCanvasReceiptSaved}
		/>
	{/if}
</ChatCanvas>

{#snippet tabs()}
	<ArtifactTabs
		entries={artifacts}
		activeId={activeArtifact?.id ?? null}
		onSelect={(entry) => openCanvas(entry.kind, entry.id)}
	/>
{/snippet}

<Dialog.Root
	open={openFileId !== null}
	onOpenChange={(open) => {
		if (!open) openFileId = null;
	}}
>
	<Dialog.Content class="sm:max-w-lg">
		<Dialog.Header>
			<Dialog.Title>{t('chat.attachments')}</Dialog.Title>
		</Dialog.Header>

		{#if openFile}
			<FilePreview
				{...filePreview()}
				variant="box"
				file={{
					id: openFile.id,
					name: openFile.name,
					type: openFile.type,
					size: openFile.size
				}}
			/>
		{:else}
			<p class="text-subtle text-body">{t('chat.attachment_missing')}</p>
		{/if}
	</Dialog.Content>
</Dialog.Root>
