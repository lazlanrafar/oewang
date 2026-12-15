import gsap from 'gsap';
import { ScrollTrigger } from 'gsap/ScrollTrigger';
import Lenis from 'lenis';

export interface AnimContext {
	gsap: typeof gsap;
	ScrollTrigger: typeof ScrollTrigger;
	lenis: Lenis | null;
	reduced: boolean;
	loaderDone: Promise<void>;
	stopScroll: () => void;
	startScroll: () => void;
	cleanup: Array<() => void>;
}

export function syncGridMetrics(): () => void {
	const apply = () => {
		const root = document.documentElement;
		const dpr = Math.round((window.devicePixelRatio || 1) * 100) / 100 || 1;
		const snap = (v: number) => Math.round((Math.round(v * dpr) / dpr) * 1000) / 1000;
		const rem = parseFloat(getComputedStyle(root).fontSize) || 10;
		const compact = window.matchMedia('(max-width: 1080px)').matches;
		const px = snap(compact ? window.innerWidth * 0.25 : 20 * rem);
		const pageW = Math.min(window.innerWidth, 172.8 * rem);
		const ox = snap(compact ? window.innerWidth * 0.125 : (window.innerWidth - pageW) / 2 + 16.4 * rem);
		const oy = snap(px / 2);
		const line = snap(Math.max(1, Math.round(dpr)) / dpr);

		root.style.setProperty('--g-px', `${px}px`);
		root.style.setProperty('--g-py', `${px}px`);
		root.style.setProperty('--g-ox', `${ox}px`);
		root.style.setProperty('--g-oy', `${oy}px`);
		root.style.setProperty('--g-line', `${line}px`);
	};

	apply();
	let resizeTimer: ReturnType<typeof setTimeout> | null = null;
	const onResize = () => {
		if (resizeTimer) clearTimeout(resizeTimer);
		resizeTimer = setTimeout(apply, 120);
	};
	window.addEventListener('resize', onResize, { passive: true });

	return () => {
		if (resizeTimer) clearTimeout(resizeTimer);
		window.removeEventListener('resize', onResize);
	};
}

export function createAnimContext(loaderDone: Promise<void>): AnimContext {
	gsap.registerPlugin(ScrollTrigger);
	const reduced = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
	const cleanup: Array<() => void> = [];

	let lenis: Lenis | null = null;
	let rafTicker: ((time: number) => void) | null = null;

	if (!reduced) {
		lenis = new Lenis({
			duration: 0.72,
			smoothWheel: true,
			wheelMultiplier: 1.05
		});
		lenis.on('scroll', ScrollTrigger.update);
		rafTicker = (time: number) => {
			lenis?.raf(time * 1000);
		};
		gsap.ticker.add(rafTicker);
		gsap.ticker.lagSmoothing(500, 33);

		cleanup.push(() => {
			if (rafTicker) gsap.ticker.remove(rafTicker);
			lenis?.destroy();
		});
	}

	document.documentElement.classList.add('is-ready');
	if (reduced) document.documentElement.classList.add('is-reduced');

	const onAnchorClick = (event: MouseEvent) => {
		if (event.defaultPrevented) return;
		const target = event.target as HTMLElement | null;
		const link = target?.closest('a[href^="#"]') as HTMLAnchorElement | null;
		if (!link) return;
		const href = link.getAttribute('href');
		if (!href || href.length < 2) return;
		const dest = document.querySelector(href);
		if (!dest) return;
		event.preventDefault();
		if (lenis) {
			const dist = Math.abs(dest.getBoundingClientRect().top);
			const duration = Math.min(1.6, Math.max(0.75, dist / 2800));
			lenis.scrollTo(dest as HTMLElement, { duration });
		} else {
			dest.scrollIntoView({ behavior: reduced ? 'auto' : 'smooth' });
		}
	};

	document.addEventListener('click', onAnchorClick);
	cleanup.push(() => {
		document.removeEventListener('click', onAnchorClick);
		document.documentElement.classList.remove('is-ready', 'is-reduced');
		document.documentElement.style.overflow = '';
	});

	return {
		gsap,
		ScrollTrigger,
		lenis,
		reduced,
		loaderDone,
		stopScroll() {
			lenis?.stop();
			document.documentElement.style.overflow = 'hidden';
		},
		startScroll() {
			lenis?.start();
			document.documentElement.style.overflow = '';
		},
		cleanup
	};
}
