import type { AnimContext } from './core.ts';

/**
 * Hero entrance choreography cloned from moneyincheck.org:
 * Runs after the preloader finishes zooming out, revealing the sculptural
 * centerpiece, arched S-C-R-O-L-L letters, kicker, giant emerald display
 * lines, byline, and ink figure, plus continuous sine-wave scroll letters.
 */
export function initHeroAnimation(ctx: AnimContext): () => void {
	const { gsap, reduced } = ctx;
	const hero = document.querySelector<HTMLElement>('#hero');
	if (!hero) return () => {};

	const kicker = hero.querySelector<HTMLElement>('.hero__kicker');
	const titleLines = hero.querySelectorAll<HTMLElement>('.hero__title-line');
	const bottom = hero.querySelector<HTMLElement>('.hero__bottom');
	const scrollWrap = hero.querySelector<HTMLElement>('.hero__scroll');
	const scrollLetters = hero.querySelectorAll<HTMLElement>('.hero__scroll-letter');
	const smoker = hero.querySelector<HTMLElement>('.hero__smoker');

	if (reduced) return () => {};

	const timelines: gsap.core.Animation[] = [];
	let destroyed = false;

	if (scrollLetters.length) {
		gsap.set(scrollLetters, { xPercent: -50, yPercent: -50 });
		timelines.push(
			gsap.to(scrollLetters, {
				y: -5,
				duration: 1.3,
				ease: 'sine.inOut',
				repeat: -1,
				yoyo: true,
				stagger: 0.16
			})
		);
	}

	const revealTargets = [kicker, ...Array.from(titleLines), bottom, scrollWrap, smoker].filter(
		(el): el is HTMLElement => Boolean(el)
	);
	gsap.set(revealTargets, { autoAlpha: 0 });

	ctx.loaderDone.then(() => {
		if (destroyed) return;
		const tl = gsap.timeline({ defaults: { ease: 'power3.out' } });
		if (kicker) {
			tl.fromTo(kicker, { autoAlpha: 0, y: 14 }, { autoAlpha: 1, y: 0, duration: 0.5 }, 0.05);
		}
		if (titleLines.length) {
			tl.fromTo(titleLines, { autoAlpha: 0, y: 40 }, { autoAlpha: 1, y: 0, duration: 0.65, stagger: 0.1 }, 0.12);
		}
		if (bottom) {
			tl.fromTo(bottom, { autoAlpha: 0, y: 14 }, { autoAlpha: 1, y: 0, duration: 0.5 }, 0.42);
		}
		if (scrollWrap) {
			tl.fromTo(scrollWrap, { autoAlpha: 0 }, { autoAlpha: 1, duration: 0.45, ease: 'none' }, 0.55);
		}
		if (smoker) {
			tl.fromTo(smoker, { autoAlpha: 0, y: 8 }, { autoAlpha: 1, y: 0, duration: 0.5 }, 0.6);
		}
		timelines.push(tl);
	});

	return () => {
		destroyed = true;
		timelines.forEach((t) => t.kill());
		gsap.set(revealTargets, { clearProps: 'all' });
	};
}
