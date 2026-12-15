export interface PolicySection {
	id: string;
	number: string;
	title: string;
	paragraphs?: string[];
	bullets?: Array<{ lead?: string; text: string }>;
	callout?: string;
	/** A link the reader acts on, shown after the section's text. */
	action?: { label: string; href: string };
}

export interface LegalDocument {
	slug: string;
	kicker: string;
	title: string;
	subtitle: string;
	lastUpdated: string;
	metaDescription: string;
	sections: PolicySection[];
}

/**
 * Legal copy verified directly against Oewang's codebase and docs:
 * - apps/api/crates/clients/src/{mailer,rates,push,storage/s3}.rs
 * - apps/native/ios/Runner/Info.plist & android/app/src/main/AndroidManifest.xml
 * - docs/api/encryption.md (TLS on browser<->app; OWE1 on app<->api, api<->ai, mobile<->api)
 * - docs/security/auth.md, docs/security/ai-safety.md, docs/features/{console,telegram,mcp,mobile,plans}.md
 */
export const PRIVACY_POLICY_DOC: LegalDocument = {
	slug: 'policy',
	kicker: 'OEWANG · PRIVACY POLICY',
	title: 'Privacy Policy',
	subtitle:
		'A plain summary of what Oewang collects, how your data moves across our web app, mobile app, and connected channels, and how you can export or delete it.',
	lastUpdated: 'December 15, 2026',
	metaDescription:
		'Privacy Policy for the Oewang finance app across oewang.com, app.oewang.com, and com.oewang.app.',
	sections: [
		{
			id: 'overview',
			number: '01',
			title: 'Scope and How Oewang Is Structured',
			paragraphs: [
				'This Privacy Policy applies to the Oewang website (oewang.com), the web app (app.oewang.com), the iOS and Android mobile app (com.oewang.app), the optional private Telegram bot, and the optional Model Context Protocol (MCP) endpoint.',
				'Only Oewang’s Rust API connects directly to the PostgreSQL database and file storage. The web frontend talks to the API from its server side, and the separate Python AI service holds no database credentials, storage keys, or user session tokens.'
			],
			callout:
				'What operators can and cannot see: Oewang’s internal console (console.oewang.com) only displays account details, workspace counts, total file storage used, AI token counts, and any feedback or chat reports you choose to send. There is no console screen to read your transaction amounts, wallet balances, notes, or uploaded files, and no feature to sign in as another user.'
		},
		{
			id: 'data-we-collect',
			number: '02',
			title: 'What Data We Collect',
			paragraphs: [
				'We store the account details, workspace records, and optional integration data needed to run the finance app.'
			],
			bullets: [
				{
					text: 'Account and sign-in details: email address, display name, optional profile photo (resized to a 256px square JPEG), a salted Argon2id password hash, and WebAuthn passkey public keys. Your plaintext password is never stored.'
				},
				{
					text: 'Sessions and activity history: active session metadata (browser user agent and IP address, visible to you in Account → Sessions), SHA-256 hashes of refresh and password reset tokens, and a workspace audit log showing which member changed a record, when, and from which surface.'
				},
				{
					text: 'Finance and workspace records: workspace names, member roles (owner, admin, member), wallets and groups, categories, transactions and line items, exchange rate snapshots, monthly budgets, contacts you type in, debts and debt payments, and assistant preferences.'
				},
				{
					text: 'Uploaded receipts and statements: JPEG, PNG, WebP, or PDF files up to 10 MB that you upload, along with file names, tags, generated image thumbnails, and links to transactions.'
				},
				{
					text: 'Assistant chat and usage counts: chat threads, messages, analysis summaries, and token usage totals (input and output tokens by model and feature) used to show usage and enforce workspace limits.'
				},
				{
					text: 'Mobile app permissions and device data (com.oewang.app): camera access when you scan a receipt or take a profile photo, photo library access when you pick a profile photo, an offline queue stored locally on your device until synced, and a Firebase Cloud Messaging (FCM) or APNs device token if you enable push notifications. The mobile app does not request access to your phone contacts.'
				},
				{
					text: 'Optional connected channels: if you link Telegram, we store the Telegram user ID and private chat ID tied to your workspace membership. If you connect an MCP client, we store SHA-256 hashes of Personal Access Tokens or OAuth 2.1 grants. Oewang does not support social OAuth login, email inbox scanning, or bank password scraping.'
				},
				{
					text: 'Feedback and issue reports: messages you send via Settings → Feedback or when reporting an AI answer, together with your user ID, workspace ID, and (for reports) the referenced chat message.'
				}
			]
		},
		{
			id: 'how-we-use-data',
			number: '03',
			title: 'How We Use Your Data',
			paragraphs: [
				'We use your data to run the features you use in Oewang: keeping wallet balances up to date with exact decimal arithmetic, tracking budgets and debts, converting currencies with daily exchange rates, scanning receipts into editable drafts, answering questions in the assistant, checking login sessions and workspace roles, tracking storage and monthly AI quotas, and replying to support or feedback messages.',
				'If you opt in to mobile push notifications, Oewang sends only four alert types: completion of a queued receipt or statement import, an 80% budget warning, a 100% budget alert, and workspace invitations. Push payloads do not include session tokens or file contents.',
				'We do not sell your data, and we do not run third-party ad tracking. Oewang does not train AI models on your financial records, receipts, or chat messages.'
			]
		},
		{
			id: 'encryption-security',
			number: '04',
			title: 'Security and Encryption Boundaries',
			paragraphs: [
				'We try to be clear about what our security controls cover and what they do not cover.'
			],
			bullets: [
				{
					text: 'Transport and payload encryption: traffic between your browser and app.oewang.com is protected with standard HTTPS/TLS. Traffic between the web app server and the Rust API, between the API and the AI service, and between the mobile app and the API adds an application-layer envelope (OWE1: X25519 key exchange, HKDF-SHA-256, AES-256-GCM, and pinned Ed25519 keys with replay checks). Because Oewang’s API server must decrypt requests and store your ledger in PostgreSQL to run the app, this is not zero-knowledge encryption and does not protect data if the API server itself is compromised.'
				},
				{
					text: 'Uploaded files: receipts and statements are checked for actual file type (HTML and SVG are rejected), stored in Cloudflare R2 under server-generated keys, and transferred through the API in 512 KiB chunks rather than through presigned download links.'
				},
				{
					text: 'Workspace separation: your active workspace ID comes from your verified JWT claims rather than request parameters. Every database query filters by workspace_id and active status, and lookups outside your workspace return 404.'
				},
				{
					text: 'Cookies and mobile tokens: web sessions use 15-minute access JWTs and 30-day rotating refresh tokens stored in __Host- HttpOnly Secure SameSite=Lax cookies. Refresh token reuse revokes the token family. On mobile, tokens are stored in iOS Keychain or Android Keystore.'
				},
				{
					text: 'Logging limits: application logs are configured not to record passwords, tokens, keys, decrypted OWE1 bodies, uploaded file contents, or Telegram message text, captions, photos, and replies.'
				}
			]
		},
		{
			id: 'ai-processing',
			number: '05',
			title: 'AI Assistant and Receipt Scanning',
			paragraphs: [
				'When you send a message to the assistant, scan a receipt, or import a bank statement, Oewang sends the prompt or file along with the workspace context needed for the task (such as wallet names and category names) to our AI service and the configured upstream LLM provider so the request can be fulfilled. Handling by the upstream model provider is subject to that provider’s own data terms.',
				'Receipt and statement extraction runs in a separate step with no write tools attached, so text printed on a receipt or statement cannot trigger changes to your ledger. On the web, scans open as an editable draft until you confirm. All totals and percentages are calculated by the Rust API rather than the language model, and destructive chat actions (such as deleting a transaction, deleting a debt, or splitting a bill) require a separate confirmation turn.'
			]
		},
		{
			id: 'channels-integrations',
			number: '06',
			title: 'Telegram Bot and MCP Access',
			paragraphs: [
				'Linking Telegram uses a single-use deep link that expires after 10 minutes. The bot only responds in private 1-on-1 chats from your linked Telegram account and ignores group chats. Every incoming message re-checks your current workspace membership and role, and message contents are not written to server logs.',
				'If you connect an external AI client such as Claude or ChatGPT via MCP (using a Personal Access Token or OAuth 2.1 with PKCE), access is limited to the workspaces you select, your current workspace role, and per-minute rate limits. MCP does not expose raw vault files, workspace deletion, currency conversion, account settings, or bulk deletes.',
				'Signing out everywhere, changing or resetting your password, leaving a workspace, or disconnecting in Settings immediately revokes Telegram links and MCP tokens.'
			]
		},
		{
			id: 'processors',
			number: '07',
			title: 'Infrastructure and Third-Party Services',
			paragraphs: [
				'Oewang uses a small number of third-party providers to host and run the app. There is no payment processor because Oewang currently has no paid billing or card collection.'
			],
			bullets: [
				{
					text: 'Server hosting and database: dedicated VPS container hosting (Coolify) running the web app, Rust API, Python AI service, and PostgreSQL database.'
				},
				{
					text: 'Cloudflare: TLS edge routing, Cloudflare Access for operator console login, and Cloudflare R2 for storing uploaded receipts and statements.'
				},
				{
					text: 'Resend: transactional email delivery for password reset links and workspace invitations.'
				},
				{
					text: 'Upstream AI model providers: invoked only when you use chat, receipt OCR, or bank statement import.'
				},
				{
					text: 'Firebase Cloud Messaging (Google) and Apple Push Notification service (APNs): delivery of opt-in mobile push notifications.'
				},
				{
					text: 'Sentry: technical error reporting for the web and mobile apps.'
				},
				{
					text: 'APILayer Exchange Rate API: fetched once per day for public currency exchange rates. No user data is sent in these requests.'
				}
			]
		},
		{
			id: 'retention-deletion',
			number: '08',
			title: 'Data Retention and Deleting Your Account',
			paragraphs: [
				'We keep your workspace records while your account or shared workspace remains active. Inside an active workspace, deleting a transaction, wallet, category, or file marks it as soft-deleted and keeps an audit entry so ledger history stays consistent.',
				'You can delete your account yourself at any time from Account → Security / Danger Zone on web or mobile by typing DELETE. Deletion runs immediately in a single database transaction: your email is replaced with a non-routable placeholder (freeing your email for future sign-up), your name becomes "Deleted user", your profile photo and password hash are cleared, and every active session, passkey, push token, Telegram link, and MCP token is revoked at once.',
				'Workspaces you own alone are soft-deleted with your account. If you own a shared workspace with other members, the app asks you to transfer ownership or delete that workspace first. You are automatically removed from workspaces owned by others.'
			]
		},
		{
			id: 'privacy-rights',
			number: '09',
			title: 'Your Rights (Indonesia UU PDP, GDPR, and Local Laws)',
			paragraphs: [
				'Depending on where you live, including under Indonesia’s Personal Data Protection Law (UU No. 27 Tahun 2022) and the EU/UK GDPR, you have the right to access, correct, export, restrict, or delete your personal data.',
				'You can export workspace transactions as CSV directly inside the app, update your profile and sessions in Account settings, and delete your account without contacting support. For any request you cannot complete in the app, email support@oewang.com and we will respond within 30 days (or sooner where local law requires).'
			]
		},
		{
			id: 'children-changes-contact',
			number: '10',
			title: 'Age Limit, Updates, and Contact',
			paragraphs: [
				'Oewang is intended for users aged 18 and over. We do not knowingly collect personal data from children under 18.',
				'If we change how Oewang handles data, we will update this page and the date at the top.',
				'Questions, privacy requests, or security reports can be sent to support@oewang.com.'
			]
		}
	]
};

export const TERMS_DOC: LegalDocument = {
	slug: 'terms',
	kicker: 'OEWANG · TERMS',
	title: 'Terms and Conditions',
	subtitle:
		'Basic rules for using the Oewang web app, mobile app, Telegram bot, and MCP endpoint.',
	lastUpdated: 'December 15, 2026',
	metaDescription: 'Terms and Conditions for the Oewang personal and household finance app.',
	sections: [
		{
			id: 'service',
			number: '01',
			title: 'The App and Usage Limits',
			paragraphs: [
				'Oewang is a personal and household finance app available on the web (app.oewang.com), iOS and Android (com.oewang.app), Telegram, and MCP.',
				'Every workspace starts on the Free plan. Oewang does not currently collect payments or run subscriptions; storage and monthly AI quotas are configured by operators and shown in Settings → Usage.'
			]
		},
		{
			id: 'accounts-workspaces',
			number: '02',
			title: 'Accounts and Shared Workspaces',
			paragraphs: [
				'You are responsible for keeping your password, passkeys, active sessions, Telegram link, and MCP tokens secure. Workspace owners manage member invitations, roles (owner, admin, member), base currency changes, and workspace deletion.',
				'We may suspend a workspace or disable an account if needed to stop abuse, unauthorized access, or illegal activity. Suspending a workspace pauses access without erasing its underlying records.'
			]
		},
		{
			id: 'your-content',
			number: '03',
			title: 'Your Records',
			paragraphs: [
				'You keep ownership of the transactions, notes, budgets, debts, and files you enter or upload. You give Oewang permission only to store, transmit, display, and process that data to provide the app to you and the workspace members you invite.'
			]
		},
		{
			id: 'financial-disclaimer',
			number: '04',
			title: 'No Financial or Tax Advice',
			paragraphs: [
				'Oewang is a personal record-keeping app. It does not provide financial, accounting, legal, or tax advice. Daily exchange rates, receipt OCR drafts, and assistant replies are provided for convenience and can contain mistakes.',
				'Please verify extracted receipts and transactions before saving them, and rely on qualified professionals for accounting or tax filings.'
			]
		},
		{
			id: 'termination-liability',
			number: '05',
			title: 'Stopping Use and Liability',
			paragraphs: [
				'You can stop using Oewang and delete your account inside the app at any time. The service is provided as is and as available without a guarantee of uninterrupted uptime. To the extent permitted by law, Oewang is not liable for indirect, incidental, or consequential damages resulting from use of the app.'
			]
		},
		{
			id: 'contact',
			number: '06',
			title: 'Contact',
			paragraphs: ['Questions about these Terms can be emailed to support@oewang.com.']
		}
	]
};

export const DELETE_ACCOUNT_DOC: LegalDocument = {
	slug: 'delete-account',
	kicker: 'OEWANG · ACCOUNT',
	title: 'Delete Your Account',
	subtitle:
		'How to delete your Oewang account directly on web or mobile, and what happens to your data right away.',
	lastUpdated: 'December 15, 2026',
	metaDescription:
		'Instructions for deleting your Oewang account, handling shared workspaces, and revoking sessions and connected channels.',
	sections: [
		{
			id: 'steps',
			number: '01',
			title: 'How to Delete Your Account',
			paragraphs: [
				'You can delete your account on the web without installing the app: open app.oewang.com/account/delete, sign in, and follow the steps there.'
			],
			bullets: [
				{
					lead: 'On the web:',
					text: 'sign in at app.oewang.com/account/delete, or go to Account → Security and choose "Delete account".'
				},
				{
					lead: 'In the mobile app (iOS or Android):',
					text: 'open Settings and choose "Delete account".'
				},
				{
					lead: 'Shared workspaces:',
					text: 'if you own a workspace with other active members, choose for each one whether to hand ownership to another member or delete the workspace.'
				},
				{
					lead: 'Confirm:',
					text: 'type DELETE and submit. Deletion happens at once and cannot be undone.'
				}
			],
			action: { label: 'Delete my account', href: 'https://app.oewang.com/account/delete' }
		},
		{
			id: 'what-happens',
			number: '02',
			title: 'What Happens Immediately',
			paragraphs: ['Account deletion runs inside a single database transaction as soon as you confirm.'],
			bullets: [
				{
					text: 'Profile anonymised: your email is replaced with a non-routable placeholder (so your real email can be used again later), your display name changes to "Deleted user", and your profile photo, color settings, and password hash are cleared.'
				},
				{
					text: 'Access revoked: every active web and mobile refresh token, passkey, mobile push token, Telegram link, and MCP token or OAuth grant is revoked immediately. Existing access tokens are rejected on the next request.'
				},
				{
					text: 'Workspaces handled: you leave workspaces owned by others, workspaces you own alone are soft-deleted, and shared workspaces you own are transferred or soft-deleted according to your choice.'
				}
			]
		},
		{
			id: 'help',
			number: '03',
			title: 'Locked Out of Your Account?',
			paragraphs: [
				'If you cannot sign in to delete your account yourself, email support@oewang.com from your registered email address and we will verify ownership and process the deletion.'
			]
		}
	]
};
