<script lang="ts">
	import type { LandingCopy } from '../data/content.ts';

	interface Props {
		copy: LandingCopy;
		languageOpen: boolean;
		onOpenLanguage: () => void;
		onOpenLightbox: () => void;
	}

	let { copy, languageOpen, onOpenLanguage, onOpenLightbox }: Props = $props();
</script>

<header id="header" class="section section--header">
	<a class="header__logo" href="#hero">{copy.header.brand}</a>
	<span class="header__edition">{copy.header.edition}</span>

	<div class="header__menu">
		<nav class="header__nav" aria-label="Main">
			<a class="header__link header__link--intro header__link--active" href="#intro">
				{copy.header.navIntro}
			</a>
			<a class="header__link header__link--book" href="#product">
				{copy.header.navProduct}
			</a>
			<a class="header__link header__link--author" href="#author">
				{copy.header.navCraft}
			</a>
			<a class="header__link" href="/policy">
				{copy.header.navPolicy}
			</a>
		</nav>

		<button
			class="header__lang"
			type="button"
			aria-label={copy.header.langAria}
			aria-haspopup="dialog"
			aria-expanded={languageOpen}
			onclick={onOpenLanguage}
		>
			<span class="header__lang-label">{copy.langLabel}</span>
			<svg class="header__lang-caret" viewBox="0 0 8 7" aria-hidden="true" focusable="false">
				<path d="M1 1.5 4 5.5 7 1.5" fill="none" stroke="currentColor" stroke-width="1" stroke-linecap="round" />
			</svg>
		</button>
	</div>

	<div class="header__actions">
		<button type="button" class="header__buy" onclick={onOpenLightbox}>
			{copy.header.cta}
		</button>
		<span class="header__price">{copy.header.ctaPrice}</span>
	</div>
</header>
