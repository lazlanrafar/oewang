<script lang="ts">
	import type { LandingCopy } from '../data/content.ts';
	import { SITE_CONFIG } from '#lib/constants/site-config';

	interface Props {
		copy: LandingCopy;
		onOpenLightbox: () => void;
	}

	let { copy, onOpenLightbox }: Props = $props();

	let activeTab = $state<'ledger' | 'ai' | 'channels' | 'vault'>('ledger');
</script>

<section id="product" class="section section--product">
	<div class="product__meta">
		<span class="product__meta-title">{copy.product.metaTitle}</span>
		<span class="product__meta-subline">{copy.product.metaSubline}</span>
	</div>

	<div class="specimen__nav" role="tablist" aria-label={copy.product.tabsAria}>
		{#each copy.product.tabs as tab, idx (tab.id)}
			<button
				type="button"
				role="tab"
				class="specimen__tab"
				class:is-active={activeTab === tab.id}
				aria-selected={activeTab === tab.id}
				onclick={() => (activeTab = tab.id)}
			>
				<span class="specimen__tab-num">0{idx + 1}</span>
				<span class="specimen__tab-label">{tab.label}</span>
			</button>
		{/each}
	</div>

	<div class="specimen" role="tabpanel">
		{#if activeTab === 'ledger'}
			{@const spec = copy.product.specimen.ledger}
			<div class="specimen__plate">
				<div class="specimen__plate-head">
					<span class="specimen__plate-route">{spec.route}</span>
					<span class="specimen__plate-stamp">{spec.stamp}</span>
				</div>

				<div class="specimen__summary">
					{#each spec.stats as stat (stat.label)}
						<div class="specimen__stat">
							<span class="specimen__stat-label">{stat.label}</span>
							<span class="specimen__stat-val" class:is-green={stat.positive}>{stat.value}</span>
						</div>
					{/each}
				</div>

				<ul class="specimen__ledger">
					{#each spec.rows as row (row.name)}
						<li class="specimen__ledger-row">
							<span class="specimen__ledger-date">{row.date}</span>
							<span class="specimen__ledger-desc">
								{row.name} <em>{row.meta}</em>
							</span>
							<span class="specimen__ledger-wallet">{row.wallet}</span>
							<span class="specimen__ledger-amt" class:is-green={row.positive}>{row.amount}</span>
						</li>
					{/each}
				</ul>
			</div>

			<div class="specimen__aside">
				<span class="specimen__hand">{spec.hand}</span>
				<h3 class="specimen__title">{spec.title}</h3>
				<p class="specimen__copy">{spec.body}</p>
				<div class="specimen__actions">
					<a class="specimen__cta" href={SITE_CONFIG.signUpUrl} target="_blank" rel="noopener noreferrer">
						{copy.product.primaryCta}
					</a>
					<button type="button" class="specimen__link" onclick={onOpenLightbox}>
						{copy.product.secondaryCta}
					</button>
				</div>
			</div>
		{:else if activeTab === 'ai'}
			{@const spec = copy.product.specimen.ai}
			<div class="specimen__plate">
				<div class="specimen__plate-head">
					<span class="specimen__plate-route">{spec.route}</span>
					<span class="specimen__plate-stamp">{spec.stamp}</span>
				</div>

				<ul class="specimen__ledger">
					<li class="specimen__ledger-row">
						<span class="specimen__ledger-date">{spec.draft.label}</span>
						<span class="specimen__ledger-desc">
							{spec.draft.name} <em>{spec.draft.meta}</em>
						</span>
						<span class="specimen__ledger-wallet">{spec.draft.status}</span>
						<span class="specimen__ledger-amt is-green">{spec.draft.amount}</span>
					</li>
				</ul>

				<div class="specimen__gauges">
					{#each spec.gauges as gauge (gauge.label)}
						<div class="specimen__gauge">
							<div class="specimen__gauge-meta">
								<span>{gauge.label}</span>
								<em>{gauge.value}</em>
							</div>
							<div class="specimen__gauge-bar"><span style="width: {gauge.pct}%"></span></div>
						</div>
					{/each}
				</div>
			</div>

			<div class="specimen__aside">
				<span class="specimen__hand">{spec.hand}</span>
				<h3 class="specimen__title">{spec.title}</h3>
				<p class="specimen__copy">{spec.body}</p>
				<div class="specimen__actions">
					<a class="specimen__cta" href={SITE_CONFIG.signUpUrl} target="_blank" rel="noopener noreferrer">
						{copy.product.primaryCta}
					</a>
					<a class="specimen__link" href="/policy#ai-processing">{spec.secondaryLink}</a>
				</div>
			</div>
		{:else if activeTab === 'channels'}
			{@const spec = copy.product.specimen.channels}
			<div class="specimen__plate">
				<div class="specimen__plate-head">
					<span class="specimen__plate-route">{spec.route}</span>
					<span class="specimen__plate-stamp">{spec.stamp}</span>
				</div>

				<ul class="specimen__ledger">
					{#each spec.rows as row (row.command)}
						<li class="specimen__ledger-row">
							<span class="specimen__ledger-date">{row.source}</span>
							<span class="specimen__ledger-desc">
								<code>{row.command}</code> <em>{row.meta}</em>
							</span>
							<span class="specimen__ledger-wallet">{row.tag}</span>
							<span class="specimen__ledger-amt" class:is-green={row.positive}>{row.value}</span>
						</li>
					{/each}
				</ul>
			</div>

			<div class="specimen__aside">
				<span class="specimen__hand">{spec.hand}</span>
				<h3 class="specimen__title">{spec.title}</h3>
				<p class="specimen__copy">{spec.body}</p>
				<div class="specimen__actions">
					<button type="button" class="specimen__cta" onclick={onOpenLightbox}>
						{copy.product.secondaryCta}
					</button>
					<a class="specimen__link" href="/policy#channels-integrations">{spec.secondaryLink}</a>
				</div>
			</div>
		{:else}
			{@const spec = copy.product.specimen.vault}
			<div class="specimen__plate">
				<div class="specimen__plate-head">
					<span class="specimen__plate-route">{spec.route}</span>
					<span class="specimen__plate-stamp">{spec.stamp}</span>
				</div>

				<div class="specimen__gauges">
					{#each spec.gauges as gauge (gauge.label)}
						<div class="specimen__gauge">
							<div class="specimen__gauge-meta">
								<span>{gauge.label}</span>
								<em>{gauge.value}</em>
							</div>
							<div class="specimen__gauge-bar"><span style="width: {gauge.pct}%"></span></div>
						</div>
					{/each}
				</div>

				<ul class="specimen__ledger" style="margin-top: 2.2rem;">
					{#each spec.rows as row (row.name)}
						<li class="specimen__ledger-row">
							<span class="specimen__ledger-date">{row.date}</span>
							<span class="specimen__ledger-desc">
								{row.name} <em>{row.meta}</em>
							</span>
							<span class="specimen__ledger-wallet">{row.tag}</span>
							<span class="specimen__ledger-amt" class:is-green={row.positive}>{row.amount}</span>
						</li>
					{/each}
				</ul>
			</div>

			<div class="specimen__aside">
				<span class="specimen__hand">{spec.hand}</span>
				<h3 class="specimen__title">{spec.title}</h3>
				<p class="specimen__copy">{spec.body}</p>
				<div class="specimen__actions">
					<a class="specimen__cta" href={SITE_CONFIG.signUpUrl} target="_blank" rel="noopener noreferrer">
						{copy.product.primaryCta}
					</a>
					<a class="specimen__link" href="/policy#encryption-security">{spec.secondaryLink}</a>
				</div>
			</div>
		{/if}
	</div>

	<div class="product__lower">
		<div class="product__access-col">
			<div class="product__pricing">
				<div class="product__pricing-head">
					<span>{copy.product.tableHeaders.left}</span>
					<span>{copy.product.tableHeaders.right}</span>
				</div>
				{#each copy.product.rows as row (row.label)}
					<div class="product__row">
						<span>{row.label}</span>
						<strong>{row.value}</strong>
					</div>
				{/each}
				<div class="product__pricing-actions">
					<a
						class="product__buy"
						href={SITE_CONFIG.signUpUrl}
						target="_blank"
						rel="noopener noreferrer"
					>
						{copy.product.primaryCta}
					</a>
					<button type="button" class="product__secondary" onclick={onOpenLightbox}>
						{copy.product.secondaryCta}
					</button>
				</div>
			</div>
			<p class="product__footnote">{copy.product.footnote}</p>
		</div>

		<div class="product__pillars-col">
			<h2 class="product__claim">
				{#each copy.product.claimLines as line, idx (idx)}
					{line}{#if idx < copy.product.claimLines.length - 1}<br />{/if}
				{/each}
			</h2>

			<div class="product__pillars">
				{#each copy.product.pillars as p (p.code)}
					<div class="product__pillar">
						<span class="product__pillar-code">{p.code}</span>
						<div>
							<h3 class="product__pillar-title">{p.title}</h3>
							<p class="product__pillar-body">{p.body}</p>
						</div>
					</div>
				{/each}
			</div>

			<a class="product__policy-link" href="/policy">{copy.product.policyLinkLabel}</a>
		</div>
	</div>
</section>
