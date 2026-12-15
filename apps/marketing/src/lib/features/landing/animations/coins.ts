import type { AnimContext } from './core.ts';

const COIN_SRC = '/img/coin.webp';
const INITIAL_MIN_MS = 2500;
const INITIAL_MAX_MS = 4000;
const NEXT_MIN_MS = 8000;
const NEXT_MAX_MS = 16000;
const FALL_MIN_SEC = 5;
const FALL_MAX_SEC = 8;

const rand = (min: number, max: number) => min + Math.random() * (max - min);

/**
 * Periodically spawns a falling, rotating antique Dutch East Indies silver 1 Gulden coin
 * drifting across the viewport, cloned from moneyincheck.org's coins module.
 */
export function initFallingCoins(ctx: AnimContext): () => void {
	const staticCoins = Array.from(document.querySelectorAll<HTMLElement>('.decor__coin'));
	if (ctx.reduced) return () => {};

	staticCoins.forEach((el) => {
		el.style.display = 'none';
	});

	const getRem = () => parseFloat(getComputedStyle(document.documentElement).fontSize) || 10;
	let timer: ReturnType<typeof setTimeout> | null = null;
	let activeCoin: HTMLImageElement | null = null;
	let activeTimeline: gsap.core.Timeline | null = null;
	let stopped = false;

	const spawn = () => {
		if (stopped || document.hidden || activeCoin) return;
		const rem = getRem();
		const sizeRem = window.matchMedia('(max-width: 1080px)').matches ? 8 : 11.1;
		const sizePx = rem * sizeRem;

		const coin = document.createElement('img');
		coin.src = COIN_SRC;
		coin.alt = '';
		coin.setAttribute('aria-hidden', 'true');
		coin.className = 'falling-coin';
		coin.style.cssText = [
			'position: fixed',
			'top: 0',
			'left: 0',
			`width: ${sizeRem}rem`,
			'height: auto',
			'pointer-events: none',
			'user-select: none',
			'z-index: 80',
			'will-change: transform'
		].join(';');

		const margin = sizePx;
		const x = rand(margin, Math.max(margin, window.innerWidth - sizePx - margin));
		const duration = rand(FALL_MIN_SEC, FALL_MAX_SEC);
		const spin = rand(150, 340) * (Math.random() < 0.5 ? 1 : -1);

		ctx.gsap.set(coin, { x, y: -sizePx * 1.4, rotation: rand(-160, 160), xPercent: 0 });
		document.body.appendChild(coin);
		activeCoin = coin;

		activeTimeline = ctx.gsap.timeline({
			onComplete() {
				coin.remove();
				if (activeCoin === coin) {
					activeCoin = null;
					activeTimeline = null;
				}
			}
		});

		activeTimeline.to(coin, { y: window.innerHeight + sizePx * 1.4, duration, ease: 'sine.in' }, 0);
		activeTimeline.to(coin, { rotation: `+=${spin}`, duration, ease: 'none' }, 0);
	};

	const schedule = (minMs = NEXT_MIN_MS, maxMs = NEXT_MAX_MS) => {
		if (stopped) return;
		if (timer) clearTimeout(timer);
		timer = setTimeout(() => {
			spawn();
			schedule();
		}, rand(minMs, maxMs));
	};

	const onVisibility = () => {
		if (document.hidden) {
			if (timer) {
				clearTimeout(timer);
				timer = null;
			}
			activeTimeline?.pause();
		} else {
			activeTimeline?.resume();
			schedule();
		}
	};

	document.addEventListener('visibilitychange', onVisibility);
	ctx.loaderDone.then(() => {
		if (!stopped) schedule(INITIAL_MIN_MS, INITIAL_MAX_MS);
	});

	return () => {
		stopped = true;
		if (timer) clearTimeout(timer);
		document.removeEventListener('visibilitychange', onVisibility);
		activeTimeline?.kill();
		activeCoin?.remove();
		staticCoins.forEach((el) => {
			el.style.display = '';
		});
	};
}
