<script lang="ts">
	import { onMount } from 'svelte';
	import type { LandingCopy } from '../data/content.ts';
	import InkDoodles from './ink-doodles.svelte';

	interface Props {
		copy: LandingCopy;
	}

	let { copy }: Props = $props();

	const formatClock = (locale: 'en' | 'id') => {
		try {
			return new Intl.DateTimeFormat(locale === 'id' ? 'id-ID' : 'en-US', {
				timeZone: 'Asia/Jakarta',
				month: 'long',
				day: 'numeric',
				year: 'numeric',
				hour: 'numeric',
				minute: '2-digit'
			}).format(new Date());
		} catch {
			return 'December 15, 2026';
		}
	};

	let liveDate = $state('');

	onMount(() => {
		liveDate = formatClock(copy.langCode);
		const timer = setInterval(() => {
			liveDate = formatClock(copy.langCode);
		}, 30_000);
		return () => clearInterval(timer);
	});

	$effect(() => {
		liveDate = formatClock(copy.langCode);
	});

	/** Split text into 3-4 word phrases so GPU opacity scrubbing stays silky 60fps */
	const toPhrases = (text: string): string[] => {
		const words = text.trim().split(/\s+/);
		const chunks: string[] = [];
		for (let i = 0; i < words.length; i += 3) {
			chunks.push(words.slice(i, i + 3).join(' '));
		}
		return chunks;
	};
</script>

<section id="intro" class="section section--intro">
	<div class="intro__meta">
		<span class="intro__meta-item intro__meta-item--brand">{copy.intro.brand}</span>
		<span class="intro__meta-item intro__meta-item--theme">{copy.intro.theme}</span>
		<span class="intro__meta-item intro__meta-item--date">{liveDate || 'December 15, 2026'}</span>
		<span class="intro__meta-item intro__meta-item--place">{copy.intro.place}</span>
	</div>

	<div class="intro__manifesto">
		<p class="intro__paragraph">
			{#each toPhrases(copy.intro.p1.s1) as chunk, i (`p1s1-${i}`)}
				<span class="phrase">{chunk}</span>{' '}
			{/each}
			<InkDoodles kind="walk" class="intro__doodle intro__doodle--walk" />
			{#each toPhrases(copy.intro.p1.s2) as chunk, i (`p1s2-${i}`)}
				<span class="phrase">{chunk}</span>{' '}
			{/each}
			<InkDoodles kind="mountain" class="intro__doodle intro__doodle--mountain" />
			{#each toPhrases(copy.intro.p1.s3) as chunk, i (`p1s3-${i}`)}
				<span class="phrase">{chunk}</span>{' '}
			{/each}
			<InkDoodles kind="boat" class="intro__doodle intro__doodle--boat" />
			{#each toPhrases(copy.intro.p1.s4) as chunk, i (`p1s4-${i}`)}
				<span class="phrase">{chunk}</span>{' '}
			{/each}
		</p>

		<p class="intro__paragraph">
			{#each toPhrases(copy.intro.p2.s1) as chunk, i (`p2s1-${i}`)}
				<span class="phrase">{chunk}</span>{' '}
			{/each}
			<InkDoodles kind="hat" class="intro__doodle intro__doodle--hat" />
			{#each toPhrases(copy.intro.p2.s2) as chunk, i (`p2s2-${i}`)}
				<span class="phrase">{chunk}</span>{' '}
			{/each}
			<InkDoodles kind="bike" class="intro__doodle intro__doodle--bike" />
			{#each toPhrases(copy.intro.p2.s3) as chunk, i (`p2s3-${i}`)}
				<span class="phrase">{chunk}</span>{' '}
			{/each}
		</p>
	</div>
</section>
