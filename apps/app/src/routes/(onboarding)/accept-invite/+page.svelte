<script lang="ts">
	/**
	 * An invitation: the button that joins, or why it cannot be used. The
	 * load only reads; joining is the form's POST (see +page.server.ts).
	 */
	import { Button } from '$lib/components/atoms/button';
	import { t } from '$lib/i18n';
	import { pageTitle } from '$lib/page-title';

	let { data, form } = $props();

	const error = $derived(form?.error ?? data.error);
	let joining = $state(false);
</script>

<svelte:head><title>{pageTitle(t('invite.title'))}</title></svelte:head>

<div class="mx-auto flex w-full max-w-md flex-col justify-center gap-4 px-2">
	{#if error}
		<h1 class="text-lg font-medium">{t('invite.invalid_title')}</h1>
		<p class="text-subtle text-sm">
			{error === 'missing'
				? t('invite.missing_body')
				: t('invite.invalid_body', { email: data.email })}
		</p>
		<div>
			<Button href="/">{t('invite.home')}</Button>
		</div>
	{:else}
		<h1 class="text-lg font-medium">{t('invite.title')}</h1>
		<p class="text-subtle text-sm">{t('invite.join_body', { email: data.email })}</p>
		<form method="POST" onsubmit={() => (joining = true)}>
			<Button type="submit" disabled={joining}>{t('invite.join')}</Button>
		</form>
	{/if}
</div>
