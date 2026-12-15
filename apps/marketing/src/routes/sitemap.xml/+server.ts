import type { RequestHandler } from './$types';

const SITE_ORIGIN = 'https://oewang.com';
const LASTMOD = '2026-12-15';

const PAGES = [
	{ path: '/', changefreq: 'weekly', priority: '1.0' },
	{ path: '/policy', changefreq: 'monthly', priority: '0.7' },
	{ path: '/terms', changefreq: 'monthly', priority: '0.6' },
	{ path: '/delete-account', changefreq: 'monthly', priority: '0.5' }
];

export const GET: RequestHandler = () => {
	const urls = PAGES.map(
		(page) => `  <url>
    <loc>${SITE_ORIGIN}${page.path}</loc>
    <lastmod>${LASTMOD}</lastmod>
    <changefreq>${page.changefreq}</changefreq>
    <priority>${page.priority}</priority>
  </url>`
	).join('\n');

	const xml = `<?xml version="1.0" encoding="UTF-8"?>
<urlset xmlns="http://www.sitemaps.org/schemas/sitemap/0.9">
${urls}
</urlset>
`;

	return new Response(xml, {
		headers: {
			'content-type': 'application/xml; charset=utf-8',
			'cache-control': 'public, max-age=3600'
		}
	});
};
