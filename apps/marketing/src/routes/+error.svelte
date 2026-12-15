<script lang="ts">
	import { page } from '$app/state';
</script>

<svelte:head>
	<title>{page.status} | Oewang</title>
</svelte:head>

<div class="error-shell">
	<div class="grid-bg" aria-hidden="true"></div>
	<main class="error-box">
		<p class="error-code">{page.status}</p>
		<h1 class="error-title">This page is not in the ledger.</h1>
		<p class="error-msg">{page.error?.message ?? 'The requested page could not be found.'}</p>
		<a class="error-link" href="/">Return to Oewang</a>
	</main>
</div>

<style>
	.error-shell {
		position: relative;
		min-height: 100vh;
		display: grid;
		place-items: center;
		padding: 3.2rem;
	}
	.error-box {
		position: relative;
		z-index: 2;
		text-align: center;
		max-width: 64rem;
	}
	.error-code {
		font-family: var(--font-display);
		font-size: 14rem;
		line-height: 1;
		color: var(--green);
	}
	.error-title {
		margin-top: 1.6rem;
		font-size: 4rem;
		font-weight: 300;
	}
	.error-msg {
		margin-top: 1.2rem;
		font-size: 2.1rem;
		font-weight: 300;
		color: #444;
	}
	.error-link {
		display: inline-block;
		margin-top: 3.2rem;
		padding: 1.2rem 3.2rem;
		background: var(--green);
		color: var(--on-green);
		border-radius: var(--r-pill);
		font-size: 2.1rem;
	}
</style>
