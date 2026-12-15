<script lang="ts">
	import { onMount } from 'svelte';
	import gsap from 'gsap';
	import type { LandingCopy, Locale } from '../data/content.ts';
	import InkDoodles from './ink-doodles.svelte';

	interface Props {
		copy: LandingCopy;
		open: boolean;
		currentLocale: Locale;
		onSelectLocale: (locale: Locale) => void;
		onClose: () => void;
	}

	let { copy, open, currentLocale, onSelectLocale, onClose }: Props = $props();

	let overlayEl: HTMLDivElement | undefined = $state();

	function closeWithAnim() {
		const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
		if (reduced || !overlayEl) {
			onClose();
			return;
		}
		gsap.to(overlayEl, {
			opacity: 0,
			duration: 0.25,
			ease: 'power2.in',
			onComplete: () => {
				if (overlayEl) gsap.set(overlayEl, { clearProps: 'opacity' });
				onClose();
			}
		});
	}

	function pick(locale: Locale) {
		onSelectLocale(locale);
		closeWithAnim();
	}

	$effect(() => {
		if (!open || !overlayEl) return;
		const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
		if (!reduced) {
			const items = overlayEl.querySelectorAll('.language__kicker, .language__row, .language__credit');
			gsap.killTweensOf([overlayEl, items]);
			gsap.fromTo(overlayEl, { opacity: 0 }, { opacity: 1, duration: 0.3, ease: 'power2.out' });
			gsap.fromTo(
				items,
				{ opacity: 0, y: 20 },
				{ opacity: 1, y: 0, duration: 0.45, ease: 'power3.out', stagger: 0.06, delay: 0.06, clearProps: 'transform' }
			);
		}
	});

	onMount(() => {
		const onKey = (e: KeyboardEvent) => {
			if (e.key === 'Escape' && open) {
				e.preventDefault();
				closeWithAnim();
			}
		};
		document.addEventListener('keydown', onKey);
		return () => document.removeEventListener('keydown', onKey);
	});
</script>

<div
	bind:this={overlayEl}
	id="language"
	class="language"
	data-lenis-prevent
	hidden={!open}
	role="dialog"
	aria-modal="true"
	aria-labelledby="language-kicker"
>
	<div class="language__canvas">
		<p id="language-kicker" class="language__kicker">{copy.languageOverlay.kicker}</p>

		<ul class="language__list">
			<li class="language__row">
				<button
					type="button"
					class="language__item"
					class:language__item--active={currentLocale === 'en'}
					class:language__item--ghost={currentLocale !== 'en'}
					lang="en"
					onclick={() => pick('en')}
				>
					English
				</button>
			</li>
			<li class="language__row">
				<button
					type="button"
					class="language__item"
					class:language__item--active={currentLocale === 'id'}
					class:language__item--ghost={currentLocale !== 'id'}
					lang="id"
					onclick={() => pick('id')}
				>
					Bahasa Indonesia
				</button>
			</li>
		</ul>

		<p class="language__credit">
			<span class="language__credit-pre">{copy.languageOverlay.creditPre}</span>
			<a class="language__credit-name" href="/policy" onclick={closeWithAnim}>
				{copy.languageOverlay.creditName}
				<InkDoodles kind="squiggle" class="language__squiggle" />
			</a>
		</p>
	</div>
</div>
