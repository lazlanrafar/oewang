export type Locale = 'en' | 'id';

export interface ShowcaseChannel {
	id: string;
	tabLabel: string;
	badge: string;
	titleMain: string;
	titleSub: string;
	endpoint: string;
	specs: Array<{ label: string; value: string }>;
	synopsis: Array<{ text: string; em?: boolean; strong?: boolean }[]>;
	options: Array<{
		id: string;
		name: string;
		price: string;
		note?: string;
		bar?: string;
		href?: string;
		primary?: boolean;
	}>;
}

export interface ProductSpecimen {
	ledger: {
		route: string;
		stamp: string;
		stats: Array<{ label: string; value: string; positive?: boolean }>;
		rows: Array<{ date: string; name: string; meta: string; wallet: string; amount: string; positive?: boolean }>;
		hand: string;
		title: string;
		body: string;
	};
	ai: {
		route: string;
		stamp: string;
		draft: { label: string; name: string; meta: string; status: string; amount: string };
		gauges: Array<{ label: string; value: string; pct: number }>;
		hand: string;
		title: string;
		body: string;
		secondaryLink: string;
	};
	channels: {
		route: string;
		stamp: string;
		rows: Array<{ source: string; command: string; meta: string; tag: string; value: string; positive?: boolean }>;
		hand: string;
		title: string;
		body: string;
		secondaryLink: string;
	};
	vault: {
		route: string;
		stamp: string;
		gauges: Array<{ label: string; value: string; pct: number }>;
		rows: Array<{ date: string; name: string; meta: string; tag: string; amount: string; positive?: boolean }>;
		hand: string;
		title: string;
		body: string;
		secondaryLink: string;
	};
}

export interface LandingCopy {
	langCode: Locale;
	langLabel: string;
	metaTitle: string;
	metaDescription: string;
	header: {
		brand: string;
		edition: string;
		navIntro: string;
		navProduct: string;
		navCraft: string;
		navPolicy: string;
		langAria: string;
		cta: string;
		ctaPrice: string;
	};
	hero: {
		kicker: string;
		titleLine1: string;
		titleLine2: string;
		bylineLead: string;
		bylineName: string;
		emblemAlt: string;
		primaryCta: string;
		secondaryCta: string;
	};
	intro: {
		brand: string;
		theme: string;
		place: string;
		p1: {
			s1: string;
			s2: string;
			s3: string;
			s4: string;
		};
		p2: {
			s1: string;
			s2: string;
			s3: string;
		};
	};
	product: {
		metaTitle: string;
		metaSubline: string;
		tabsAria: string;
		tabs: Array<{ id: 'ledger' | 'ai' | 'channels' | 'vault'; label: string; tag: string }>;
		specimen: ProductSpecimen;
		tableHeaders: {
			left: string;
			right: string;
		};
		rows: Array<{ label: string; value: string }>;
		primaryCta: string;
		secondaryCta: string;
		footnote: string;
		claimLines: string[];
		pillars: Array<{ code: string; title: string; body: string }>;
		policyLinkLabel: string;
	};
	craft: {
		heading: string;
		origin: string;
		bio: Array<{ text: string; em?: boolean; br?: boolean }>;
		name: string;
		role: string;
		polaroids: Array<{
			src: string;
			alt: string;
			caption: string;
			date: string;
		}>;
	};
	claim: {
		lineA: string;
		lineB: string;
		ctaPrimary: string;
	};
	footer: {
		brand: string;
		navLinks: Array<{ label: string; href: string }>;
		helloAria: string;
		copyright: string;
		creditPre: string;
		creditName: string;
		creditHref: string;
		followTitle: string;
		socialLinks: Array<{ label: string; href: string; external?: boolean }>;
	};
	lightbox: {
		eyebrow: string;
		closeAria: string;
		channels: ShowcaseChannel[];
		distribLead: string;
		distribCta: string;
	};
	languageOverlay: {
		kicker: string;
		creditPre: string;
		creditName: string;
	};
}

export const LANDING_COPY: Record<Locale, LandingCopy> = {
	en: {
		langCode: 'en',
		langLabel: 'En',
		metaTitle: 'Oewang | Personal and Household Finance App',
		metaDescription:
			'Track daily spending, multi-currency wallets, shared household budgets, debts, and receipts in one finance app across web, mobile, Telegram, and MCP.',
		header: {
			brand: 'Oewang',
			edition: 'Finance App',
			navIntro: 'Overview',
			navProduct: 'Features',
			navCraft: 'How It Works',
			navPolicy: 'Privacy',
			langAria: 'Switch language',
			cta: 'Open App',
			ctaPrice: 'Free'
		},
		hero: {
			kicker: 'Personal & Household Finance App · Web · Mobile · Telegram',
			titleLine1: 'OEWANG',
			titleLine2: 'IN ORDER',
			bylineLead: 'Daily money, multi-currency wallets, and shared budgets, ',
			bylineName: 'kept exact',
			emblemAlt: '1921 Nederlandsch-Indie silver 1 Gulden coin',
			primaryCta: 'Start Free Account',
			secondaryCta: 'See All Apps'
		},
		intro: {
			brand: 'Oewang.',
			theme: 'A Clear Record of Daily Money.',
			place: 'Jakarta, ID',
			p1: {
				s1: 'Most people split',
				s2: 'their daily spending across bank apps, e-wallets, cash, and messy spreadsheets. By the end of the month, it is hard to see',
				s3: 'what actually left each wallet, how much went to shared bills, or where things stand across currencies until you sit down and add it all up',
				s4: 'by hand.'
			},
			p2: {
				s1: 'Oewang puts every wallet, receipt,',
				s2: 'monthly budget, and shared debt in one finance app for yourself or your household. Log expenses on the web, offline on your phone, or by forwarding a receipt on Telegram so',
				s3: 'your balances stay accurate without manual spreadsheets or bank logins.'
			}
		},
		product: {
			metaTitle: 'Features',
			metaSubline: 'Web · iOS & Android · Private Telegram Bot · Optional MCP',
			tabsAria: 'Oewang finance app features',
			tabs: [
				{ id: 'ledger', label: 'Wallets & Spending', tag: 'CORE' },
				{ id: 'ai', label: 'Receipts & Assistant', tag: 'OCR' },
				{ id: 'channels', label: 'Telegram & MCP', tag: 'SYNC' },
				{ id: 'vault', label: 'Budgets, Debts & Files', tag: 'OPS' }
			],
			specimen: {
				ledger: {
					route: 'app.oewang.com / transactions',
					stamp: 'Multi-Currency · Exact Decimal',
					stats: [
						{ label: 'Income · Dec', value: '+Rp 42.500.000', positive: true },
						{ label: 'Expenses · Dec', value: '-Rp 14.820.500' },
						{ label: 'Total Balance', value: 'Rp 184.210.000' }
					],
					rows: [
						{
							date: '15 Dec',
							name: 'GrandLucky SCBD',
							meta: '· Groceries +2 · 6 items',
							wallet: 'BCA · IDR',
							amount: '-Rp 642.500'
						},
						{
							date: '14 Dec',
							name: 'Anthropic API',
							meta: '· $18.40 @ 16.000',
							wallet: 'Wise · USD',
							amount: '-Rp 294.400'
						},
						{
							date: '13 Dec',
							name: 'Monthly Retainer, Nusantara Studio',
							meta: '· Income',
							wallet: 'OCBC · SGD',
							amount: '+Rp 24.800.000',
							positive: true
						},
						{
							date: '12 Dec',
							name: 'Kopi Tuku Kemang',
							meta: '· Saved from Telegram',
							wallet: 'BCA · IDR',
							amount: '-Rp 84.000'
						}
					],
					hand: 'Saldo · IDR · USD · SGD',
					title: 'All your wallets and currencies in one place, down to the last cent.',
					body: 'Track bank accounts, cash, e-wallets, and foreign currency accounts side by side. Split one receipt across multiple categories, move money between currencies with daily exchange rates, and share a workspace with your partner when you split household costs.'
				},
				ai: {
					route: 'app.oewang.com / chat',
					stamp: 'Review First · Server Math',
					draft: {
						label: 'Draft',
						name: 'Kopi Tuku Kemang',
						meta: '· 2x Es Kopi Susu, 1x Donat, 1x Earl Grey',
						status: 'Ready to save',
						amount: 'Rp 84.000'
					},
					gauges: [
						{ label: 'Groceries & Dining', value: 'Rp 5.120.000 · 34%', pct: 72 },
						{ label: 'Housing & Utilities', value: 'Rp 4.200.000 · 28%', pct: 58 },
						{ label: 'Transport & Travel', value: 'Rp 2.080.000 · 14%', pct: 34 }
					],
					hand: 'Struk · Scan & Review',
					title: 'Scan paper receipts and ask plain questions about your spending.',
					body: 'Upload a receipt photo or bank statement to get an itemized draft you can edit before saving. When you ask the assistant where your money went this month, every total and percentage is calculated by our API server using exact decimals instead of letting an AI guess the math.',
					secondaryLink: 'How AI and OCR handle data'
				},
				channels: {
					route: 'app.oewang.com / apps',
					stamp: 'Private Chat · Optional MCP',
					rows: [
						{
							source: 'Telegram',
							command: 'struk-lunch.jpg',
							meta: 'Saved Warung Bu Kris · [Recategorise] [Undo]',
							tag: '1-on-1',
							value: '-Rp 118.000'
						},
						{
							source: 'MCP',
							command: 'get_spending_analysis',
							meta: 'Claude / ChatGPT · Your workspace role',
							tag: 'Read',
							value: '200 OK',
							positive: true
						},
						{
							source: 'MCP',
							command: 'split_bill',
							meta: 'Requires a separate confirmation reply',
							tag: 'Guarded',
							value: 'Confirmed',
							positive: true
						}
					],
					hand: 'Telegram · MCP',
					title: 'Send a receipt on Telegram right after paying, or connect Claude and ChatGPT.',
					body: 'Link a private 1-on-1 Telegram chat so you can forward receipt photos on the go and undo or change categories with one tap. Group chats are ignored, and messages are not written to server logs. Power users can also connect an external AI app through MCP under their workspace role.',
					secondaryLink: 'Telegram and MCP privacy details'
				},
				vault: {
					route: 'app.oewang.com / vault · /budgets · /debts',
					stamp: 'Offline Mobile · 10 MB Receipts',
					gauges: [
						{ label: 'Budget · Dining', value: '82% · Alert sent', pct: 82 },
						{ label: 'Budget · Groceries', value: '54% · On track', pct: 54 }
					],
					rows: [
						{
							date: 'Vault',
							name: '148 saved receipts',
							meta: '· Tagged & linked to transactions',
							tag: 'R2',
							amount: '42.6 MB'
						},
						{
							date: 'Debts',
							name: 'Shared bills & IOUs',
							meta: '· Partial payments tracked',
							tag: 'Net',
							amount: '+Rp 1.130.000',
							positive: true
						}
					],
					hand: 'Kluis · Batas · Lunas',
					title: 'Monthly budgets, shared debts, saved receipts, and offline mobile logging.',
					body: 'Set monthly category budgets and get mobile alerts at 80% and 100%. Keep track of who owes what on split bills and shared expenses, attach receipt photos up to 10 MB, and log transactions offline on iOS or Android until you are back online.',
					secondaryLink: 'Security and encryption details'
				}
			},
			tableHeaders: {
				left: 'What You Get Free',
				right: 'Access'
			},
			rows: [
				{ label: 'Web App (app.oewang.com)', value: 'Free' },
				{ label: 'iOS & Android Offline App', value: 'Included' },
				{ label: 'Private Telegram Bot & Receipt Scan', value: 'Included' },
				{ label: 'Shared Household Workspaces & MCP', value: 'Included' }
			],
			primaryCta: 'Create Free Account',
			secondaryCta: 'See All Apps',
			footnote:
				'(*) No credit card, no bank password sharing, and no hidden billing. Your storage and AI usage limits are always visible in Settings → Usage.',
			claimLines: ['One finance app.', 'Personal or shared.', 'Every number accounted for.'],
			pillars: [
				{
					code: '01',
					title: 'Exact Decimal Balances',
					body: 'Balances are calculated with exact decimal types on the server and locked per wallet row during updates, so totals never drift from rounding errors.'
				},
				{
					code: '02',
					title: 'Shared Household Roles',
					body: 'Keep separate workspaces for personal spending and household bills, with owner, admin, and member permissions plus an activity log of changes.'
				},
				{
					code: '03',
					title: 'Safe Receipt Scanning',
					body: 'Receipt and statement extraction runs without any write tools, so text inside an uploaded file cannot alter your ledger. Deletes in chat ask for a second confirmation.'
				},
				{
					code: '04',
					title: 'Offline Mobile Sync',
					body: 'Record expenses on your phone without signal. When you reconnect, changes sync in order and flag conflicts instead of overwriting edits.'
				}
			],
			policyLinkLabel: 'Read our Privacy Policy →'
		},
		craft: {
			heading: 'How It Works',
			origin: 'INDONESIA · 2026',
			bio: [
				{ text: 'Oewang', em: true },
				{
					text: ' comes from the older Indonesian spelling of money. The app is built for people who want a reliable daily ledger without handing over bank logins or maintaining fragile spreadsheets. '
				},
				{
					text: 'Under the hood, one Rust API owns all balance rules and database writes, paired with a SvelteKit web app, an offline-capable Flutter mobile app, and a separate Python service for AI and receipt extraction',
					em: true
				},
				{ text: ' that has no direct database access.' },
				{ text: '', br: true },
				{ text: '', br: true },
				{
					text: 'Traffic between internal services and between the mobile app and API uses OWE1 payload encryption on top of TLS. '
				},
				{
					text: 'Accounts support Argon2id passwords and passkeys, our internal operator console only shows account counts and usage totals (never your balances, notes, or receipts), and you can delete your account yourself at any time.',
					em: true
				}
			],
			name: 'OEWANG FINANCE APP',
			role: 'Web · iOS & Android · Telegram · Rust API',
			polaroids: [
				{
					src: '/img/vignette-1.webp',
					alt: 'Antique brass balance scale and bound ledger',
					caption: 'Exact Decimal(19,4) Ledger',
					date: 'NO ROUNDING DRIFT'
				},
				{
					src: '/img/vignette-2.webp',
					alt: 'Green wax-sealed paper envelope and brass key',
					caption: 'TLS + OWE1 Service Encryption',
					date: 'INTERNAL & MOBILE HOPS'
				},
				{
					src: '/img/vignette-3.webp',
					alt: 'Printed receipt with magnifying glass and fountain pen',
					caption: 'Tool-less Receipt OCR & File Vault',
					date: 'UP TO 10 MB'
				},
				{
					src: '/img/vignette-4.webp',
					alt: 'Antique brass telegraph key and green dispatch cards',
					caption: 'Private Telegram Bot & MCP',
					date: '1-ON-1 CHAT ONLY'
				},
				{
					src: '/img/vignette-5.webp',
					alt: 'Smartphone running Oewang resting on vintage banknotes',
					caption: 'Offline-Ready Mobile App',
					date: 'IOS & ANDROID'
				},
				{
					src: '/img/vignette-6.webp',
					alt: 'Historic neoclassical bank facade at golden hour',
					caption: 'Zero-Money Operator Console',
					date: 'COUNTS ONLY'
				}
			]
		},
		claim: {
			lineA: 'Know what came in, what went out, and what is left.',
			lineB: 'Open Oewang and record your first wallet in a minute.',
			ctaPrimary: 'Open Oewang'
		},
		footer: {
			brand: 'Oewang.',
			navLinks: [
				{ label: 'Features', href: '#product' },
				{ label: 'How It Works', href: '#author' },
				{ label: 'Privacy Policy', href: '/policy' },
				{ label: 'Terms', href: '/terms' },
				{ label: 'Delete Account', href: '/delete-account' }
			],
			helloAria: 'Email Oewang support',
			copyright: '© 2026 Oewang. All rights reserved.',
			creditPre: 'Built in ',
			creditName: 'Indonesia',
			creditHref: '/policy',
			followTitle: 'App & Legal',
			socialLinks: [
				{ label: 'Open App', href: 'https://app.oewang.com', external: true },
				{ label: 'Privacy Policy', href: '/policy' },
				{ label: 'Terms & Conditions', href: '/terms' },
				{ label: 'Delete Account', href: '/delete-account' }
			]
		},
		lightbox: {
			eyebrow: 'USE OEWANG WHERE YOU ARE',
			closeAria: 'Close modal',
			distribLead: 'Questions about privacy, shared workspaces, or access?',
			distribCta: 'Email support@oewang.com.',
			channels: [
				{
					id: 'web',
					tabLabel: 'Web App',
					badge: 'WEB',
					titleMain: 'Oewang Web App',
					titleSub: 'Desktop & Mobile Browser · Passkeys · Reports',
					endpoint: 'https://app.oewang.com',
					specs: [
						{ label: 'Security', value: 'TLS + OWE1 Internal Hop' },
						{ label: 'Sign In', value: 'Email/Password or Passkey' },
						{ label: 'Sharing', value: 'Owner · Admin · Member' },
						{ label: 'Export', value: 'Built-In CSV Export' }
					],
					synopsis: [
						[
							{ text: 'app.oewang.com', strong: true },
							{
								text: ' is the full web finance app for managing wallets, categories, recurring monthly budgets, debts, and shared household workspaces.'
							}
						],
						[
							{ text: 'Upload receipts, review spending breakdowns, and ' },
							{ text: 'export your transactions to CSV whenever you need.', em: true }
						]
					],
					options: [
						{
							id: 'web-register',
							name: 'Create Free Account',
							price: 'Free Plan',
							note: 'Multi-currency wallets, budgets, debts, receipt vault, and shared workspaces.',
							href: 'https://app.oewang.com/register',
							primary: true
						},
						{
							id: 'web-login',
							name: 'Sign In',
							price: 'Passkey / Email',
							bar: 'OPEN APP.OEWANG.COM',
							href: 'https://app.oewang.com/login'
						},
						{
							id: 'web-policy',
							name: 'Privacy Policy',
							price: 'Plain & Factual',
							bar: 'READ PRIVACY POLICY',
							href: '/policy'
						}
					]
				},
				{
					id: 'mobile',
					tabLabel: 'Mobile App',
					badge: 'APP',
					titleMain: 'Oewang Mobile',
					titleSub: 'iOS & Android · Offline Queue · Camera Scan',
					endpoint: 'com.oewang.app',
					specs: [
						{ label: 'Platforms', value: 'iOS & Android (Flutter)' },
						{ label: 'Offline', value: 'Local Queue + Conflict Check' },
						{ label: 'Transport', value: 'TLS + OWE1 to API' },
						{ label: 'Alerts', value: '4 Optional Push Alerts' }
					],
					synopsis: [
						[
							{ text: 'Oewang Mobile (com.oewang.app)', strong: true },
							{
								text: ' lets you log expenses, scan receipts with your camera, and update debts even when you have no internet connection.'
							}
						],
						[
							{ text: 'Saved offline edits sync in order once you reconnect, with ' },
							{ text: 'clear conflict prompts if another household member edited the same item.', em: true }
						]
					],
					options: [
						{
							id: 'mobile-ios',
							name: 'iOS App',
							price: 'iPhone & iPad',
							note: 'Passkey sign-in, camera receipt scan, and offline sync.',
							href: 'https://app.oewang.com',
							primary: true
						},
						{
							id: 'mobile-android',
							name: 'Android App',
							price: 'Google Play',
							bar: 'COM.OEWANG.APP',
							href: 'https://app.oewang.com'
						},
						{
							id: 'mobile-delete',
							name: 'Delete Account',
							price: 'Self-Serve',
							bar: 'ACCOUNT DELETION GUIDE',
							href: '/delete-account'
						}
					]
				},
				{
					id: 'channels',
					tabLabel: 'Telegram & MCP',
					badge: 'BOT',
					titleMain: 'Telegram & MCP',
					titleSub: 'Private Telegram Bot · Optional MCP Server',
					endpoint: 'https://app.oewang.com/mcp',
					specs: [
						{ label: 'Telegram', value: 'Private 1-on-1 Chat Only' },
						{ label: 'Logs', value: 'No Message or Photo Logs' },
						{ label: 'MCP Auth', value: 'OAuth 2.1 or Personal Token' },
						{ label: 'Deletes', value: 'Two-Step Confirmation' }
					],
					synopsis: [
						[
							{ text: 'Private Telegram Bot', strong: true },
							{
								text: ' turns forwarded receipt photos into transactions with quick buttons to recategorise or undo. Group chats are ignored.'
							}
						],
						[
							{ text: 'Optional MCP endpoint (/mcp)', em: true },
							{
								text: ' lets you connect Claude or ChatGPT to your chosen workspace with your existing role and rate limits.'
							}
						]
					],
					options: [
						{
							id: 'ch-telegram',
							name: 'Connect Telegram',
							price: 'Private Chat Only',
							note: 'Link your chat from Settings → Apps inside Oewang.',
							href: 'https://app.oewang.com',
							primary: true
						},
						{
							id: 'ch-mcp',
							name: 'MCP Endpoint',
							price: 'OAuth 2.1 / Token',
							bar: 'APP.OEWANG.COM/MCP',
							href: 'https://app.oewang.com'
						},
						{
							id: 'ch-safety',
							name: 'AI & Channel Privacy',
							price: 'How Data Moves',
							bar: 'READ PRIVACY DETAILS',
							href: '/policy#ai-processing'
						}
					]
				}
			]
		},
		languageOverlay: {
			kicker: 'Select your language',
			creditPre: 'Built in ',
			creditName: 'Indonesia'
		}
	},
	id: {
		langCode: 'id',
		langLabel: 'Id',
		metaTitle: 'Oewang | Aplikasi Keuangan Pribadi & Rumah Tangga',
		metaDescription:
			'Catat pengeluaran harian, dompet multi-mata uang, anggaran rumah tangga, utang, dan struk di satu aplikasi keuangan untuk web, mobile, Telegram, dan MCP.',
		header: {
			brand: 'Oewang',
			edition: 'Aplikasi Keuangan',
			navIntro: 'Ringkasan',
			navProduct: 'Fitur',
			navCraft: 'Cara Kerja',
			navPolicy: 'Privasi',
			langAria: 'Ganti bahasa',
			cta: 'Buka App',
			ctaPrice: 'Gratis'
		},
		hero: {
			kicker: 'Aplikasi Keuangan Pribadi & Rumah Tangga · Web · Mobile · Telegram',
			titleLine1: 'OEWANG',
			titleLine2: 'IN ORDER',
			bylineLead: 'Catatan uang harian, dompet multi-mata uang, dan anggaran bersama, ',
			bylineName: 'selalu rapi dan tepat',
			emblemAlt: 'Koin perak 1 Gulden Nederlandsch-Indie tahun 1921',
			primaryCta: 'Buat Akun Gratis',
			secondaryCta: 'Lihat Semua Kanal'
		},
		intro: {
			brand: 'Oewang.',
			theme: 'Catatan Jelas untuk Uang Harian.',
			place: 'Jakarta, ID',
			p1: {
				s1: 'Pengeluaran harian sering tersebar',
				s2: 'di banyak aplikasi bank, e-wallet, uang tunai, dan spreadsheet yang jarang diperbarui. Di akhir bulan, kita sering bingung melihat',
				s3: 'berapa uang yang sebenarnya keluar dari tiap dompet, mana biaya bersama pasangan, dan berapa sisa saldo lintas mata uang sampai harus menghitung ulang',
				s4: 'satu per satu.'
			},
			p2: {
				s1: 'Oewang menyatukan dompet, struk belanja,',
				s2: 'anggaran bulanan, dan catatan utang di satu aplikasi keuangan untuk pribadi maupun rumah tangga. Catat dari web, saat offline di ponsel, atau kirim foto struk lewat Telegram agar',
				s3: 'saldo selalu akurat tanpa spreadsheet manual dan tanpa perlu menghubungkan password bank.'
			}
		},
		product: {
			metaTitle: 'Fitur',
			metaSubline: 'Web · iOS & Android · Bot Telegram Privat · MCP Opsional',
			tabsAria: 'Fitur aplikasi keuangan Oewang',
			tabs: [
				{ id: 'ledger', label: 'Dompet & Catatan', tag: 'CORE' },
				{ id: 'ai', label: 'Struk & Asisten', tag: 'OCR' },
				{ id: 'channels', label: 'Telegram & MCP', tag: 'SYNC' },
				{ id: 'vault', label: 'Budget, Utang & Struk', tag: 'OPS' }
			],
			specimen: {
				ledger: {
					route: 'app.oewang.com / transactions',
					stamp: 'Multi-Mata Uang · Desimal Tepat',
					stats: [
						{ label: 'Pemasukan · Des', value: '+Rp 42.500.000', positive: true },
						{ label: 'Pengeluaran · Des', value: '-Rp 14.820.500' },
						{ label: 'Total Saldo', value: 'Rp 184.210.000' }
					],
					rows: [
						{
							date: '15 Des',
							name: 'GrandLucky SCBD',
							meta: '· Belanja +2 · 6 item',
							wallet: 'BCA · IDR',
							amount: '-Rp 642.500'
						},
						{
							date: '14 Des',
							name: 'Anthropic API',
							meta: '· $18.40 @ 16.000',
							wallet: 'Wise · USD',
							amount: '-Rp 294.400'
						},
						{
							date: '13 Des',
							name: 'Retainer Bulanan, Nusantara Studio',
							meta: '· Pemasukan',
							wallet: 'OCBC · SGD',
							amount: '+Rp 24.800.000',
							positive: true
						},
						{
							date: '12 Des',
							name: 'Kopi Tuku Kemang',
							meta: '· Disimpan dari Telegram',
							wallet: 'BCA · IDR',
							amount: '-Rp 84.000'
						}
					],
					hand: 'Saldo · IDR · USD · SGD',
					title: 'Semua dompet dan mata uang di satu tempat, akurat sampai rupiah terakhir.',
					body: 'Catat rekening bank, uang tunai, e-wallet, dan dompet valuta asing berdampingan. Pecah satu struk ke beberapa kategori, transfer antar mata uang dengan kurs harian, dan buat workspace bersama pasangan untuk memantau pengeluaran rumah tangga.'
				},
				ai: {
					route: 'app.oewang.com / chat',
					stamp: 'Cek Dulu · Hitungan Server',
					draft: {
						label: 'Draf',
						name: 'Kopi Tuku Kemang',
						meta: '· 2x Es Kopi Susu, 1x Donat, 1x Earl Grey',
						status: 'Siap disimpan',
						amount: 'Rp 84.000'
					},
					gauges: [
						{ label: 'Belanja & Makan', value: 'Rp 5.120.000 · 34%', pct: 72 },
						{ label: 'Rumah & Tagihan', value: 'Rp 4.200.000 · 28%', pct: 58 },
						{ label: 'Transportasi', value: 'Rp 2.080.000 · 14%', pct: 34 }
					],
					hand: 'Struk · Pindai & Cek',
					title: 'Pindai struk kertas dan tanyakan ringkasan pengeluaran dengan bahasa biasa.',
					body: 'Unggah foto struk atau mutasi rekening untuk menghasilkan draf per item yang bisa kamu periksa dulu sebelum disimpan. Saat bertanya soal pengeluaran bulan ini, semua total dan persentase dihitung oleh server API dengan angka desimal tepat, sehingga tidak mengandalkan hitungan AI.',
					secondaryLink: 'Cara AI dan OCR memproses data'
				},
				channels: {
					route: 'app.oewang.com / apps',
					stamp: 'Chat Privat · MCP Opsional',
					rows: [
						{
							source: 'Telegram',
							command: 'struk-siang.jpg',
							meta: 'Tersimpan Warung Bu Kris · [Ganti Kategori] [Batal]',
							tag: '1-on-1',
							value: '-Rp 118.000'
						},
						{
							source: 'MCP',
							command: 'get_spending_analysis',
							meta: 'Claude / ChatGPT · Sesuai peran workspace',
							tag: 'Baca',
							value: '200 OK',
							positive: true
						},
						{
							source: 'MCP',
							command: 'split_bill',
							meta: 'Wajib balasan konfirmasi terpisah',
							tag: 'Terjaga',
							value: 'Dikonfirmasi',
							positive: true
						}
					],
					hand: 'Telegram · MCP',
					title: 'Kirim foto struk di Telegram seusai bayar, atau hubungkan ke Claude dan ChatGPT.',
					body: 'Hubungkan chat Telegram 1-on-1 untuk meneruskan foto struk kapan saja, lengkap dengan tombol ganti kategori atau batal. Bot menolak grup chat dan tidak mencatat isi pesan ke log server. Jika perlu, kamu juga bisa menghubungkan aplikasi AI luar lewat MCP sesuai peran akunmu.',
					secondaryLink: 'Detail privasi Telegram dan MCP'
				},
				vault: {
					route: 'app.oewang.com / vault · /budgets · /debts',
					stamp: 'Mobile Offline · Struk 10 MB',
					gauges: [
						{ label: 'Budget · Makan di Luar', value: '82% · Pengingat terkirim', pct: 82 },
						{ label: 'Budget · Belanja Bulanan', value: '54% · Aman', pct: 54 }
					],
					rows: [
						{
							date: 'Brankas',
							name: '148 struk tersimpan',
							meta: '· Bertag & tertaut ke transaksi',
							tag: 'R2',
							amount: '42.6 MB'
						},
						{
							date: 'Utang',
							name: 'Patungan & piutang',
							meta: '· Cicilan tercatat rapi',
							tag: 'Bersih',
							amount: '+Rp 1.130.000',
							positive: true
						}
					],
					hand: 'Kluis · Batas · Lunas',
					title: 'Anggaran bulanan, catatan utang, simpan struk, dan catat offline di ponsel.',
					body: 'Atur batas pengeluaran per kategori dan terima notifikasi mobile saat mencapai 80% dan 100%. Catat patungan atau utang beserta cicilannya, lampirkan foto struk hingga 10 MB, dan tetap catat transaksi saat offline di iOS atau Android.',
					secondaryLink: 'Detail keamanan dan enkripsi'
				}
			},
			tableHeaders: {
				left: 'Tersedia Gratis',
				right: 'Akses'
			},
			rows: [
				{ label: 'Aplikasi Web (app.oewang.com)', value: 'Gratis' },
				{ label: 'Aplikasi Mobile Offline (iOS & Android)', value: 'Termasuk' },
				{ label: 'Bot Telegram Privat & Pindai Struk', value: 'Termasuk' },
				{ label: 'Workspace Rumah Tangga & MCP', value: 'Termasuk' }
			],
			primaryCta: 'Buat Akun Gratis',
			secondaryCta: 'Lihat Semua Kanal',
			footnote:
				'(*) Tanpa kartu kredit, tanpa berbagi password bank, dan tanpa tagihan tersembunyi. Batas penyimpanan dan kuota AI terlihat jelas di Settings → Usage.',
			claimLines: ['Satu aplikasi keuangan.', 'Untuk pribadi atau berdua.', 'Setiap angka tetap tepat.'],
			pillars: [
				{
					code: '01',
					title: 'Saldo Desimal Tanpa Pembulatan Aneh',
					body: 'Semua saldo dihitung dengan tipe angka desimal di server dan mengunci baris dompet saat pembaruan, sehingga saldo tidak meleset.'
				},
				{
					code: '02',
					title: 'Workspace Pribadi & Rumah Tangga',
					body: 'Pisahkan dompet pribadi dan keuangan rumah tangga dengan peran owner, admin, dan member lengkap dengan riwayat perubahan.'
				},
				{
					code: '03',
					title: 'Pindai Struk yang Aman',
					body: 'Proses pembacaan struk dan mutasi berjalan tanpa akses tulis ke database, sehingga teks di dalam struk tidak bisa mengubah catatanmu. Penghapusan lewat chat wajib konfirmasi ulang.'
				},
				{
					code: '04',
					title: 'Tetap Jalan Saat Offline',
					body: 'Catat pengeluaran di ponsel tanpa sinyal. Begitu online lagi, antrean tersinkron berurutan dan menampilkan peringatan jika ada bentrok edit.'
				}
			],
			policyLinkLabel: 'Baca Kebijakan Privasi kami →'
		},
		craft: {
			heading: 'Cara Kerja',
			origin: 'INDONESIA · 2026',
			bio: [
				{ text: 'Oewang', em: true },
				{
					text: ' memakai ejaan lama bahasa Indonesia untuk uang. Aplikasi ini dibuat bagi siapa saja yang ingin catatan uang harian yang rapi tanpa menyerahkan login bank atau mengurus spreadsheet yang rawan rusak. '
				},
				{
					text: 'Di balik layar, satu Rust API memegang seluruh aturan saldo dan akses database, didampingi aplikasi web SvelteKit, aplikasi mobile Flutter siap offline, serta layanan AI Python terpisah',
					em: true
				},
				{ text: ' yang tidak punya akses langsung ke database.' },
				{ text: '', br: true },
				{ text: '', br: true },
				{
					text: 'Komunikasi antar layanan internal dan antara aplikasi mobile ke API memakai lapisan enkripsi payload OWE1 di atas TLS. '
				},
				{
					text: 'Akun mendukung password Argon2id dan passkey, konsol operator internal hanya melihat jumlah akun dan kuota (tidak pernah saldo, catatan, atau struk), dan kamu bisa menghapus akunmu sendiri kapan saja.',
					em: true
				}
			],
			name: 'APLIKASI KEUANGAN OEWANG',
			role: 'Web · iOS & Android · Telegram · Rust API',
			polaroids: [
				{
					src: '/img/vignette-1.webp',
					alt: 'Timbangan kuningan antik dan buku kas kulit',
					caption: 'Buku Kas Decimal(19,4)',
					date: 'TANPA FLOAT'
				},
				{
					src: '/img/vignette-2.webp',
					alt: 'Amplop kertas bersegel lilin hijau dan kunci kuningan',
					caption: 'Enkripsi TLS + OWE1',
					date: 'JALUR INTERNAL & MOBILE'
				},
				{
					src: '/img/vignette-3.webp',
					alt: 'Struk belanja dengan kaca pembesar dan pena tinta',
					caption: 'Pindai Struk Tanpa Tool & Brankas',
					date: 'HINGGA 10 MB'
				},
				{
					src: '/img/vignette-4.webp',
					alt: 'Kunci telegraf kuningan antik dan kartu hijau',
					caption: 'Bot Telegram Privat & MCP',
					date: 'KHUSUS CHAT 1-ON-1'
				},
				{
					src: '/img/vignette-5.webp',
					alt: 'Ponsel dengan aplikasi Oewang di atas uang kertas lama',
					caption: 'Aplikasi Mobile Siap Offline',
					date: 'IOS & ANDROID'
				},
				{
					src: '/img/vignette-6.webp',
					alt: 'Fasad klasik gedung bank saat sore hari',
					caption: 'Konsol Operator Tanpa Data Uang',
					date: 'HANYA HITUNGAN'
				}
			]
		},
		claim: {
			lineA: 'Tahu uang yang masuk, yang keluar, dan berapa sisanya.',
			lineB: 'Buka Oewang dan catat dompet pertamamu dalam semenit.',
			ctaPrimary: 'Buka Oewang'
		},
		footer: {
			brand: 'Oewang.',
			navLinks: [
				{ label: 'Fitur', href: '#product' },
				{ label: 'Cara Kerja', href: '#author' },
				{ label: 'Kebijakan Privasi', href: '/policy' },
				{ label: 'Syarat & Ketentuan', href: '/terms' },
				{ label: 'Hapus Akun', href: '/delete-account' }
			],
			helloAria: 'Kirim email ke dukungan Oewang',
			copyright: '© 2026 Oewang. Seluruh hak cipta dilindungi.',
			creditPre: 'Dibangun di ',
			creditName: 'Indonesia',
			creditHref: '/policy',
			followTitle: 'Aplikasi & Legal',
			socialLinks: [
				{ label: 'Buka Aplikasi', href: 'https://app.oewang.com', external: true },
				{ label: 'Kebijakan Privasi', href: '/policy' },
				{ label: 'Syarat & Ketentuan', href: '/terms' },
				{ label: 'Hapus Akun', href: '/delete-account' }
			]
		},
		lightbox: {
			eyebrow: 'PAKAI OEWANG DARI MANA SAJA',
			closeAria: 'Tutup dialog',
			distribLead: 'Ada pertanyaan soal privasi, workspace bersama, atau akses?',
			distribCta: 'Kirim email ke support@oewang.com.',
			channels: [
				{
					id: 'web',
					tabLabel: 'Aplikasi Web',
					badge: 'WEB',
					titleMain: 'Oewang Web',
					titleSub: 'Browser Desktop & HP · Passkey · Laporan',
					endpoint: 'https://app.oewang.com',
					specs: [
						{ label: 'Keamanan', value: 'TLS + OWE1 Jalur Internal' },
						{ label: 'Login', value: 'Email/Password atau Passkey' },
						{ label: 'Berbagi', value: 'Owner · Admin · Member' },
						{ label: 'Ekspor', value: 'Ekspor CSV Bawaan' }
					],
					synopsis: [
						[
							{ text: 'app.oewang.com', strong: true },
							{
								text: ' adalah aplikasi keuangan web lengkap untuk mengelola dompet, kategori, anggaran bulanan, utang, dan workspace rumah tangga.'
							}
						],
						[
							{ text: 'Unggah struk belanja, pantau ringkasan pengeluaran, dan ' },
							{ text: 'ekspor transaksi ke CSV kapan saja dibutuhkan.', em: true }
						]
					],
					options: [
						{
							id: 'web-register',
							name: 'Buat Akun Gratis',
							price: 'Paket Gratis',
							note: 'Dompet multi-mata uang, anggaran, utang, penyimpanan struk, dan workspace bersama.',
							href: 'https://app.oewang.com/register',
							primary: true
						},
						{
							id: 'web-login',
							name: 'Masuk',
							price: 'Passkey / Email',
							bar: 'BUKA APP.OEWANG.COM',
							href: 'https://app.oewang.com/login'
						},
						{
							id: 'web-policy',
							name: 'Kebijakan Privasi',
							price: 'Jujur & Jelas',
							bar: 'BACA KEBIJAKAN PRIVASI',
							href: '/policy'
						}
					]
				},
				{
					id: 'mobile',
					tabLabel: 'Aplikasi Mobile',
					badge: 'APP',
					titleMain: 'Oewang Mobile',
					titleSub: 'iOS & Android · Antrean Offline · Kamera Struk',
					endpoint: 'com.oewang.app',
					specs: [
						{ label: 'Platform', value: 'iOS & Android (Flutter)' },
						{ label: 'Offline', value: 'Antrean Lokal + Cek Konflik' },
						{ label: 'Transport', value: 'TLS + OWE1 ke API' },
						{ label: 'Notifikasi', value: '4 Pengingat Opsional' }
					],
					synopsis: [
						[
							{ text: 'Oewang Mobile (com.oewang.app)', strong: true },
							{
								text: ' memudahkan pencatatan pengeluaran harian, foto struk lewat kamera, dan pembaruan utang meski sedang tanpa sinyal.'
							}
						],
						[
							{ text: 'Perubahan offline disinkronkan berurutan saat online kembali, dengan ' },
							{ text: 'pemberitahuan jelas jika anggota lain mengubah catatan yang sama.', em: true }
						]
					],
					options: [
						{
							id: 'mobile-ios',
							name: 'Aplikasi iOS',
							price: 'iPhone & iPad',
							note: 'Login passkey, pindai struk kamera, dan sinkronisasi offline.',
							href: 'https://app.oewang.com',
							primary: true
						},
						{
							id: 'mobile-android',
							name: 'Aplikasi Android',
							price: 'Google Play',
							bar: 'COM.OEWANG.APP',
							href: 'https://app.oewang.com'
						},
						{
							id: 'mobile-delete',
							name: 'Hapus Akun',
							price: 'Mandiri',
							bar: 'PANDUAN HAPUS AKUN',
							href: '/delete-account'
						}
					]
				},
				{
					id: 'channels',
					tabLabel: 'Telegram & MCP',
					badge: 'BOT',
					titleMain: 'Telegram & MCP',
					titleSub: 'Bot Telegram Privat · Server MCP Opsional',
					endpoint: 'https://app.oewang.com/mcp',
					specs: [
						{ label: 'Telegram', value: 'Khusus Chat Privat 1-on-1' },
						{ label: 'Log', value: 'Tanpa Log Pesan & Foto' },
						{ label: 'Auth MCP', value: 'OAuth 2.1 atau Token Pribadi' },
						{ label: 'Hapus', value: 'Konfirmasi 2 Langkah' }
					],
					synopsis: [
						[
							{ text: 'Bot Telegram Privat', strong: true },
							{
								text: ' mengubah foto struk menjadi transaksi dengan tombol cepat untuk ganti kategori atau batalkan. Grup chat ditolak.'
							}
						],
						[
							{ text: 'Endpoint MCP opsional (/mcp)', em: true },
							{
								text: ' menghubungkan Claude atau ChatGPT ke workspace pilihanmu sesuai peran dan batas akses akunmu.'
							}
						]
					],
					options: [
						{
							id: 'ch-telegram',
							name: 'Hubungkan Telegram',
							price: 'Khusus Chat Privat',
							note: 'Tautkan dari Settings → Apps di dalam aplikasi Oewang.',
							href: 'https://app.oewang.com',
							primary: true
						},
						{
							id: 'ch-mcp',
							name: 'Endpoint MCP',
							price: 'OAuth 2.1 / Token',
							bar: 'APP.OEWANG.COM/MCP',
							href: 'https://app.oewang.com'
						},
						{
							id: 'ch-safety',
							name: 'Privasi AI & Kanal',
							price: 'Alur Data',
							bar: 'BACA DETAIL PRIVASI',
							href: '/policy#ai-processing'
						}
					]
				}
			]
		},
		languageOverlay: {
			kicker: 'Pilih bahasa',
			creditPre: 'Dibangun di ',
			creditName: 'Indonesia'
		}
	}
};
