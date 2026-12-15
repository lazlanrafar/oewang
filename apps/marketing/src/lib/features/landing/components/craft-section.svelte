<script lang="ts">
	import type { LandingCopy } from '../data/content.ts';
	import InkDoodles from './ink-doodles.svelte';

	interface Props {
		copy: LandingCopy;
	}

	let { copy }: Props = $props();
</script>

<section id="author" class="section section--author" aria-labelledby="author-heading">
	<img
		class="author__photo"
		src="/img/founder-seal.webp"
		alt="Oewang archival guilloché medallion"
		loading="lazy"
		decoding="async"
	/>
	<h2 id="author-heading" class="author__heading">{copy.craft.heading}</h2>
	<p class="author__origin">{copy.craft.origin}</p>

	<div class="author__col">
		<p class="author__bio">
			{#each copy.craft.bio as seg, idx (idx)}
				{#if seg.br}
					<br />
				{:else if seg.em}
					<em>{seg.text}</em>
				{:else}
					{seg.text}
				{/if}
			{/each}
		</p>

		<InkDoodles kind="signature" class="author__signature" />
		<p class="author__name">{copy.craft.name}</p>
		<p class="author__role">{copy.craft.role}</p>
	</div>

	<div class="author__polaroids">
		{#each copy.craft.polaroids as card, idx (card.src)}
			<figure class="author__polaroid author__polaroid--{idx + 1}">
				<img src={card.src} alt={card.alt} loading="lazy" decoding="async" />
				<figcaption class="author__caption">
					{card.caption}
					<span class="author__caption-date">{card.date}</span>
				</figcaption>
			</figure>
		{/each}
	</div>
</section>
