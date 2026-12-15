import { describe, expect, it } from 'vitest';

import { safeNext } from './workspaces';

describe('safeNext', () => {
	it('should follow a path on this site', () => {
		expect(safeNext('/transactions?month=2026-01')).toBe('/transactions?month=2026-01');
	});

	it('should fall back for anything a browser could read as another origin', () => {
		for (const value of [
			'',
			null,
			'https://evil.test',
			'//evil.test',
			'/\\evil.test',
			'/\t/evil.test',
			'/%09/evil.test',
			'/\n/evil.test',
			'/%5C/evil.test',
			'/%E0%A4%A'
		]) {
			expect(safeNext(value, '/fallback')).toBe('/fallback');
		}
	});
});
