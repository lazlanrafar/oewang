<script lang="ts">
	import type { LandingCopy } from '../data/content.ts';
	import { SITE_CONFIG } from '#lib/constants/site-config';
	import InkDoodles from './ink-doodles.svelte';

	interface Props {
		copy: LandingCopy;
	}

	let { copy }: Props = $props();
</script>

<footer id="footer" class="section section--footer">
	<p class="footer__brand">{copy.footer.brand}</p>

	<nav class="footer__nav" aria-label="Footer navigation">
		<ul>
			{#each copy.footer.navLinks as link (link.href)}
				<li>
					<a class="footer__link" href={link.href}>{link.label}</a>
				</li>
			{/each}
			<li>
				<a class="footer__hello" href="mailto:{SITE_CONFIG.supportEmail}" aria-label={copy.footer.helloAria}>
					<span class="footer__hello-script">say hello</span>
				</a>
			</li>
		</ul>
	</nav>

	<p class="footer__copyright">{copy.footer.copyright}</p>

	<p class="footer__credit">
		<span class="footer__credit-pre">{copy.footer.creditPre}</span>
		<a class="footer__credit-name" href={copy.footer.creditHref}>
			{copy.footer.creditName}
			<InkDoodles kind="squiggle" class="footer__squiggle" />
		</a>
	</p>

	<p class="footer__follow-title">{copy.footer.followTitle}</p>
	<ul class="footer__social">
		{#each copy.footer.socialLinks as item (item.label)}
			<li>
				<a
					class="footer__link"
					href={item.href}
					target={item.external ? '_blank' : undefined}
					rel={item.external ? 'noopener noreferrer' : undefined}
				>
					{item.label}
				</a>
			</li>
		{/each}
	</ul>
</footer>
