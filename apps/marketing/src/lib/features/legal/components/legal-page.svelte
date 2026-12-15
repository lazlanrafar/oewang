<script lang="ts">
	import { onMount } from 'svelte';
	import gsap from 'gsap';
	import { ScrollTrigger } from 'gsap/ScrollTrigger';
	import type { LegalDocument } from '../data/policy-content.ts';
	import { SITE_CONFIG } from '#lib/constants/site-config';
	import InkDoodles from '#lib/features/landing/components/ink-doodles.svelte';

	interface Props {
		doc: LegalDocument;
	}

	let { doc }: Props = $props();

	const siteUrl = 'https://oewang.com';
	const pageUrl = $derived(`${siteUrl}/${doc.slug}`);
	const ogImage = `${siteUrl}/og-image.png`;
	const legalJsonLdScript = $derived.by(() => {
		const json = JSON.stringify({
			'@context': 'https://schema.org',
			'@graph': [
				{
					'@type': 'WebPage',
					'@id': `${pageUrl}#webpage`,
					url: pageUrl,
					name: `${doc.title} | Oewang`,
					description: doc.metaDescription,
					isPartOf: { '@id': `${siteUrl}/#website` },
					dateModified: '2026-12-15'
				},
				{
					'@type': 'BreadcrumbList',
					itemListElement: [
						{ '@type': 'ListItem', position: 1, name: 'Home', item: `${siteUrl}/` },
						{ '@type': 'ListItem', position: 2, name: doc.title, item: pageUrl }
					]
				}
			]
		}).replace(/</g, '\\u003c');
		return `<script type="application/ld+json">${json}</` + 'script>';
	});

	let activeSection = $state('');

	$effect(() => {
		activeSection = doc.sections[0]?.id ?? '';
	});

	onMount(() => {
		gsap.registerPlugin(ScrollTrigger);
		const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
		const compassFill = document.querySelector<HTMLElement>('.legal-compass__fill');
		const triggers: ScrollTrigger[] = [];

		if (compassFill) {
			const setY = gsap.quickSetter(compassFill, 'scaleY');
			triggers.push(
				ScrollTrigger.create({
					start: 0,
					end: 'max',
					onUpdate: (s) => setY(s.progress),
					onRefresh: (s) => setY(s.progress)
				})
			);
		}

		doc.sections.forEach((sec) => {
			const el = document.getElementById(sec.id);
			if (!el) return;
			triggers.push(
				ScrollTrigger.create({
					trigger: el,
					start: 'top 35%',
					end: 'bottom 35%',
					onToggle: ({ isActive }) => {
						if (isActive) activeSection = sec.id;
					}
				})
			);
		});

		if (!reduced) {
			const blocks = document.querySelectorAll('.legal-section');
			blocks.forEach((block) => {
				const tw = gsap.fromTo(
					block,
					{ opacity: 0.2, y: 18 },
					{
						opacity: 1,
						y: 0,
						duration: 0.55,
						ease: 'power2.out',
						scrollTrigger: {
							trigger: block,
							start: 'top 88%',
							once: true
						}
					}
				);
				if (tw.scrollTrigger) triggers.push(tw.scrollTrigger);
			});
		}

		return () => {
			triggers.forEach((t) => t.kill());
		};
	});
</script>

<svelte:head>
	<title>{doc.title} | Oewang</title>
	<meta name="description" content={doc.metaDescription} />
	<meta name="robots" content="index, follow" />
	<link rel="canonical" href={pageUrl} />
	<meta property="og:site_name" content="Oewang" />
	<meta property="og:type" content="website" />
	<meta property="og:url" content={pageUrl} />
	<meta property="og:title" content="{doc.title} | Oewang" />
	<meta property="og:description" content={doc.metaDescription} />
	<meta property="og:image" content={ogImage} />
	<meta property="og:image:width" content="1200" />
	<meta property="og:image:height" content="630" />
	<meta name="twitter:card" content="summary_large_image" />
	<meta name="twitter:title" content="{doc.title} | Oewang" />
	<meta name="twitter:description" content={doc.metaDescription} />
	<meta name="twitter:image" content={ogImage} />
	{@html legalJsonLdScript}
</svelte:head>

<div class="legal-shell">
	<div class="grid-bg" aria-hidden="true"></div>

	<!-- N-S scroll compass -->
	<div class="decor__compass" aria-hidden="true">
		<span class="decor__compass-letter decor__compass-letter--n">N</span>
		<span class="decor__compass-line">
			<span class="decor__compass-fill legal-compass__fill"></span>
		</span>
		<span class="decor__compass-letter decor__compass-letter--s">S</span>
	</div>

	<header class="legal-header">
		<a class="legal-header__brand" href="/">Oewang</a>
		<nav class="legal-header__nav" aria-label="Legal navigation">
			<a class="header__link" class:header__link--active={doc.slug === 'policy'} href="/policy">Privacy Policy</a>
			<a class="header__link" class:header__link--active={doc.slug === 'terms'} href="/terms">Terms</a>
			<a class="header__link" class:header__link--active={doc.slug === 'delete-account'} href="/delete-account">
				Delete Account
			</a>
		</nav>
		<a class="legal-header__back" href="/">← Back to home</a>
	</header>

	<main class="legal-main">
		<div class="legal-hero">
			<p class="legal-hero__kicker">{doc.kicker}</p>
			<h1 class="legal-hero__title">{doc.title}</h1>
			<p class="legal-hero__subtitle">{doc.subtitle}</p>
			<div class="legal-hero__meta">
				<span>Last updated: <strong>{doc.lastUpdated}</strong></span>
				<span aria-hidden="true">·</span>
				<span>Applies to <strong>oewang.com</strong>, <strong>app.oewang.com</strong> &amp; <strong>com.oewang.app</strong></span>
			</div>
		</div>

		<div class="legal-grid">
			<aside class="legal-toc" aria-label="On this page">
				<p class="legal-toc__label">Contents</p>
				<ol class="legal-toc__list">
					{#each doc.sections as sec (sec.id)}
						<li>
							<a
								class="legal-toc__link"
								class:is-active={activeSection === sec.id}
								href="#{sec.id}"
							>
								<span class="legal-toc__num">{sec.number}</span>
								<span>{sec.title}</span>
							</a>
						</li>
					{/each}
				</ol>

				<div class="legal-toc__seal">
					<img src="/img/coin.webp" alt="" aria-hidden="true" width="64" height="64" />
					<p>Written to match what Oewang currently runs in production.</p>
				</div>
			</aside>

			<article class="legal-body">
				{#each doc.sections as sec (sec.id)}
					<section id={sec.id} class="legal-section">
						<div class="legal-section__head">
							<span class="legal-section__num">{sec.number}</span>
							<h2 class="legal-section__title">{sec.title}</h2>
						</div>

						{#if sec.paragraphs}
							{#each sec.paragraphs as para, idx (idx)}
								<p class="legal-p">{para}</p>
							{/each}
						{/if}

						{#if sec.callout}
							<aside class="legal-callout">
								<p>{sec.callout}</p>
							</aside>
						{/if}

						{#if sec.bullets}
							<ul class="legal-bullets">
								{#each sec.bullets as item, idx (idx)}
									<li>
										{#if item.lead}
											<strong>{item.lead}</strong>{' '}
										{/if}
										{item.text}
									</li>
								{/each}
							</ul>
						{/if}

						{#if sec.action}
							<p class="legal-p">
								<a class="legal-action" href={sec.action.href}>{sec.action.label} →</a>
							</p>
						{/if}
					</section>
				{/each}
			</article>
		</div>
	</main>

	<footer class="legal-footer">
		<div class="legal-footer__inner">
			<div>
				<a class="legal-footer__brand" href="/">Oewang.</a>
				<p class="legal-footer__copy">© {SITE_CONFIG.copyrightYear} Oewang. All rights reserved.</p>
			</div>
			<div class="legal-footer__contact">
				<span class="footer__credit-pre">Questions? Write to </span>
				<a class="footer__credit-name" href="mailto:{SITE_CONFIG.supportEmail}">
					{SITE_CONFIG.supportEmail}
					<InkDoodles kind="squiggle" class="footer__squiggle" />
				</a>
			</div>
		</div>
	</footer>
</div>

<style>
	.legal-shell {
		position: relative;
		min-height: 100vh;
		overflow-x: clip;
	}

	.legal-header {
		position: relative;
		z-index: 20;
		max-width: 128rem;
		margin: 0 auto;
		padding: 3rem 3.2rem;
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 2.4rem;
		font-size: 2rem;
		border-bottom: 1px solid rgba(0, 0, 0, 0.12);
	}

	.legal-header__brand {
		font-weight: 700;
		font-size: 2.4rem;
	}

	.legal-header__nav {
		display: flex;
		align-items: center;
		gap: 3.6rem;
	}

	.legal-header__back {
		font-weight: 600;
		color: var(--green);
		text-decoration: underline;
		text-underline-offset: 0.35rem;
	}

	.legal-main {
		position: relative;
		z-index: 5;
		max-width: 128rem;
		margin: 0 auto;
		padding: 7rem 3.2rem 10rem;
	}

	.legal-hero {
		max-width: 88rem;
		padding-bottom: 5rem;
		border-bottom: 1px solid rgba(0, 0, 0, 0.16);
	}

	.legal-hero__kicker {
		font-family: var(--font-ui);
		font-size: 1.3rem;
		font-weight: 800;
		letter-spacing: 0.12em;
		color: var(--green);
		text-transform: uppercase;
	}

	.legal-hero__title {
		margin-top: 1.6rem;
		font-family: var(--font-display);
		font-size: clamp(5.2rem, 8vw, 9.6rem);
		font-weight: 400;
		line-height: 0.96;
		color: var(--green);
		letter-spacing: -0.015em;
	}

	.legal-hero__subtitle {
		margin-top: 2.2rem;
		font-size: 2.6rem;
		font-weight: 300;
		line-height: 1.45;
		color: var(--ink);
	}

	.legal-hero__meta {
		margin-top: 2.4rem;
		display: flex;
		flex-wrap: wrap;
		gap: 1rem;
		font-size: 1.8rem;
		font-weight: 300;
		color: #363636;
	}

	.legal-grid {
		display: grid;
		grid-template-columns: 30rem minmax(0, 1fr);
		gap: 7rem;
		margin-top: 5.6rem;
		align-items: start;
	}

	.legal-toc {
		position: sticky;
		top: 4rem;
	}

	.legal-toc__label {
		font-family: var(--font-ui);
		font-size: 1.2rem;
		font-weight: 800;
		letter-spacing: 0.1em;
		text-transform: uppercase;
		color: #555;
		margin-bottom: 1.6rem;
	}

	.legal-toc__list {
		display: flex;
		flex-direction: column;
		gap: 0.9rem;
		border-left: 1px solid rgba(0, 0, 0, 0.14);
		padding-left: 1.6rem;
	}

	.legal-toc__link {
		display: flex;
		gap: 1rem;
		align-items: baseline;
		font-size: 1.75rem;
		line-height: 1.35;
		color: #4a4a4a;
		transition: color 0.2s ease;
	}

	.legal-toc__link:hover,
	.legal-toc__link.is-active {
		color: var(--green);
		font-weight: 600;
	}

	.legal-toc__num {
		font-family: var(--font-hand);
		font-size: 2rem;
		color: var(--green);
		flex: none;
	}

	.legal-toc__seal {
		margin-top: 3.6rem;
		padding: 1.8rem;
		background: var(--table-fill);
		border: 1px solid rgba(30, 25, 21, 0.14);
		border-radius: 0.4rem;
		display: flex;
		align-items: center;
		gap: 1.4rem;
		font-size: 1.5rem;
		line-height: 1.4;
		color: #2d2620;
	}

	.legal-toc__seal img {
		width: 5.2rem;
		height: 5.2rem;
		flex: none;
		object-fit: contain;
	}

	.legal-body {
		max-width: 82rem;
		display: flex;
		flex-direction: column;
		gap: 5.2rem;
	}

	.legal-section {
		scroll-margin-top: 4rem;
		padding-bottom: 4.4rem;
		border-bottom: 1px solid rgba(0, 0, 0, 0.11);
	}

	.legal-section:last-child {
		border-bottom: 0;
	}

	.legal-section__head {
		display: flex;
		align-items: baseline;
		gap: 1.6rem;
		margin-bottom: 2rem;
	}

	.legal-section__num {
		font-family: var(--font-hand);
		font-size: 3.2rem;
		color: var(--green);
		line-height: 1;
	}

	.legal-section__title {
		font-size: 3.6rem;
		font-weight: 400;
		line-height: 1.15;
		color: var(--ink);
	}

	.legal-p {
		font-size: 2.15rem;
		font-weight: 300;
		line-height: 1.65;
		color: #1a1a1a;
	}

	.legal-p + .legal-p {
		margin-top: 1.6rem;
	}

	.legal-action {
		font-weight: 600;
		color: var(--green);
		text-decoration: underline;
		text-underline-offset: 0.35rem;
	}

	.legal-callout {
		margin: 2.4rem 0;
		padding: 2.2rem 2.6rem;
		background: hsla(168, 84%, 40%, 0.1);
		border-left: 3px solid var(--green);
		font-size: 2.05rem;
		font-style: italic;
		line-height: 1.55;
		color: #14362e;
	}

	.legal-bullets {
		margin-top: 2rem;
		display: flex;
		flex-direction: column;
		gap: 1.4rem;
		padding-left: 2.2rem;
		list-style: disc;
	}

	.legal-bullets li {
		font-size: 2.05rem;
		font-weight: 300;
		line-height: 1.6;
		color: #1c1c1c;
	}

	.legal-bullets strong {
		font-weight: 600;
		color: var(--ink);
	}

	.legal-footer {
		position: relative;
		z-index: 5;
		border-top: 1px solid rgba(0, 0, 0, 0.14);
		padding: 4.2rem 3.2rem 6rem;
	}

	.legal-footer__inner {
		max-width: 128rem;
		margin: 0 auto;
		display: flex;
		align-items: center;
		justify-content: space-between;
		gap: 2.4rem;
		font-size: 2rem;
	}

	.legal-footer__brand {
		font-weight: 700;
		font-size: 2.2rem;
	}

	.legal-footer__copy {
		margin-top: 0.4rem;
		font-size: 1.7rem;
		font-weight: 300;
		color: #444;
	}

	@media (max-width: 1080px) {
		.legal-header {
			flex-wrap: wrap;
			padding: 2rem 2.4rem;
		}
		.legal-header__nav {
			order: 3;
			width: 100%;
			gap: 2rem;
			font-size: 1.7rem;
		}
		.legal-main {
			padding: 4.8rem 2.4rem 8rem;
		}
		.legal-grid {
			grid-template-columns: 1fr;
			gap: 4rem;
		}
		.legal-toc {
			position: static;
		}
		.legal-footer__inner {
			flex-direction: column;
			align-items: flex-start;
		}
	}
</style>
