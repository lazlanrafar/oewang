<script lang="ts">
	import { onMount } from 'svelte';
	import gsap from 'gsap';
	import type { LandingCopy } from '../data/content.ts';
	import { SITE_CONFIG } from '#lib/constants/site-config';
	import InkDoodles from './ink-doodles.svelte';

	interface Props {
		copy: LandingCopy;
		open: boolean;
		onClose: () => void;
	}

	let { copy, open, onClose }: Props = $props();

	let activeId = $state('web');
	let rootEl: HTMLDivElement | undefined = $state();
	let cardEl: HTMLDivElement | undefined = $state();
	let scrollEl: HTMLDivElement | undefined = $state();
	let closeBtnEl: HTMLButtonElement | undefined = $state();
	let coverWrapEl: HTMLDivElement | undefined = $state();
	let titleEl: HTMLHeadingElement | undefined = $state();
	let synopsisEl: HTMLDivElement | undefined = $state();

	const activeChannel = $derived(
		copy.lightbox.channels.find((c) => c.id === activeId) ?? copy.lightbox.channels[0]
	);

	function selectTab(id: string) {
		if (id === activeId) return;
		const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
		const targets = [coverWrapEl, titleEl, synopsisEl].filter(Boolean);
		if (reduced || !targets.length) {
			activeId = id;
			return;
		}
		gsap.killTweensOf(targets);
		gsap.to(targets, {
			opacity: 0,
			duration: 0.14,
			ease: 'power1.in',
			onComplete: () => {
				activeId = id;
				gsap.to(targets, { opacity: 1, duration: 0.28, ease: 'power2.out' });
			}
		});
	}

	function handleClose() {
		const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
		if (reduced || !rootEl || !cardEl) {
			onClose();
			return;
		}
		gsap
			.timeline({
				onComplete: () => {
					if (rootEl && cardEl) gsap.set([rootEl, cardEl], { clearProps: 'all' });
					onClose();
				}
			})
			.to(cardEl, { opacity: 0, y: 24, duration: 0.2, ease: 'power2.in' })
			.to(rootEl, { opacity: 0, duration: 0.2, ease: 'power2.in' }, '<0.04');
	}

	$effect(() => {
		if (!open || !rootEl || !cardEl) return;
		if (scrollEl) scrollEl.scrollTop = 0;
		const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
		if (reduced) {
			gsap.set(rootEl, { opacity: 1 });
			gsap.set(cardEl, { opacity: 1, y: 0 });
		} else {
			gsap
				.timeline()
				.fromTo(rootEl, { opacity: 0 }, { opacity: 1, duration: 0.25, ease: 'power2.out' })
				.fromTo(cardEl, { opacity: 0, y: 36 }, { opacity: 1, y: 0, duration: 0.38, ease: 'power3.out' }, '<0.04');
		}
		closeBtnEl?.focus();
	});

	onMount(() => {
		const onKey = (e: KeyboardEvent) => {
			if (e.key === 'Escape' && open) {
				e.preventDefault();
				handleClose();
			}
		};
		document.addEventListener('keydown', onKey, true);
		return () => document.removeEventListener('keydown', onKey, true);
	});
</script>

<div
	bind:this={rootEl}
	id="lightbox"
	class="lightbox"
	data-lenis-prevent
	hidden={!open}
	role="dialog"
	aria-modal="true"
	aria-labelledby="lightbox-eyebrow"
>
	<div class="lightbox__backdrop" aria-hidden="true" onclick={handleClose}></div>

	<div bind:this={cardEl} class="lightbox__card">
		<button
			bind:this={closeBtnEl}
			type="button"
			class="lightbox__close"
			aria-label={copy.lightbox.closeAria}
			onclick={handleClose}
		>
			<svg width="20" height="20" viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.8">
				<path d="M4 4l12 12M16 4 4 16" stroke-linecap="round" />
			</svg>
		</button>

		<div bind:this={scrollEl} class="lightbox__scroll">
			<span class="lightbox__coord lightbox__coord--1" aria-hidden="true">ƒ 10.-</span>
			<span class="lightbox__coord lightbox__coord--2" aria-hidden="true">1926</span>
			<span class="lightbox__coord lightbox__coord--3" aria-hidden="true">OWE1</span>
			<span class="lightbox__coord lightbox__coord--4" aria-hidden="true">DJB</span>

			<p id="lightbox-eyebrow" class="lightbox__eyebrow">{copy.lightbox.eyebrow}</p>

			<div class="lightbox__tabs" role="tablist">
				{#each copy.lightbox.channels as ch (ch.id)}
					<button
						type="button"
						role="tab"
						id="lightbox-tab-{ch.id}"
						class="lightbox__tab"
						class:is-active={activeChannel.id === ch.id}
						aria-selected={activeChannel.id === ch.id}
						onclick={() => selectTab(ch.id)}
					>
						<span class="lightbox__badge">{ch.badge}</span>
						<span class="lightbox__tab-label">{ch.tabLabel}</span>
					</button>
				{/each}
			</div>

			<div class="lightbox__edition" role="tabpanel" aria-labelledby="lightbox-tab-{activeChannel.id}">
				<!-- SaaS Surface Spec Card (replaces hardcover book image) -->
				<div bind:this={coverWrapEl} class="lightbox__surface-card">
					<div class="surface-card__top">
						<span class="surface-card__pill">{activeChannel.badge} SURFACE</span>
						<img src="/img/coin.webp" alt="" aria-hidden="true" width="44" height="44" />
					</div>
					<p class="surface-card__endpoint">{activeChannel.endpoint}</p>
					<h3 class="surface-card__name">{activeChannel.titleMain}</h3>
					<dl class="surface-card__specs">
						{#each activeChannel.specs as spec (spec.label)}
							<div class="surface-card__row">
								<dt>{spec.label}</dt>
								<dd>{spec.value}</dd>
							</div>
						{/each}
					</dl>
				</div>

				<div class="lightbox__corner" aria-hidden="true">
					<InkDoodles kind="smoker" class="lightbox__smoker" />
					<span class="lightbox__coord lightbox__coord--5">Saldo</span>
					<span class="lightbox__coord lightbox__coord--6">ƒ 25.-</span>
				</div>

				<div class="lightbox__info">
					<h2 bind:this={titleEl} class="lightbox__title">
						<span class="lightbox__title-main">{activeChannel.titleMain}</span>
						<span class="lightbox__title-sub">{activeChannel.titleSub}</span>
					</h2>

					<div bind:this={synopsisEl} class="lightbox__synopsis">
						{#each activeChannel.synopsis as para, idx (idx)}
							<p>
								{#each para as seg, sIdx (`${idx}-${sIdx}`)}
									{#if seg.strong}
										<strong class="book__em--name">{seg.text}</strong>
									{:else if seg.em}
										<em class="book__em">{seg.text}</em>
									{:else}
										{seg.text}
									{/if}
								{/each}
							</p>
						{/each}
					</div>

					<ul class="lightbox__options">
						{#each activeChannel.options as opt (opt.id)}
							<li>
								<a
									class="lightbox__option"
									class:lightbox__option--print={opt.primary}
									href={opt.href ?? SITE_CONFIG.appUrl}
									target={opt.href?.startsWith('http') ? '_blank' : undefined}
									rel={opt.href?.startsWith('http') ? 'noopener noreferrer' : undefined}
									onclick={() => {
										if (opt.href && !opt.href.startsWith('http')) handleClose();
									}}
								>
									<span class="lightbox__option-name">{opt.name}</span>
									<span class="lightbox__option-price">{opt.price}</span>
									{#if opt.note}
										<span class="lightbox__option-note">{opt.note}</span>
									{/if}
									{#if opt.bar}
										<span class="lightbox__option-bar">{opt.bar}</span>
									{/if}
								</a>
							</li>
						{/each}
					</ul>

					<p class="lightbox__distrib">
						{copy.lightbox.distribLead}
						<a class="lightbox__contact" href="mailto:{SITE_CONFIG.supportEmail}">
							{copy.lightbox.distribCta}
						</a>
					</p>
				</div>
			</div>
		</div>
	</div>
</div>
