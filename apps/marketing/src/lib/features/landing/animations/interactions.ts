import type { AnimContext } from './core.ts';

/**
 * Lightweight, zero-reflow scroll interactions:
 * - Polaroid scroll reveal batching
 * - Active header nav link highlight on scroll
 */
export function initInteractionsAndFit(ctx: AnimContext): () => void {
	const { gsap, ScrollTrigger, reduced } = ctx;
	const cleanups: Array<() => void> = [];

	// 1. Polaroid scroll reveal
	const polaroids = Array.from(document.querySelectorAll<HTMLElement>('.author__polaroid'));
	if (polaroids.length) {
		const batchTriggers = ScrollTrigger.batch(polaroids, {
			start: 'top 75%',
			onEnter: (batch) => {
				batch.forEach((el, idx) => {
					if (reduced) el.classList.add('is-colored');
					else gsap.delayedCall(idx * 0.1, () => el.classList.add('is-colored'));
				});
			},
			onLeaveBack: (batch) => {
				batch.forEach((el) => el.classList.remove('is-colored'));
			}
		});
		cleanups.push(() => batchTriggers.forEach((t) => t.kill()));
	}

	// 2. Active nav section highlight on scroll
	const navMap: Array<{ section: string; link: string }> = [
		{ section: '#intro', link: '.header__link--intro' },
		{ section: '#product', link: '.header__link--book' },
		{ section: '#author', link: '.header__link--author' }
	];
	const allLinks = navMap
		.map((m) => document.querySelector<HTMLElement>(m.link))
		.filter((el): el is HTMLElement => Boolean(el));

	navMap.forEach(({ section, link }) => {
		const target = document.querySelector<HTMLElement>(section);
		const navLink = document.querySelector<HTMLElement>(link);
		if (!target || !navLink) return;
		const st = ScrollTrigger.create({
			trigger: target,
			start: 'top 45%',
			end: 'bottom 45%',
			onToggle: ({ isActive }) => {
				if (!isActive) return;
				allLinks.forEach((l) => l.classList.remove('header__link--active'));
				navLink.classList.add('header__link--active');
			}
		});
		cleanups.push(() => st.kill());
	});

	return () => {
		cleanups.forEach((fn) => fn());
	};
}
