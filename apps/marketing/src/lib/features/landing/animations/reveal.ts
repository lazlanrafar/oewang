import type { AnimContext } from './core.ts';

const PHRASE_DIM = 0.24;
const CHUNK_DURATION = 2.4;

/**
 * GPU-composited scroll-scrubbed reveal for the Manifesto and Claim statements.
 * Animates pure `opacity` on short phrases (zero layout, zero text paint storms).
 */
export function initWordReveals(ctx: AnimContext): () => void {
	const { gsap, reduced } = ctx;
	const timelines: gsap.core.Timeline[] = [];

	const manifesto = document.querySelector<HTMLElement>('#intro .intro__manifesto');
	const manifestoNodes = manifesto
		? Array.from(manifesto.querySelectorAll<HTMLElement>('.phrase, .intro__doodle'))
		: [];

	const claimWrap = document.querySelector<HTMLElement>('#claim');
	const claimNodes = claimWrap ? Array.from(claimWrap.querySelectorAll<HTMLElement>('.claim__chunk')) : [];

	if (reduced) {
		if (manifestoNodes.length) gsap.set(manifestoNodes, { opacity: 1 });
		if (claimNodes.length) gsap.set(claimNodes, { opacity: 1 });
		return () => {};
	}

	const buildOpacityScrub = (trigger: HTMLElement, nodes: HTMLElement[], start: string, end: string) => {
		gsap.set(nodes, { opacity: PHRASE_DIM });
		const tl = gsap.timeline({
			defaults: { ease: 'none' },
			scrollTrigger: { trigger, start, end, scrub: 0.2 }
		});
		nodes.forEach((el, idx) => {
			tl.to(el, { opacity: 1, duration: CHUNK_DURATION }, idx);
		});
		timelines.push(tl);
	};

	if (manifesto && manifestoNodes.length) {
		buildOpacityScrub(manifesto, manifestoNodes, 'top 78%', 'bottom 58%');
	}
	if (claimWrap && claimNodes.length) {
		buildOpacityScrub(claimWrap, claimNodes, 'top 80%', 'bottom 60%');
	}

	return () => {
		timelines.forEach((tl) => {
			tl.scrollTrigger?.kill();
			tl.kill();
		});
	};
}
