<script lang="ts">
	import type { LandingCopy } from '../data/content.ts';
	import { SITE_CONFIG } from '#lib/constants/site-config';

	interface Props {
		copy: LandingCopy;
	}

	let { copy }: Props = $props();
</script>

<section id="claim" class="section section--claim">
	<div class="claim__wrap">
		<p class="claim__line claim__line--a claim__chunk">{copy.claim.lineA}</p>
		<p class="claim__line claim__line--b claim__chunk">{copy.claim.lineB}</p>

		<div class="claim__cta">
			<a
				class="hero__cta-primary"
				href={SITE_CONFIG.signUpUrl}
				target="_blank"
				rel="noopener noreferrer"
			>
				{copy.claim.ctaPrimary}
			</a>
		</div>
	</div>
</section>
