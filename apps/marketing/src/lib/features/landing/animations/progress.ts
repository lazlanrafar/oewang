import type { AnimContext } from './core.ts';

/**
 * Fixed right-edge N-S compass scroll progress indicator that also acts as a
 * draggable & keyboard-accessible vertical scrollbar, cloned from moneyincheck.org.
 */
export function initCompassProgress(ctx: AnimContext): () => void {
	const { gsap, ScrollTrigger, lenis, reduced } = ctx;
	const compass = document.querySelector<HTMLElement>('.decor__compass');
	const fill = compass?.querySelector<HTMLElement>('.decor__compass-fill');
	if (!compass || !fill) return () => {};

	const setScaleY = gsap.quickSetter(fill, 'scaleY');
	const trigger = ScrollTrigger.create({
		start: 0,
		end: 'max',
		onUpdate: (self) => setScaleY(self.progress),
		onRefresh: (self) => setScaleY(self.progress)
	});

	let fadeTween: gsap.core.Tween | null = null;
	if (!reduced) {
		fadeTween = gsap.fromTo(compass, { autoAlpha: 0 }, { autoAlpha: 1, duration: 0.6, ease: 'none', delay: 1.15 });
	}

	const track = compass.querySelector<HTMLElement>('.decor__compass-line') || compass;
	compass.style.pointerEvents = 'auto';
	compass.style.cursor = 'grab';
	compass.setAttribute('role', 'scrollbar');
	compass.setAttribute('aria-orientation', 'vertical');
	compass.setAttribute('aria-label', 'Page scroll');
	compass.setAttribute('tabindex', '0');

	const maxScroll = () => Math.max(0, (document.documentElement.scrollHeight || 0) - window.innerHeight);

	const scrubTo = (clientY: number, immediate: boolean) => {
		const rect = track.getBoundingClientRect();
		const ratio = Math.min(Math.max((clientY - rect.top) / (rect.height || 1), 0), 1);
		const targetY = ratio * maxScroll();
		if (lenis) lenis.scrollTo(targetY, { immediate });
		else window.scrollTo(0, targetY);
		compass.setAttribute('aria-valuenow', String(Math.round(ratio * 100)));
	};

	let dragging = false;
	const onPointerDown = (e: PointerEvent) => {
		dragging = true;
		compass.setPointerCapture(e.pointerId);
		compass.style.cursor = 'grabbing';
		scrubTo(e.clientY, true);
		e.preventDefault();
	};
	const onPointerMove = (e: PointerEvent) => {
		if (dragging) scrubTo(e.clientY, true);
	};
	const onPointerEnd = (e: PointerEvent) => {
		if (!dragging) return;
		dragging = false;
		compass.style.cursor = 'grab';
		try {
			compass.releasePointerCapture(e.pointerId);
		} catch {
			// already released
		}
	};

	const onKeyDown = (e: KeyboardEvent) => {
		const step = window.innerHeight * (e.key === 'PageDown' || e.key === 'PageUp' ? 0.9 : 0.12);
		let delta = 0;
		if (e.key === 'ArrowDown' || e.key === 'PageDown') delta = step;
		else if (e.key === 'ArrowUp' || e.key === 'PageUp') delta = -step;
		else if (e.key === 'Home') delta = -maxScroll();
		else if (e.key === 'End') delta = maxScroll();
		else return;

		e.preventDefault();
		const nextY = Math.min(Math.max(window.scrollY + delta, 0), maxScroll());
		if (lenis) lenis.scrollTo(nextY);
		else window.scrollTo(0, nextY);
	};

	compass.addEventListener('pointerdown', onPointerDown);
	compass.addEventListener('pointermove', onPointerMove);
	compass.addEventListener('pointerup', onPointerEnd);
	compass.addEventListener('pointercancel', onPointerEnd);
	compass.addEventListener('keydown', onKeyDown);

	return () => {
		trigger.kill();
		fadeTween?.kill();
		compass.removeEventListener('pointerdown', onPointerDown);
		compass.removeEventListener('pointermove', onPointerMove);
		compass.removeEventListener('pointerup', onPointerEnd);
		compass.removeEventListener('pointercancel', onPointerEnd);
		compass.removeEventListener('keydown', onKeyDown);
	};
}
