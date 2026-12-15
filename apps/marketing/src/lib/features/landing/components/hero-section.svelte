<script lang="ts">
	import type { LandingCopy } from '../data/content.ts';
	import { SITE_CONFIG } from '#lib/constants/site-config';
	import InkDoodles from './ink-doodles.svelte';

	interface Props {
		copy: LandingCopy;
		onOpenLightbox: () => void;
	}

	let { copy, onOpenLightbox }: Props = $props();
	const scrollLetters = ['S', 'C', 'R', 'O', 'l', 'l'];
</script>

<section id="hero" class="section section--hero">
	<p class="hero__kicker">{copy.hero.kicker}</p>

	<h1 class="hero__title">
		<span class="hero__title-line hero__title-line--1">{copy.hero.titleLine1}</span>
		<span class="hero__title-line hero__title-line--2">{copy.hero.titleLine2}</span>
	</h1>

	<InkDoodles kind="smoker" class="hero__smoker" />

	<div class="hero__bottom">
		<p class="hero__byline">
			<span class="hero__byline-lead">{copy.hero.bylineLead}</span><span class="hero__byline-name">{copy.hero.bylineName}</span>
		</p>

		<div class="hero__cta-row">
			<a
				class="hero__cta-primary"
				href={SITE_CONFIG.signUpUrl}
				target="_blank"
				rel="noopener noreferrer"
			>
				{copy.hero.primaryCta}
			</a>
			<button type="button" class="hero__cta-secondary" onclick={onOpenLightbox}>
				{copy.hero.secondaryCta}
			</button>
		</div>
	</div>

	<a class="hero__scroll" href="#intro" aria-label="Scroll to introduction">
		{#each scrollLetters as ch, idx (idx)}
			<span class="hero__scroll-letter" aria-hidden="true">{ch}</span>
		{/each}
		<div class="hero__scroll-mouse">
			<InkDoodles kind="mouse" />
		</div>
	</a>
</section>
