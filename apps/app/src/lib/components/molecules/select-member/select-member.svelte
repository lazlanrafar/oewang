<script lang="ts">
	/**
	 * A member of one workspace, such as who takes it over when its owner
	 * deletes their account (AUTH-15). Members are data, so this is the app's
	 * picker rather than a native `<select>` (D79). The page passes the
	 * members it loaded; `name` posts the chosen user id with a form action.
	 * A name is shown with its email, because two members may share a name.
	 */
	import { Select } from '../select/index.js';

	let {
		members,
		value = $bindable(),
		name,
		placeholder,
		searchPlaceholder,
		ariaLabel,
		disabled = false,
		id,
		class: className
	}: {
		members: { user_id: string; name: string | null; email: string }[];
		value?: string;
		name?: string;
		placeholder?: string;
		searchPlaceholder?: string;
		ariaLabel?: string;
		disabled?: boolean;
		id?: string;
		class?: string;
	} = $props();

	const items = $derived(
		members.map((member) => ({
			value: member.user_id,
			label: member.name ? `${member.name} · ${member.email}` : member.email
		}))
	);
</script>

<Select {id} {items} bind:value {name} {placeholder} {searchPlaceholder} {ariaLabel} {disabled} class={className} />
