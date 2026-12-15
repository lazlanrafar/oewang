<script lang="ts">
	interface Props {
		kind: 'smoker' | 'walk' | 'mountain' | 'boat' | 'hat' | 'bike' | 'mouse' | 'signature' | 'squiggle';
		class?: string;
	}

	let { kind, class: className = '' }: Props = $props();
</script>

{#if kind === 'smoker'}
	<!-- Hand-drawn archival ink clerk standing beside the giant hero type -->
	<svg class="ink-sway {className}" viewBox="0 0 96 150" fill="none" aria-hidden="true">
		<g stroke="#111" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">
			<!-- ink wisp rising from fountain pen -->
			<path d="M62 34c4-7 12-7 10-15-2-6 5-10 9-14" stroke-width="1.5" opacity="0.72" />
			<!-- peci hat & head -->
			<path d="M37 46h22l-2-10c-5-2-13-2-18 0l-2 10Z" fill="#181818" />
			<circle cx="48" cy="54" r="7.5" fill="#fff" />
			<circle cx="51" cy="53" r="1.2" fill="#111" />
			<!-- coat & batik sarong -->
			<path d="M36 63c4-3 18-3 22 0l4 33H33l3-33Z" fill="#1b1b1b" />
			<path d="M35 96h24l-2 36H37l-2-36Z" fill="#fff" />
			<path d="M39 104h16M38 113h18M39 122h16" stroke-width="1.2" opacity="0.55" />
			<!-- small ledger under arm -->
			<path d="M55 72l11-4v15l-11 4V72Z" fill="#fff" />
			<!-- feet -->
			<path d="M41 132v10h-6M53 132v10h6" />
			<!-- ground scratch -->
			<path d="M22 143h52" stroke-width="1.4" opacity="0.55" />
		</g>
	</svg>
{:else if kind === 'walk'}
	<!-- Inline manifesto ink sketch: walking bookkeeper with ledger -->
	<svg class="ink-float {className}" viewBox="0 0 110 110" fill="none" aria-hidden="true">
		<g stroke="#141414" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
			<path d="M48 20h15l-2-7c-4-1.5-8-1.5-11 0l-2 7Z" fill="#141414" />
			<circle cx="55" cy="28" r="6.5" fill="#fff" />
			<path d="M46 37c4-2 14-2 18 0l3 26H43l3-26Z" fill="#1c1c1c" />
			<path d="M63 45l14-4-2 15-13 3" fill="#fff" />
			<path d="M48 63l-9 29M59 63l10 28" />
			<path d="M36 92h7M67 91h8" />
			<path d="M20 96h70" stroke-width="1.4" opacity="0.45" />
		</g>
	</svg>
{:else if kind === 'mountain'}
	<!-- Inline manifesto ink sketch: antique brass apothecary balance scale -->
	<svg class="ink-sway {className}" viewBox="0 0 120 110" fill="none" aria-hidden="true">
		<g stroke="#141414" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
			<path d="M60 18v70" />
			<path d="M36 88h48l-6-7H42l-6 7Z" fill="#141414" />
			<path d="M24 34l72-6" />
			<circle cx="60" cy="31" r="3.5" fill="#fff" />
			<!-- left pan -->
			<path d="M26 34l-8 24h22l-8-24" />
			<path d="M16 58c3 8 23 8 26 0H16Z" fill="#fff" />
			<!-- right pan -->
			<path d="M94 28l-8 24h22l-8-24" />
			<path d="M84 52c3 8 23 8 26 0H84Z" fill="#fff" />
			<!-- tiny gulden coin in pan -->
			<ellipse cx="29" cy="54" rx="6" ry="3" fill="#fff" />
		</g>
	</svg>
{:else if kind === 'boat'}
	<!-- Inline manifesto ink sketch: Nusantara pinisi / Batavia harbour schooner -->
	<svg class="ink-float {className}" viewBox="0 0 130 110" fill="none" aria-hidden="true">
		<g stroke="#141414" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">
			<!-- sails -->
			<path d="M56 18v48M78 24v42" />
			<path d="M56 22l-26 36h26V22Z" fill="#fff" />
			<path d="M78 26l22 34H78V26Z" fill="#fff" />
			<path d="M56 24l18 32H56V24Z" fill="#181818" opacity="0.12" />
			<!-- hull -->
			<path d="M20 68h90l-12 18H34L20 68Z" fill="#1c1c1c" />
			<!-- waves -->
			<path d="M14 91c10-4 18 4 28 0s18 4 28 0 18 4 28 0 12 3 18 0" stroke-width="1.6" />
		</g>
	</svg>
{:else if kind === 'hat'}
	<!-- Inline manifesto ink sketch: antique iron vault key & wax seal -->
	<svg class="ink-sway {className}" viewBox="0 0 120 110" fill="none" aria-hidden="true">
		<g stroke="#141414" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
			<circle cx="42" cy="54" r="18" fill="#fff" />
			<circle cx="42" cy="54" r="9" />
			<path d="M60 54h44" />
			<path d="M88 54v14M98 54v10M93 54v12" />
			<path d="M26 24l10-6 10 6" stroke-width="1.4" opacity="0.55" />
			<path d="M36 82c16 4 36 4 54 0" stroke-width="1.4" opacity="0.45" />
		</g>
	</svg>
{:else if kind === 'bike'}
	<!-- Inline manifesto ink sketch: classic Batavia onthel bicycle -->
	<svg class="ink-float {className}" viewBox="0 0 130 110" fill="none" aria-hidden="true">
		<g stroke="#141414" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round">
			<circle cx="34" cy="72" r="18" fill="#fff" />
			<circle cx="96" cy="72" r="18" fill="#fff" />
			<circle cx="34" cy="72" r="2.5" fill="#141414" />
			<circle cx="96" cy="72" r="2.5" fill="#141414" />
			<!-- frame -->
			<path d="M34 72l22-26h26l-20 26H34Z" />
			<path d="M82 46l14 26M56 46l-4-10h12M82 46l4-12h12" />
			<!-- rider hat & scarf hint -->
			<path d="M16 94h98" stroke-width="1.4" opacity="0.45" />
		</g>
	</svg>
{:else if kind === 'mouse'}
	<!-- Animated hand-drawn ink scroll mouse icon (matches moneyincheck.org Lottie) -->
	<svg class={className} viewBox="0 0 96 96" fill="none" aria-hidden="true">
		<g stroke="#17171b" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round">
			<!-- mouse body -->
			<path d="M48 16c13 0 21 9 21 22v20c0 14-8 23-21 23s-21-9-21-23V38c0-13 8-22 21-22Z" fill="#ffffff" />
			<!-- top seam -->
			<path d="M27.5 40c11 4.5 29.5 4.5 41 0" />
			<path d="M48 16v26" />
			<!-- scrolling wheel pill -->
			<rect class="mouse-wheel-dot" x="45" y="25" width="6" height="12" rx="3" fill="#17171b" />
			<!-- subtle down chevron -->
			<path d="M43 87l5 5 5-5" stroke-width="1.8" />
		</g>
	</svg>
{:else if kind === 'signature'}
	<!-- Calligraphic archival ink signature for Oewang -->
	<svg class={className} viewBox="0 0 220 90" fill="none" aria-hidden="true">
		<path
			d="M22 56c-6-18 8-38 24-36 14 2 16 20 8 34-8 14-24 16-32 2Zm34-2c6-14 17-22 23-18 5 4-2 18-11 20 8 4 21-10 27-20-3 10-2 20 4 20 7 0 15-12 20-21-2 10 0 20 6 19 8-1 15-13 21-20-4 9-2 18 5 18 7 0 16-10 21-19-5 10-3 22 6 20 11-2 21-14 28-26"
			stroke="currentColor"
			stroke-width="2.4"
			stroke-linecap="round"
			stroke-linejoin="round"
		/>
		<path
			d="M32 74c46-6 102-8 162-3"
			stroke="currentColor"
			stroke-width="1.5"
			stroke-linecap="round"
			opacity="0.7"
		/>
	</svg>
{:else if kind === 'squiggle'}
	<!-- Hand-drawn calligraphic underline squiggle -->
	<svg class={className} viewBox="0 0 180 22" fill="none" aria-hidden="true">
		<path
			d="M3 13c28-9 56 6 88-2 29-7 57 3 86-4"
			stroke="currentColor"
			stroke-width="2.4"
			stroke-linecap="round"
		/>
	</svg>
{/if}
