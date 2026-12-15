import type { Handle } from '@sveltejs/kit/hooks';

export const handle: Handle = async ({ event, resolve }) => {
	const host = event.request.headers.get('host')?.toLowerCase();
	if (host === 'www.oewang.com') {
		const target = `https://oewang.com${event.url.pathname}${event.url.search}`;
		return new Response(null, {
			status: 301,
			headers: { location: target }
		});
	}

	const response = await resolve(event);
	response.headers.set('x-content-type-options', 'nosniff');
	response.headers.set('referrer-policy', 'strict-origin-when-cross-origin');
	response.headers.set('x-frame-options', 'SAMEORIGIN');
	response.headers.set('permissions-policy', 'camera=(), microphone=(), geolocation=()');
	return response;
};
