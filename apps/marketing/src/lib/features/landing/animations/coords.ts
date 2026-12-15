import type { AnimContext } from './core.ts';

/**
 * Animates archival ledger annotations:
 * - Above-the-fold coords pop in staggered in emerald (#00846a) then settle to ink
 * - Below-the-fold coords queue in via ScrollTrigger
 * - Lenis scroll velocity drives a damped spring vertical drift & subtle scale
 */
export function initCoordsAnimation(ctx: AnimContext): () => void {
	const { gsap, ScrollTrigger, lenis, reduced } = ctx;
	const coords = gsap.utils.toArray<HTMLElement>('.coord');
	if (!coords.length || reduced) return () => {};

	const GREEN = '#10bc9a';
	const INK = '#121212';
	const QUEUE_INTERVAL = 0.14;

	const atf = coords.filter((el) => el.hasAttribute('data-atf'));
	const btf = coords.filter((el) => !el.hasAttribute('data-atf'));

	gsap.set(coords, { opacity: 0, '--pop': 0.85, color: GREEN });

	let destroyed = false;
	const delayedCalls: gsap.core.Tween[] = [];
	const triggers: ScrollTrigger[] = [];

	const popIn = (el: HTMLElement) => {
		if (destroyed) return;
		gsap.killTweensOf(el);
		gsap
			.timeline()
			.set(el, { color: GREEN })
			.to(el, { opacity: 0.9, '--pop': 1, duration: 0.45, ease: 'power2.out' })
			.to(el, {
				opacity: 0.47,
				color: INK,
				duration: 0.9,
				ease: 'power1.inOut',
				clearProps: 'opacity,color'
			});
	};

	const popOut = (el: HTMLElement) => {
		if (destroyed) return;
		gsap.killTweensOf(el);
		gsap.to(el, { opacity: 0, '--pop': 0.85, color: GREEN, duration: 0.3, ease: 'power2.in', overwrite: true });
	};

	ctx.loaderDone.then(() => {
		if (destroyed) return;
		atf.forEach((el, idx) => {
			delayedCalls.push(gsap.delayedCall(1.25 + idx * 0.18, () => popIn(el)));
		});
	});

	const queue: HTMLElement[] = [];
	let draining = false;

	const drain = () => {
		if (destroyed) return;
		const next = queue.shift();
		if (!next) {
			draining = false;
			return;
		}
		draining = true;
		popIn(next);
		delayedCalls.push(gsap.delayedCall(QUEUE_INTERVAL, drain));
	};

	const enqueue = (el: HTMLElement) => {
		if (!queue.includes(el)) {
			queue.push(el);
			if (!draining) drain();
		}
	};

	const leave = (el: HTMLElement) => {
		const idx = queue.indexOf(el);
		if (idx !== -1) queue.splice(idx, 1);
		else popOut(el);
	};

	btf.forEach((el) => {
		triggers.push(
			ScrollTrigger.create({
				trigger: el,
				start: 'top bottom',
				onEnter: () => enqueue(el),
				onLeaveBack: () => leave(el)
			})
		);
	});

	const wrapper = document.querySelector<HTMLElement>('.decor__coords');
	let tick: (() => void) | null = null;
	if (wrapper && lenis) {
		let velSmooth = 0;
		let pos = 0;
		let springV = 0;
		let last = -1;

		tick = () => {
			velSmooth += (lenis.velocity - velSmooth) * 0.12;
			const target = Math.min(Math.max(velSmooth, 0) / 22, 1) * 7;
			springV += (target - pos) * 0.045;
			springV *= 0.88;
			pos += springV;
			if (Math.abs(pos) < 0.005 && Math.abs(springV) < 0.005) {
				pos = 0;
				springV = 0;
			}
			if (Math.abs(pos - last) >= 0.004) {
				last = pos;
				wrapper.style.setProperty('--coord-drift-y', `${(-pos).toFixed(3)}px`);
				wrapper.style.setProperty('--coord-drift-s', (1 - (pos / 7) * 0.07).toFixed(4));
			}
		};
		gsap.ticker.add(tick);
	}

	return () => {
		destroyed = true;
		delayedCalls.forEach((c) => c.kill());
		triggers.forEach((t) => t.kill());
		if (tick) gsap.ticker.remove(tick);
		coords.forEach((el) => gsap.killTweensOf(el));
	};
}
