<script lang="ts">
	import { LEDGER_COORDINATES } from '../data/coordinates.ts';
</script>

<section id="decor" class="section section--decor" aria-hidden="true">
	<div class="grid-bg"></div>

	<!-- Fixed right-edge N-S scroll progress compass (interactive scrollbar) -->
	<div class="decor__compass">
		<span class="decor__compass-letter decor__compass-letter--n">N</span>
		<span class="decor__compass-line">
			<span class="decor__compass-fill"></span>
		</span>
		<span class="decor__compass-letter decor__compass-letter--s">S</span>
	</div>

	<!-- Fallback static coins (hidden when falling-coin rich mode is active on desktop) -->
	<div class="decor__under">
		<img class="decor__coin decor__coin--1" src="/img/coin.webp" alt="" width="260" height="260" loading="lazy" decoding="async" />
		<img class="decor__coin decor__coin--2" src="/img/coin.webp" alt="" width="260" height="260" loading="lazy" decoding="async" />
		<img class="decor__coin decor__coin--3" src="/img/coin.webp" alt="" width="260" height="260" loading="lazy" decoding="async" />
	</div>

	<!-- Handwritten Dutch East Indies ledger & currency marginalia -->
	<div id="coords" class="decor__coords">
		{#each LEDGER_COORDINATES as coord, idx (idx)}
			<span
				class="coord"
				data-atf={coord.atf ? '' : undefined}
				style="left: {coord.left}; top: {coord.top};"
			>
				{coord.text}
			</span>
		{/each}
	</div>
</section>
