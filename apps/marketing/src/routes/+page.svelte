<script lang="ts">
	import { onMount, tick } from 'svelte';
	import { LANDING_COPY, type Locale } from '#lib/features/landing/data/content';
	import { createAnimContext, type AnimContext } from '#lib/features/landing/animations/core';
	import { runPreloader } from '#lib/features/landing/animations/loader';
	import { initHeroAnimation } from '#lib/features/landing/animations/hero';
	import { initCoordsAnimation } from '#lib/features/landing/animations/coords';
	import { initWordReveals } from '#lib/features/landing/animations/reveal';
	import { initFallingCoins } from '#lib/features/landing/animations/coins';
	import { initCompassProgress } from '#lib/features/landing/animations/progress';
	import { initInteractionsAndFit } from '#lib/features/landing/animations/interactions';

	import DecorLayer from '#lib/features/landing/components/decor-layer.svelte';
	import SiteHeader from '#lib/features/landing/components/site-header.svelte';
	import HeroSection from '#lib/features/landing/components/hero-section.svelte';
	import IntroSection from '#lib/features/landing/components/intro-section.svelte';
	import ShowcaseSection from '#lib/features/landing/components/showcase-section.svelte';
	import CraftSection from '#lib/features/landing/components/craft-section.svelte';
	import ClaimSection from '#lib/features/landing/components/claim-section.svelte';
	import ParadeStrip from '#lib/features/landing/components/parade-strip.svelte';
	import SiteFooter from '#lib/features/landing/components/site-footer.svelte';
	import AccessLightbox from '#lib/features/landing/components/access-lightbox.svelte';
	import LanguageOverlay from '#lib/features/landing/components/language-overlay.svelte';

	let locale = $state<Locale>('en');
	let lightboxOpen = $state(false);
	let languageOpen = $state(false);
	let animCtx: AnimContext | null = null;
	let revealCleanup: (() => void) | null = null;

	const copy = $derived(LANDING_COPY[locale]);
	const siteUrl = 'https://oewang.com';
	const ogImage = `${siteUrl}/og-image.png`;
	const homeJsonLd = JSON.stringify({
		'@context': 'https://schema.org',
		'@graph': [
			{
				'@type': 'Organization',
				'@id': `${siteUrl}/#organization`,
				name: 'Oewang',
				url: siteUrl,
				logo: `${siteUrl}/apple-touch-icon.png`,
				email: 'support@oewang.com'
			},
			{
				'@type': 'WebSite',
				'@id': `${siteUrl}/#website`,
				url: siteUrl,
				name: 'Oewang',
				description:
					'Personal and household finance app for multi-currency wallets, daily spending, paper receipts, monthly budgets, and shared debts.',
				publisher: { '@id': `${siteUrl}/#organization` },
				inLanguage: ['en', 'id']
			},
			{
				'@type': 'SoftwareApplication',
				'@id': `${siteUrl}/#app`,
				name: 'Oewang',
				url: 'https://app.oewang.com',
				applicationCategory: 'FinanceApplication',
				operatingSystem: 'Web, iOS, Android',
				description:
					'Track daily spending, multi-currency wallets, shared household budgets, debts, and receipts in one finance app across web, mobile, Telegram, and MCP.',
				offers: {
					'@type': 'Offer',
					price: '0',
					priceCurrency: 'IDR'
				},
				publisher: { '@id': `${siteUrl}/#organization` }
			}
		]
	}).replace(/</g, '\\u003c');
	const jsonLdScript = `<script type="application/ld+json">${homeJsonLd}</` + 'script>';

	function setScrollLocked(locked: boolean) {
		if (!animCtx) return;
		if (locked) animCtx.stopScroll();
		else animCtx.startScroll();
	}

	function openLightbox() {
		lightboxOpen = true;
		setScrollLocked(true);
	}

	function closeLightbox() {
		lightboxOpen = false;
		setScrollLocked(false);
	}

	function openLanguage() {
		languageOpen = true;
		setScrollLocked(true);
	}

	function closeLanguage() {
		languageOpen = false;
		setScrollLocked(false);
	}

	async function handleSelectLocale(next: Locale) {
		if (next === locale) return;
		locale = next;
		document.documentElement.lang = next;
		await tick();
		if (animCtx) {
			revealCleanup?.();
			revealCleanup = initWordReveals(animCtx);
			animCtx.ScrollTrigger.refresh();
		}
	}

	onMount(() => {
		const preloader = runPreloader();
		const ctx = createAnimContext(preloader.done);
		animCtx = ctx;

		const cleanups: Array<() => void> = [
			preloader.destroy,
			initCoordsAnimation(ctx),
			initInteractionsAndFit(ctx),
			initHeroAnimation(ctx),
			initFallingCoins(ctx),
			initCompassProgress(ctx)
		];

		revealCleanup = initWordReveals(ctx);
		ctx.ScrollTrigger.refresh();

		return () => {
			revealCleanup?.();
			revealCleanup = null;
			cleanups.forEach((fn) => fn());
			ctx.cleanup.forEach((fn) => fn());
			animCtx = null;
		};
	});
</script>

<svelte:head>
	<title>{copy.metaTitle}</title>
	<meta name="description" content={copy.metaDescription} />
	<meta name="robots" content="index, follow, max-image-preview:large" />
	<link rel="canonical" href="{siteUrl}/" />
	<meta property="og:site_name" content="Oewang" />
	<meta property="og:type" content="website" />
	<meta property="og:url" content="{siteUrl}/" />
	<meta property="og:locale" content={locale === 'id' ? 'id_ID' : 'en_US'} />
	<meta property="og:title" content={copy.metaTitle} />
	<meta property="og:description" content={copy.metaDescription} />
	<meta property="og:image" content={ogImage} />
	<meta property="og:image:width" content="1200" />
	<meta property="og:image:height" content="630" />
	<meta property="og:image:alt" content="Oewang personal and household finance app" />
	<meta name="twitter:card" content="summary_large_image" />
	<meta name="twitter:title" content={copy.metaTitle} />
	<meta name="twitter:description" content={copy.metaDescription} />
	<meta name="twitter:image" content={ogImage} />
	<meta name="twitter:image:alt" content="Oewang personal and household finance app" />
	{@html jsonLdScript}
</svelte:head>

<div id="app">
	<DecorLayer />

	<SiteHeader
		{copy}
		{languageOpen}
		onOpenLanguage={openLanguage}
		onOpenLightbox={openLightbox}
	/>

	<main>
		<HeroSection {copy} onOpenLightbox={openLightbox} />
		<IntroSection {copy} />
		<ShowcaseSection {copy} onOpenLightbox={openLightbox} />
		<CraftSection {copy} />
		<ClaimSection {copy} />
		<ParadeStrip />
	</main>

	<SiteFooter {copy} />
</div>

<AccessLightbox {copy} open={lightboxOpen} onClose={closeLightbox} />
<LanguageOverlay
	{copy}
	open={languageOpen}
	currentLocale={locale}
	onSelectLocale={handleSelectLocale}
	onClose={closeLanguage}
/>
