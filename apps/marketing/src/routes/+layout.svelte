<script lang="ts">
	import '../app.css';
	import { onMount } from 'svelte';
	import { syncGridMetrics } from '#lib/features/landing/animations/core';

	let { children } = $props();

	onMount(() => {
		return syncGridMetrics();
	});
</script>

{@render children()}
