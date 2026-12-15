import { LOADER_ANNOTATIONS } from '../data/coordinates.ts';

const LEFT_SLOTS: Array<[number, number]> = [
	[-16, -9],
	[-18.5, 2],
	[-14, 11]
];
const RIGHT_SLOTS: Array<[number, number]> = [
	[16.5, -8],
	[19, 3],
	[14.5, 11.5]
];
const ANGLES = [-7, 5, -4.5, 7.5, -6, 4];
const OPACITIES = [0.9, 0.56, 0.34];

const SESSION_KEY = 'oewang-preloader-seen';

/**
 * Snappy archival grid preloader with rotating 1921 Dutch East Indies silver 1 Gulden coin.
 * Plays once per browser session (~950ms total) so navigation back from /policy is instant.
 */
export function runPreloader(): { done: Promise<void>; destroy: () => void } {
	if (
		window.matchMedia('(prefers-reduced-motion: reduce)').matches ||
		sessionStorage.getItem(SESSION_KEY) === '1'
	) {
		return { done: Promise.resolve(), destroy: () => {} };
	}
	sessionStorage.setItem(SESSION_KEY, '1');

	const el = document.createElement('div');
	el.id = 'loader';
	el.setAttribute('aria-hidden', 'true');
	el.innerHTML = `
		<div class="loader__grid"></div>
		<div class="loader__stage">
			<img class="loader__coin" src="/img/coin.webp" alt="" />
		</div>
	`;
	document.body.appendChild(el);
	document.documentElement.style.overflow = 'hidden';

	const stage = el.querySelector<HTMLElement>('.loader__stage')!;
	const grid = el.querySelector<HTMLElement>('.loader__grid')!;

	const START_SX = 1.5;
	let sx = START_SX;

	const syncGrid = () => {
		const styles = getComputedStyle(document.documentElement);
		const gx = parseFloat(styles.getPropertyValue('--g-px')) || 200;
		const ox = parseFloat(styles.getPropertyValue('--g-ox')) || 0;
		const oy = parseFloat(styles.getPropertyValue('--g-oy')) || 0;
		const cx = window.innerWidth / 2;
		const cy = window.innerHeight / 2;
		grid.style.backgroundSize = `${sx * gx}px ${sx * gx}px`;
		grid.style.backgroundPosition = `${cx + sx * (ox - cx)}px ${cy + sx * (oy - cy)}px`;
	};
	syncGrid();

	let count = 0;
	let leftIdx = 0;
	let rightIdx = 0;
	const activeNodes: HTMLSpanElement[] = [];

	const spawnNote = () => {
		const isLeft = count % 2 === 0;
		const pool = isLeft ? LEFT_SLOTS : RIGHT_SLOTS;
		const [mx, my] = pool[(isLeft ? leftIdx++ : rightIdx++) % pool.length];
		const span = document.createElement('span');
		span.className = 'loader__move';
		span.textContent = LOADER_ANNOTATIONS[count % LOADER_ANNOTATIONS.length];
		span.style.setProperty('--mx', `${mx}rem`);
		span.style.setProperty('--my', `${my}rem`);
		span.style.setProperty('--mr', `${ANGLES[count % ANGLES.length]}deg`);
		stage.appendChild(span);
		count++;

		activeNodes.unshift(span);
		activeNodes.forEach((node, idx) => {
			if (idx < OPACITIES.length) node.style.setProperty('--mo', String(OPACITIES[idx]));
		});
		if (activeNodes.length > OPACITIES.length) {
			const oldest = activeNodes.pop()!;
			oldest.classList.add('is-out');
			setTimeout(() => oldest.remove(), 260);
		}
		requestAnimationFrame(() => span.classList.add('is-in'));
	};

	spawnNote();
	const intervalId = setInterval(spawnNote, 210);

	let resolveDone!: () => void;
	const done = new Promise<void>((res) => {
		resolveDone = res;
	});

	let destroyed = false;
	let rafId = 0;
	let removeTimer: ReturnType<typeof setTimeout> | null = null;

	const leave = () => {
		if (destroyed) return;
		clearInterval(intervalId);
		el.classList.add('is-leaving');

		const start = performance.now();
		const ZOOM_MS = 420;
		const easeInOutCubic = (u: number) => (u < 0.5 ? 4 * u * u * u : 1 - (-2 * u + 2) ** 3 / 2);

		const step = (now: number) => {
			if (destroyed) return;
			const p = Math.min(1, (now - start) / ZOOM_MS);
			sx = START_SX + (1 - START_SX) * easeInOutCubic(p);
			syncGrid();
			if (p < 1) {
				rafId = requestAnimationFrame(step);
				return;
			}
			document.documentElement.style.overflow = '';
			resolveDone();
			el.classList.add('is-done');
			removeTimer = setTimeout(() => el.remove(), 320);
		};
		rafId = requestAnimationFrame(step);
	};

	const holdTimer = setTimeout(leave, 520);

	const destroy = () => {
		if (destroyed) return;
		destroyed = true;
		clearTimeout(holdTimer);
		clearInterval(intervalId);
		if (removeTimer) clearTimeout(removeTimer);
		cancelAnimationFrame(rafId);
		document.documentElement.style.overflow = '';
		el.remove();
		resolveDone();
	};

	return { done, destroy };
}
