<script lang="ts">
	/**
	 * Delete the account (AUTH-15). Outside the account layout on purpose
	 * (see +page.server.ts), so it takes the onboarding column's look: the
	 * mark and who is signed in, then the page.
	 *
	 * What goes is said plainly before anything is asked. A shared workspace
	 * the person owns needs a decision, delete it or hand it to a member;
	 * the button stays disabled until each has one and the word is typed.
	 */
	import ArrowLeft from '@lucide/svelte/icons/arrow-left';

	import { enhance } from '$app/forms';

	import * as Alert from '$lib/components/atoms/alert';
	import { Button } from '$lib/components/atoms/button';
	import { Input } from '$lib/components/atoms/input';
	import { Label } from '$lib/components/atoms/label';
	import { Logo } from '$lib/components/atoms/logo';
	import * as ToggleGroup from '$lib/components/atoms/toggle-group';
	import { FormError } from '$lib/components/molecules/form-error';
	import { SelectMember } from '$lib/components/molecules/select-member';
	import { messageForCode } from '$lib/errors';
	import { t } from '$lib/i18n';
	import { pageTitle } from '$lib/page-title';

	let { data, form } = $props();

	/** Per workspace id: `delete` or `transfer`, and who takes it over. */
	let actions = $state<Record<string, string>>({});
	let targets = $state<Record<string, string>>({});
	let confirm = $state('');
	let deleting = $state(false);

	const decided = (id: string) =>
		actions[id] === 'delete' || (actions[id] === 'transfer' && !!targets[id]);
	const complete = $derived(confirm === 'DELETE' && data.workspaces.every((w) => decided(w.id)));
</script>

<svelte:head><title>{pageTitle(t('account.delete.title'))}</title></svelte:head>

<main class="bg-background flex min-h-dvh justify-center p-2">
	<div class="mx-auto flex w-full flex-col space-y-8 py-10 sm:w-[450px]">
		<div class="flex items-center justify-between gap-3">
			<Logo class="size-6" />
			<span class="text-muted-foreground truncate text-xs">
				{t('onboarding.signed_in_as', { email: data.email })}
			</span>
		</div>

		<div class="space-y-3">
			<a
				href="/account/security"
				class="text-muted-foreground hover:text-foreground flex items-center gap-1.5 text-xs transition-colors"
			>
				<ArrowLeft class="size-3" />
				{t('account.delete.back')}
			</a>
			<h1 class="font-sans text-2xl tracking-tight">{t('account.delete.title')}</h1>
			<p class="text-muted-foreground text-sm leading-relaxed">{t('account.delete.intro')}</p>
			<ul class="text-muted-foreground list-disc space-y-1 pl-5 text-sm leading-relaxed">
				<li>{t('account.delete.removes_profile')}</li>
				<li>{t('account.delete.removes_owned')}</li>
				<li>{t('account.delete.removes_memberships')}</li>
			</ul>
		</div>

		<Alert.Root variant="destructive">
			<Alert.Description>{t('account.delete.permanent')}</Alert.Description>
		</Alert.Root>

		<FormError message={form?.code ? messageForCode(form.code) : undefined} />

		<!-- `enhance` keeps the choices and the typed word when the API refuses. -->
		<form
			method="POST"
			class="space-y-6"
			use:enhance={() => {
				deleting = true;
				return async ({ update }) => {
					await update();
					deleting = false;
				};
			}}
		>
			{#if data.workspaces.length > 0}
				<div class="space-y-4">
					<div class="space-y-1">
						<h2 class="text-sm font-medium">{t('account.delete.shared_title')}</h2>
						<p class="text-muted-foreground text-xs">{t('account.delete.shared_description')}</p>
					</div>
					{#each data.workspaces as workspace (workspace.id)}
						<fieldset class="space-y-3 border p-4">
							<legend class="px-1 text-sm font-medium">{workspace.name}</legend>
							<input type="hidden" name="workspace" value={workspace.id} />
							<input type="hidden" name="action_{workspace.id}" value={actions[workspace.id] ?? ''} />
							<ToggleGroup.Root
								type="single"
								variant="outline"
								bind:value={actions[workspace.id]}
								aria-label={t('account.delete.decision_label', { workspace: workspace.name })}
							>
								<ToggleGroup.Item value="delete">{t('account.delete.decision_delete')}</ToggleGroup.Item>
								<ToggleGroup.Item value="transfer">
									{t('account.delete.decision_transfer')}
								</ToggleGroup.Item>
							</ToggleGroup.Root>
							{#if actions[workspace.id] === 'transfer'}
								<SelectMember
									members={workspace.members}
									bind:value={targets[workspace.id]}
									name="to_{workspace.id}"
									placeholder={t('account.delete.member_placeholder')}
									searchPlaceholder={t('account.delete.member_search')}
									ariaLabel={t('account.delete.member_label', { workspace: workspace.name })}
									class="w-full"
								/>
							{/if}
						</fieldset>
					{/each}
				</div>
			{/if}

			<div class="grid gap-2">
				<Label for="delete-confirm">{t('account.delete.confirm_label')}</Label>
				<Input
					id="delete-confirm"
					name="confirm"
					bind:value={confirm}
					autocomplete="off"
					autocapitalize="characters"
					spellcheck="false"
				/>
			</div>

			<Button type="submit" variant="destructive" class="w-full" disabled={!complete || deleting}>
				{t('account.delete.submit')}
			</Button>
		</form>
	</div>
</main>
