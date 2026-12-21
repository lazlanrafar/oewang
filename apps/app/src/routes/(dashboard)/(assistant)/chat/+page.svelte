<script lang="ts">
	/**
	 * `/chat` with nothing to open yet.
	 *
	 * Reached only when the workspace has no conversations: the load
	 * redirects to the newest one otherwise.
	 */
	import MessageSquarePlus from '@lucide/svelte/icons/message-square-plus';

	import { Button } from '$lib/components/atoms/button';
	import * as Empty from '$lib/components/molecules/empty';
	import { t } from '$lib/i18n';
	import { pageTitle } from '$lib/page-title';
	import { notInPlan } from '$lib/plans';
	import { featureGate } from '$lib/workspace-data.svelte';

	// A conversation started without chat could not be spoken in (PLN-7).
	const gate = featureGate();
	const chatOff = $derived(gate('chat'));
</script>

<svelte:head><title>{pageTitle(t('nav.chat'))}</title></svelte:head>

<Empty.Root class="h-full">
	<Empty.Header>
		<Empty.Media>
			<MessageSquarePlus />
		</Empty.Media>
		<Empty.Title>{t('chat.no_conversations')}</Empty.Title>
		<Empty.Description>{chatOff ? notInPlan(chatOff) : t('chat.empty_body')}</Empty.Description>
	</Empty.Header>

	<Empty.Content>
		<form method="POST" action="?/new">
			<Button type="submit" disabled={chatOff !== null}>{t('chat.new_chat')}</Button>
		</form>
	</Empty.Content>
</Empty.Root>
