export interface LedgerCoordinate {
	left: string;
	top: string;
	text: string;
	atf?: boolean;
}

/**
 * Exact coordinate layout from the editorial reference, re-authored as
 * archival Dutch East Indies (Nederlandsch-Indië / De Javasche Bank)
 * ledger annotations and historical denominations.
 */
export const LEDGER_COORDINATES: LedgerCoordinate[] = [
	{ left: '21rem', top: '15rem', text: 'ƒ 10.-', atf: true },
	{ left: '39.1rem', top: '22.8rem', text: '1926', atf: true },
	{ left: '64.8rem', top: '33.4rem', text: 'Debet', atf: true },
	{ left: '102.2rem', top: '28.9rem', text: 'ƒ 25.-', atf: true },
	{ left: '121.5rem', top: '48.1rem', text: 'Kredit', atf: true },
	{ left: '148.4rem', top: '44.1rem', text: 'DJB', atf: true },
	{ left: '49.5rem', top: '55.6rem', text: 'Kas', atf: true },
	{ left: '63.9rem', top: '71.5rem', text: 'Saldo', atf: true },
	{ left: '109.8rem', top: '72.7rem', text: 'ƒ 5.-', atf: true },
	{ left: '47.8rem', top: '89.1rem', text: 'Rp', atf: true },
	{ left: '125.4rem', top: '93.5rem', text: '0.00', atf: true },
	{ left: '23.5rem', top: '103rem', text: 'Batavia', atf: true },
	{ left: '66.7rem', top: '109.1rem', text: 'ƒ 100', atf: true },
	{ left: '162.8rem', top: '106.9rem', text: 'N.I.', atf: true },

	{ left: '98.9rem', top: '123.1rem', text: 'No. 14' },
	{ left: '60rem', top: '143.9rem', text: 'ƒ 50.-' },
	{ left: '100.1rem', top: '168.6rem', text: 'Sen' },
	{ left: '12.6rem', top: '168.6rem', text: 'Folio' },
	{ left: '28.3rem', top: '186.1rem', text: 'Boek' },
	{ left: '99.2rem', top: '195.7rem', text: 'ƒ 2½' },
	{ left: '73.2rem', top: '208rem', text: 'Soerabaja' },
	{ left: '160.7rem', top: '164.3rem', text: 'Kurs' },
	{ left: '150.5rem', top: '220.5rem', text: 'IDR' },
	{ left: '49.5rem', top: '215.1rem', text: 'ƒ 1.-' },
	{ left: '80rem', top: '234.9rem', text: 'Netto' },
	{ left: '109.4rem', top: '219.2rem', text: 'Semarang' },
	{ left: '28rem', top: '234.9rem', text: 'Nota' },
	{ left: '110.5rem', top: '259.9rem', text: 'ƒ 20.-' },
	{ left: '11.9rem', top: '263.3rem', text: 'Roepiah' },
	{ left: '80.2rem', top: '273.9rem', text: 'Bandoeng' },
	{ left: '162.8rem', top: '266.4rem', text: 'Kasboek' },
	{ left: '101.7rem', top: '286.5rem', text: '1938' },
	{ left: '161rem', top: '352.7rem', text: 'ƒ 10.-' },
	{ left: '23.7rem', top: '505.1rem', text: '1828' },
	{ left: '125.8rem', top: '517.4rem', text: 'Medan' },
	{ left: '67.2rem', top: '526.6rem', text: 'ƒ 1000' },
	{ left: '8.3rem', top: '538.4rem', text: 'Gulden' },
	{ left: '28.3rem', top: '549.4rem', text: 'Tepat' },
	{ left: '101.7rem', top: '547.6rem', text: 'Batas' },
	{ left: '67.3rem', top: '558.1rem', text: 'MCP' },
	{ left: '161.2rem', top: '558.9rem', text: '19,4' },
	{ left: '146.1rem', top: '597.1rem', text: 'Makassar' },
	{ left: '37.6rem', top: '685.2rem', text: 'Tercatat' },
	{ left: '139.3rem', top: '697.5rem', text: 'ƒ 25.-' },
	{ left: '80.6rem', top: '706.7rem', text: 'Cermat' },
	{ left: '22.2rem', top: '718.5rem', text: 'N.I.' },
	{ left: '121.5rem', top: '725rem', text: 'Hemat' },
	{ left: '145.2rem', top: '752.3rem', text: 'ƒ 5.-' },
	{ left: '6.4rem', top: '771.5rem', text: 'Lunas' },
	{ left: '146.8rem', top: '806.7rem', text: 'Jelas' },
	{ left: '13rem', top: '810.4rem', text: 'Kas' },
	{ left: '140.3rem', top: '856.6rem', text: 'ƒ 10.-' },
	{ left: '41rem', top: '861.1rem', text: 'Saldo' },
	{ left: '93.2rem', top: '883.2rem', text: 'Oewang' }
];

export const LOADER_ANNOTATIONS = [
	'ƒ 10.-',
	'Debet',
	'1926',
	'Kredit',
	'ƒ 25.-',
	'Batavia',
	'Saldo',
	'De Javasche',
	'Rp',
	'Kas',
	'ƒ 100.-',
	'Oewang'
];
