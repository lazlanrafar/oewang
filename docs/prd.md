# oewang: Product Requirements Document

Status: draft v0.1, 2026-11-02; Telegram added 2026-11-05 (D83); vault and usage added 2026-11-05 (D90, D92). Owner: Azlan. Part of the [oewang docs](README.md).

oewang is a personal finance tracker: daily income and expenses, wallets, categories, receipts, and an AI assistant that can read and write the same data through chat. This document covers a ground-up rewrite of the existing implementation ([legacy app](reference/legacy-app.md)) onto a new stack, with the scope cut to two features.

## 1. Problem

The current implementation works, but it costs too much to move.

- It is a seven-app Turborepo: a Next.js app, an admin dashboard, a marketing site, an ElysiaJS API, a Python AI service, a Go background worker, and a Flutter mobile app.
- It carries twelve feature areas (transactions, invoices, debts, budgets, contacts, vault, billing, integrations, notifications, metrics, workspaces, settings) across 42 database tables.
- Three processes write to Postgres directly (the API, the AI service, the worker). Business rules such as wallet balance arithmetic, workspace scoping and audit logging are implemented more than once, in two languages, and have drifted.
- Every API response is AES-256-GCM encrypted at the application layer on top of TLS. It adds a decryption step to every client call and buys nothing, because both ends hold the same key.
- The chat assistant exposes 34 tools, most of them for features that are not the point of the product.

The result: a small change touches several apps, and deleting a feature is harder than rebuilding the two that matter.

## 2. Goals and non-goals

### Goals

1. **G1. Two features, finished.** Transactions (full CRUD, line items, attachments, CSV and AI import) and AI chat (tool-calling assistant plus receipt OCR). Nothing else. Telegram (section 6.11) is those same two features reached from a chat, added by D83; it brings no feature of its own. The vault page (section 6.5, D90) browses the files those two features already store, and the usage page (section 6.13, D92) reports what they cost.
2. **G2. One writer.** Exactly one process holds a database connection. Every business rule is enforced in exactly one place.
3. **G3. Same product, new stack.** Screens, layouts and interactions carry over from the old app. The code does not.
4. **G4. Multi-workspace stays.** A user belongs to several workspaces with a role in each, as today.
5. **G5. Ready for a second language without a refactor.** English copy only, but every string resolves through a dictionary.
6. **G6. Documented as it is built.** `docs/` is the shared context for people and for coding agents.

### Non-goals for v1

Each of these exists in the old app and is deliberately left out. Adding any of them needs its own PRD.

- Invoices: creation, sending, the public invoice page, payment tracking.
- ~~Debts and receivables, including the related chat tools.~~ Debts came back with D120 (section 6.20), with their chat tools. The debt canvas stays out.
- ~~Budgets.~~ Budgets came back with D103 (BUD-1 to BUD-4, section 6.15), with their chat canvas. Budget alerts at 80% and 100% came back as push notifications with D116 (PUSH-3); every other kind of notification stays out.
- ~~Contacts and bill splitting.~~ Contacts and bill splitting came back with D120 (sections 6.20 and 6.21).
- ~~Vault as a browsable feature: `vault_files` exists only to back attachments and receipts.~~ The vault page came back with D90 (VLT-6 to VLT-13). Still out: document RAG and a `search_documents` tool.
- Billing: ~~plans, AI token quotas, storage limits,~~ Mayar payments, the upgrade flow. Plans with token, storage and feature limits came back with D128 (PLN-1 to PLN-8, section 6.23), assigned by an operator; payments and a self-serve upgrade stay out.
- Integrations: third-party connectors and webhooks. Telegram was on this list until D83 moved it into section 6.11, and MCP until D106 (section 6.17); nothing else on the old Apps page came with them (Gmail, Outlook).
- ~~The admin dashboard~~ and the marketing website. The admin dashboard came back as the operator console with D124 (CSL-1 to CSL-14, section 6.22), without impersonation and without plans or billing.
- ~~The Flutter mobile app and offline sync.~~ The mobile app came back with D113 (MOB-1 to MOB-9, section 6.18), with offline writes for transactions, wallets and categories (D114, D115).
- The Go background worker (D10).
- ~~The MCP server and its OAuth client registration.~~ The MCP server came back with D106 (MCP-1 to MCP-9, section 6.17).
- OAuth login. Email and password, and passkeys (D21, D110).
- Application-layer payload encryption (D9).
- Web search in chat. Canvas artifacts and chat charts were on this list until D88 brought the analysis canvas back for spending, income and burn rate, and D103 added the budget canvas; the debt canvas stays out with its feature.
- Anomaly detection and transaction classification.
- Notifications: in-app centre and email alerts. Push to the mobile app came back with D116 (PUSH-1 to PUSH-5, section 6.19), for four events only; D143 added a setting per phone and a daily reminder the phone makes itself (PUSH-6, PUSH-7).
- A second UI locale. The i18n layer ships, `en.json` is the only dictionary (D15).
- Realtime multi-client sync. A client refetches after its own mutation.
- Application-layer encryption of the browser-to-web-app hop, for v1 (D26). The two service hops are encrypted (D22); see [which hops are protected](api/encryption.md#which-hops-are-protected) for why the browser hop is different, and [Q8](#10-open-questions).

## 3. Personas

| Persona | Needs |
|---|---|
| **Individual tracker** (primary) | Record an expense in seconds, see where the money went this month, photograph a receipt instead of typing it. |
| **Household or small team owner** | One workspace shared with one or two others, control over who can write, a record of who changed what. |
| **Member** | Read the workspace's numbers, ask the assistant questions, no write access. |
| **The assistant** | Structured tools with clear errors, the workspace's wallets and categories on every turn, a refusal when the caller lacks the role. |

## 4. Product principles

1. **The ledger is the product.** Every feature exists to get a correct number into the ledger with less effort.
2. **Money is never approximate.** Decimal end to end, string on the wire, no floating point anywhere (D12).
3. **Nothing is written without the user seeing it.** A parsed receipt is a draft. A chat delete needs a confirmation turn (D20).
4. **One rule, one place.** If a rule is in Rust, it is not also in Python or in Svelte (D3, D4).
5. **Nothing is really deleted.** Soft delete on every workspace-scoped row, audit log on every mutation (D14).

## 5. Scope decisions

Confirmed by the owner on 2026-11-02, and recorded in the [decision log](architecture.md#decision-log).

| Area | Decision | Decision ID |
|---|---|---|
| Tenancy | Multi-workspace with roles `owner`, `admin`, `member`, as in the old app | D7 |
| Data model | Full schema for the transaction and chat domain; other domains dropped | D8 |
| Chat | Tool-calling assistant that writes to the database, plus receipt OCR | D17 |
| AI split | Python owns all LLM work; Rust owns the database and the business rules | D3, D4 |
| Frontend | SvelteKit SSR acting as a BFF, session in an httpOnly cookie | D5, D6 |
| UI | Port the old visual design; English only, through an i18n dictionary | D15 |

### 5.1 Interpretation of the data model decision

"Full data model" means full for the transaction and chat domain, not the old 42 tables. The sixteen tables in scope are listed in [data model](data-model.md#tables-in-scope). Debts and contacts came back later with D120 (`contacts`, `debts`, `debt_payments`). Out of scope: invoices, notifications, billing, orders, pricing, plan features, workspace addons, integrations, MCP tables, articles, FAQs, device tokens, push subscriptions, privacy requests, webhook events, system settings, knowledge chunks.

### 5.2 Assumptions

Work proceeds on these unless corrected.

| ID | Assumption |
|---|---|
| **A1** | The LLM provider is Claude. `claude-sonnet-5-5` runs the chat tool loop; `claude-opus-5` runs receipt OCR and statement extraction, where a parse error is expensive. Both IDs are environment variables. |
| **A2** | The database starts empty. No production data is migrated from the old app (D16). |
| **A3** | Files are stored on the local filesystem in development and in S3-compatible object storage (Cloudflare R2) in production, behind one storage trait. |
| **A4** | ~~TLS is the only transport protection.~~ Superseded on 2026-11-02 by D22: every body on the two service hops is encrypted at the application layer with OWE1, on top of TLS. See [payload encryption](api/encryption.md). |
| **A5** | Asynchronous work (AI statement import) runs as a tokio task inside the API, with job state in `transaction_import_jobs` so the UI can still poll (D10). |

## 6. Requirements

Requirement IDs are referenced by every other doc and by each backlog story. They do not change once assigned.

### 6.1 Platform (PLT)

| ID | Requirement |
|---|---|
| PLT-1 | The system runs as three processes: the web app (3000), the API (3002), the AI service (3004). |
| PLT-2 | The API is the only process that opens a connection to PostgreSQL. |
| PLT-3 | The AI service performs every side effect through the API's internal endpoints. It holds no database credentials. |
| PLT-4 | The browser never calls the API or the AI service directly. All traffic passes through SvelteKit server routes. |
| PLT-5 | Each app builds, runs and is deployed independently. The apps share no code package; they speak HTTP. |

### 6.2 Authentication and tenancy (AUTH, WS)

| ID | Requirement |
|---|---|
| AUTH-1 | A user registers with an email address and a password. The password is hashed with Argon2id. |
| AUTH-2 | A successful login returns a JWT signed with HS256, carrying `user_id`, `workspace_id`, `role` and `exp`. |
| AUTH-3 | The token is stored in an `httpOnly` cookie set by the SvelteKit server. Client-side JavaScript never reads it. |
| AUTH-4 | The API derives `workspace_id` only from JWT claims, and rejects any `workspace_id` supplied in a body or query string. |
| AUTH-5 | An unknown email and a wrong password return the same error and take comparable time. |
| AUTH-6 | Authentication endpoints are rate limited to 10 requests per 15 minutes per browser address, and sign-in, sign-up and password reset also per email address (D112). |
| AUTH-7 | A session is a 15 minute access JWT plus a 30 day refresh token, both in `httpOnly` cookies (D38). |
| AUTH-8 | Refresh and password reset tokens are stored as SHA-256 hashes. The raw token is never persisted. |
| AUTH-9 | A refresh rotates the token. Reusing a rotated token revokes every token descended from that login. |
| AUTH-10 | A user can reset a forgotten password through a single-use emailed token that expires in 1 hour. The request endpoint always answers 204, so it cannot enumerate users. A successful reset revokes every session. |
| AUTH-11 | A user may change their display name. The email is shown and cannot be changed (D94). |
| AUTH-12 | A user may change their password by giving the current one. Every other session and Telegram link ends; the browser that changed it stays signed in (D94). |
| AUTH-13 | A user may set and remove a profile photo. It is kept as a 256px square JPEG under the user, not a workspace, and served through the app (D94). |
| AUTH-14 | A signed-in user may add passkeys and remove them, and sign in with one instead of a password, without typing an email first. A failed passkey sign-in answers as a wrong password does (D110). |
| AUTH-15 | A signed-in user may delete their own account by sending the word `DELETE`. It happens at once, in one transaction: the user row is anonymised (the email freed for a new sign-up) and soft-deleted, and every session, Telegram link, MCP token, passkey and device token ends. They leave the workspaces they do not own; one they own alone is deleted with them; for each one they own that others use, the request either deletes it or hands it to one of those members, and a request missing a decision is refused whole. Each affected workspace gets an audit row (D140). |
| WS-1 | A user may belong to several workspaces, with one role per workspace. |
| WS-2 | A user may switch workspace and receives a re-scoped JWT. |
| WS-3 | A workspace owner or admin may invite a user by email and remove a member. An invitation is accepted only by the account with the address it was sent to, and accepting never changes the role of someone already in the workspace. Only an owner may change or remove an owner. Every invite, revoke, join, role change and removal is audited. Settings → Members lists both (D104). |
| WS-4 | The last remaining owner cannot be removed or demoted. |
| WS-5 | Registration creates a user and opens a session with no workspace. The first workspace is created on its own page, which makes the user its `owner` and seeds it, or joined by accepting an invitation (amended by D109). |
| WS-6 | A signed-in user may create another workspace, which they own, seeded as registration seeds one, and is switched into it. One person owns at most 10 (D94). |
| WS-7 | Every sign-in passes a check page. A session with a workspace goes on; one without goes into the first workspace the user belongs to, or to the create-workspace page if there is none, unless it is accepting an invitation. A session without a workspace reaches no workspace data (D109). |

### 6.3 Wallets and categories (WAL, CAT)

| ID | Requirement |
|---|---|
| WAL-1 | A workspace has wallets, optionally grouped into wallet groups. |
| WAL-2 | A wallet carries a balance as `decimal(19,4)`, a sort order, an "include in totals" flag and a default flag. |
| WAL-3 | Exactly one wallet per workspace is the default. Setting a new default clears the previous one in the same transaction. |
| WAL-4 | A wallet with live transactions cannot be deleted. |
| WAL-5 | A wallet has its own ISO 4217 currency, defaulting to the workspace currency. Its balance is denominated in it (D37). |
| WAL-6 | A wallet's currency is locked once it has a live transaction. The workspace currency is locked once any transaction exists, except through a conversion (WAL-7). |
| WAL-7 | An owner may convert the workspace currency once transactions exist (D105). One rate, prefilled from the newest stored snapshot and editable, reprices every transaction (deleted ones included) and every budget in one database transaction: a row whose wallet is already in the new currency takes rate 1, every other row chains its old base rate through the new one. Before anything changes, the page warns that every figure from before will read at that one rate, not at the rate of its own day, and that converting back is not exact; the owner types the new code to confirm. Audited as `workspace.currency_converted`. |
| CAT-1 | A category has a type, `income` or `expense`, and a sort order. |
| CAT-2 | Deleting a category sets `category_id` to null on its transactions instead of blocking. |
| CAT-3 | A new workspace is seeded with a default set of categories and one default wallet. |

### 6.4 Transactions (TXN)

| ID | Requirement |
|---|---|
| TXN-1 | A transaction has one of three types: `income`, `expense`, `transfer`. |
| TXN-2 | `amount` is stored as `decimal(19,4)`, always positive. Direction comes from the type. |
| TXN-3 | Creating a transaction adjusts wallet balances atomically with the insert, per the rules in [data model](data-model.md#balance-arithmetic). |
| TXN-4 | Updating a transaction reverses the previous balance effect and applies the new one, atomically. |
| TXN-5 | Deleting a transaction soft-deletes it and reverses its balance effect. |
| TXN-6 | Wallet rows affected by a balance change are row-locked for the duration of the database transaction. |
| TXN-7 | A `transfer` carries a `to_wallet_id` that differs from `wallet_id`. Other types leave it null. |
| TXN-8 | The transaction list supports filtering by wallet, category, type, date range and free-text search. The ready flag was removed by D107. |
| TXN-9 | Filter state lives in URL search parameters and survives a reload. |
| TXN-10 | Transactions can be exported as CSV, honouring the active filters. Exported rows are marked. |
| TXN-11 | Transactions can be imported from CSV or XLSX through a field-mapping wizard, committed through a bulk endpoint. |
| TXN-12 | A transaction can carry line items (name, brand, quantity, unit, unit price, amount, category). |
| TXN-13 | A transaction can carry file attachments. |
| TXN-14 | Several transactions can be updated or deleted in one bulk action. |
| TXN-15 | Write operations require role `owner` or `admin`. |
| TXN-16 | Every imported transaction carries a deterministic content fingerprint, unique per workspace. A row whose fingerprint already exists is counted as a duplicate and skipped (D29). |
| TXN-17 | An import job stuck in `pending` for more than 10 minutes is reported as stale and offers a retry. A failed job keeps its uploaded file. |
| TXN-18 | A transfer carries `to_amount` in the destination wallet's currency. A cross-currency transfer moves two different figures (D37). |
| TXN-19 | Every transaction stores `base_amount`, its value in the workspace currency, computed at write time. Reports sum that column and never convert at read time. |
| TXN-20 | A transaction may be entered in a currency other than its wallet's. It is converted once at entry; the entered amount, its currency and the rate used are stored on the row. The rate prefills from a daily source and the user may override it (D39). |
| TXN-21 | The transaction list shows the wallet-currency amount and, when the entry currency differed, the original amount beside it. Totals always render in the workspace currency. |
| TXN-22 | At write time the rate resolves in a fixed order and a write never fails while any cached rate exists. How the rate was obtained and which day it belongs to are stored on the row, and a stale rate is marked in the UI (D43). |
| TXN-23 | An import converts each row with the rate for that row's own date. A row with no rate available is skipped and reported (D45). |
| TXN-24 | A line item whose category differs from its transaction's moves its amount to that category in every figure grouped by category. What is left of the transaction, floored at zero, stays with the transaction's category, as do items with no category. Nothing is prorated: when categorised items exceed the amount, the figures do too (D123). |
| TXN-25 | The category filter matches a transaction through any of its shares. The row keeps its whole amount and carries the matched portion beside it; filtered totals count the portion. |
| TXN-26 | A transaction whose items span other categories shows its own category with the count of the others ("Groceries +2"). The count is derived, never stored. |
| TXN-27 | The receipt scan proposes a category for every item, from the workspace's existing categories only; an item it is unsure of stays empty. The same proposal can be asked for one existing transaction's items. Each item's category is editable with the category picker (D79), which offers the transaction's type. |
| TXN-29 | An item's category defaults to the one last given to an item of the same key (the key of ITM-1) in the workspace. The receipt scan fills those first and asks the model only for items never categorised before, so a correction made once holds for the next receipt. The default is read from past items; there is no rules table. |
| TXN-28 | The create-transaction tool in chat, MCP and Telegram takes optional items (name, amount, category), so "500k at the supermarket, 40k of it cigarettes" is one transaction with one categorised item. |

### 6.5 Files (VLT)

| ID | Requirement |
|---|---|
| VLT-1 | The API accepts upload of JPEG, PNG, WebP and PDF files up to 10 MB, in 512 KiB chunks sent as base64 JSON inside OWE1 ([file bytes](api/encryption.md#file-bytes)). Originally written as multipart; chunked since D23. |
| VLT-2 | Files are stored behind a storage trait: local filesystem in development, S3-compatible storage in production. |
| VLT-3 | Download happens through the API in encrypted chunks. No signed object-storage URL is ever issued (D23). |
| VLT-4 | Files are workspace-scoped. A cross-workspace request returns 404, not 403. |
| VLT-5 | Removing an attachment soft-deletes the join row, not the file. |
| VLT-6 | `/vault` lists the workspace's ready files as a grid or a list, newest first, with search by name. The search, the view and the open file live in the URL (UI-8). The grid loads 15 at a time with infinite scroll. Dropping files anywhere on the page uploads them (D90). |
| VLT-7 | A file opens in its own sheet: a preview (the image, or the PDF in a frame), its name, date created, format and size, its tags, the transactions that carry it, and open, download and delete. The same sheet opens from an attachment on a transaction. |
| VLT-8 | A writer can rename a file. The name is cleaned the way an upload filename is. |
| VLT-9 | A writer can tag a file: at most 10 tags of at most 32 characters, trimmed, duplicates dropped case-insensitively keeping the first spelling. A tag over the limit is refused, never cut. |
| VLT-10 | The file sheet lists the newest 20 live transactions that carry the file, each linking to its detail sheet, with the exact count beside them. |
| VLT-11 | Deleting a file asks first, says how many transactions it is attached to, and detaches it from all of them in the same database transaction as the soft delete. |
| VLT-12 | An image file gets a small square preview, made by the API once on first request and stored beside the file. A PDF or an undecodable image gets an icon and is never retried (D91). |
| VLT-13 | On a transaction, attachments are square tiles. The form sheet and the detail sheet each offer the vault picker, which searches, sorts and filters across every page on the server and can upload new files. A change in the detail sheet saves at once. |

### 6.6 Chat (CHAT)

| ID | Requirement |
|---|---|
| CHAT-1 | Each conversation persists as a session row with its messages. |
| CHAT-2 | Responses stream to the browser over server-sent events. |
| CHAT-3 | The assistant has access to the fifteen tools listed in [AI service](ai/service.md#tool-catalog) and no others (D17, D88, D103). |
| CHAT-4 | Tool calls are executed by the API, which enforces the caller's role and writes an audit log row. |
| CHAT-5 | The tool loop stops after at most 8 rounds per user turn. |
| CHAT-6 | `delete_transaction` requires explicit user confirmation in a separate turn. |
| CHAT-7 | The system prompt includes the workspace's current wallets and categories on every turn. |
| CHAT-8 | A session title is generated from the first user message. |
| CHAT-9 | Aborting a stream stops generation and persists the partial reply. |
| CHAT-10 | Workspace-level custom instructions and a response language setting are appended to the system prompt. |
| CHAT-11 | Entity names in assistant output are clickable links in a fixed scheme, intercepted by the renderer. External links render as plain text (D33). |
| CHAT-12 | A tool write invalidates the affected view and every view derived from it (D32). |
| CHAT-13 | The chat canvas mounts the real application component in a side panel, driven by URL parameters. No model-authored UI (D31). The analysis canvases of CHAT-16 are built by the API, not the model, and keep the same URL rules. |
| CHAT-14 | Tool calls render as human labels with collapsed grouping. Assistant text arriving before the last tool call is suppressed while tools are still running. |
| CHAT-15 | The model performs no arithmetic. Every number it states is computed, rounded and formatted by the API (D27). |
| CHAT-16 | Four analysis tools, `get_spending_analysis`, `get_income_summary`, `get_burn_rate` and `get_budget_status` (D103), each leave a canvas artifact of the same report the model read. The API builds the payload from the database and injects it into the stream after the tool's result; the AI service never carries one, and one arriving from upstream is dropped (D88). |
| CHAT-17 | An artifact opens the canvas as it arrives. A conversation's artifacts are listed as tabs, each message that made one carries a toggle for it, and the open one lives in `?canvas=<kind>&id=<tool call id>` (UI-8). An empty range leaves no artifact. |
| CHAT-18 | Artifacts are stored on the assistant message with the tool call that made them, so a reload reopens the same canvas with the figures as they were when it was answered. |
| CHAT-19 | The chat screen is the old app's layout: a header with the way back to the overview, the title and a new-chat button; the conversation in one centred column; a floating composer at the bottom with the conversation list behind its history button (D87). |

### 6.7 AI parsing (AI)

| ID | Requirement |
|---|---|
| AI-1 | Uploading a receipt image produces an editable draft: merchant, date, total, currency, line items. |
| AI-2 | A receipt draft is never committed as a transaction without user confirmation. Exception: a receipt sent to the Telegram bot is saved on arrival, because sending it is the request and the reply carries the undo (TG-5, D86). |
| AI-3 | An unreadable receipt returns a 422 with a specific error code, not a 500. |
| AI-4 | A bank statement image or PDF can be imported asynchronously, returning a job ID immediately. |
| AI-5 | A failed import row counts as skipped and does not abort the job. |
| AI-6 | Import job status, imported count, skipped count and duplicate count are readable by polling. |
| AI-7 | Extraction output passes through cross-field consistency checks and arithmetic fixes, in code, before the user sees it. Corrected fields are marked (D30). |
| AI-8 | Tool results are a compact projection of the row, truncated to a byte budget that sets an explicit `truncated` flag (D34). |
| AI-9 | A file with columns is imported by mapping its **columns** with one model call. Rows are transformed by deterministic code. The model never sees an amount (D28). |
| AI-10 | Extraction escalates on evidence: a cheap model first, a computed quality score, a stronger model only when the score is below the threshold, then targeted re-extraction of only the invalid fields. Bounded by a call cap and a wall-clock budget (D36). |
| AI-11 | A draft carries its quality score, the fields the ladder is unsure about, and the fields arithmetic corrected. The confirmation sheet marks both. A Telegram reply names both as "Please check" (TG-6). |
| AI-12 | A receipt the reader cannot answer for is kept in the vault as pending and retried for up to 24 hours. When it reads, the expense is saved as the bot saves one, on the web too, and the person is told where they sent it. Nothing has to be uploaded again (D95). |

### 6.8 User interface (UI)

| ID | Requirement |
|---|---|
| UI-1 | Every user-facing string resolves through the `en.json` dictionary. No literals in markup. |
| UI-2 | Transaction, account and chat screens reproduce the layout and interaction model of the old app, per the port maps in [transactions](features/transactions.md#ui-port-map), [accounts](features/accounts.md#ui-port-map) and [chat](features/chat.md#ui-port-map). |
| UI-3 | Light and dark mode are supported and the choice persists. |
| UI-4 | Destructive actions require confirmation. |
| UI-5 | Every monetary value renders with the currency it is denominated in and correct decimal precision. A wallet balance uses its wallet's currency; a total uses the workspace currency. |
| UI-6 | Every screen is usable at 375 px width. |
| UI-7 | Interactive elements are reachable by keyboard, and every path a pointer can take a keyboard can take too. **Two known failures, accepted so the interface matches the old app exactly (D66):** there is no visible focus indicator anywhere, which fails WCAG 2.4.7, and the income and expense colours render at 2.30:1 and 3.91:1 where body text needs 4.5:1, which fails 1.4.3. Colour is never the only carrier of meaning: an amount shows a sign, a category shows its name. Motion is opt-in under `prefers-reduced-motion` (D64). Both failures are the first thing to revisit if accessibility becomes a requirement. |
| UI-8 | View state lives in the URL. Every filter, search term, sort, page number, date range, grouping and open tab is a query parameter, so a refresh restores the view, the back button undoes a change, and a pasted link reproduces what the sender saw. Nothing that changes what is on screen is held only in a component. Per-browser conveniences (column visibility, density, sidebar collapsed) stay in `localStorage`; secrets never go in a URL. |
| UI-9 | Each user may choose the colours income and expense are drawn in, from swatches or any colour, or keep the default. The choice is theirs only and applies across the app, sheets and menus included. |
| UI-10 | Every error status gets a page in the brand's voice with a way out: 404, 401 (sign in), 403, 500 and 503 (try again) each with their own words, and a static last-resort page when the error page itself cannot render. |

### 6.9 Security (SEC)

Specified in [payload encryption](api/encryption.md), [hardening](security/hardening.md) and [AI safety](security/ai-safety.md).

#### Payload encryption

| ID | Requirement |
|---|---|
| SEC-1 | Every request body and response body between the web app and the API, and between the API and the AI service, is encrypted at the application layer on top of TLS (D22). |
| SEC-2 | Keys come from a per-session X25519 handshake with HKDF-SHA-256, producing one AES-256-GCM key per direction. |
| SEC-3 | The handshake is signed with a long-term Ed25519 key that every client pins. A client that cannot verify it stops, and never falls back to plaintext. |
| SEC-4 | Each message is bound through AEAD associated data to its session, method, path, request ID, timestamp and HTTP status. |
| SEC-5 | Query strings travel encrypted in a header. A plaintext query on a protected route is rejected. |
| SEC-6 | A replayed request is rejected: timestamp within 120 seconds, request ID unseen for 5 minutes. |
| SEC-7 | Chat stream events are sealed individually, with a per-stream sequence number in the associated data. |
| SEC-8 | File bytes are transferred through the API in encrypted chunks. No signed object-storage URLs (D23). |

#### Hardening

| ID | Requirement |
|---|---|
| SEC-9 | Every database query uses bound parameters. No string concatenation into SQL. |
| SEC-10 | Dynamic sort and order values map to fixed fragments, never interpolated. |
| SEC-11 | Assistant Markdown is sanitized with an allow-list before rendering. `{@html …}` is used nowhere else. |
| SEC-12 | An uploaded file's actual type is sniffed from its bytes and must match the declared type. SVG and HTML are never accepted. |
| SEC-13 | A storage key is generated by the API. A client-supplied filename never becomes a path. |
| SEC-14 | No endpoint fetches a user-supplied URL. |
| SEC-15 | The web app sets a Content Security Policy with no `'unsafe-inline'` in `script-src`, plus HSTS, `nosniff`, a referrer policy and `frame-ancestors 'none'`. |
| SEC-16 | The API accepts no cross-origin browser request. |
| SEC-17 | Chat is limited to 20 turns per workspace per minute. |
| SEC-18 | Size caps: 1 MB request body, 10 MB file, 500 rows per bulk operation, 5,000 rows per import job, 100 per page. |
| SEC-19 | Timeouts: 30 second request, 120 second chat stream, 10 second database statement, 5 second pool acquire. |
| SEC-20 | `cargo audit`, `bun audit` and `pip-audit` run in CI and fail the build on a known vulnerability. |

#### AI safety

| ID | Requirement |
|---|---|
| SEC-21 | Receipt and statement extraction runs with no tools available to the model (D24). |
| SEC-22 | Untrusted document text enters a prompt inside a labelled block, and is never passed as an unreviewed tool argument. |
| SEC-23 | Per turn, the API caps write tool calls at 20, deletes at 1, and transactions created at 20 (D25, raised from 3 and 3 by D130). |
| SEC-24 | A tool-created transaction has a configurable maximum amount. |
| SEC-25 | A delete confirmation is scoped to one transaction ID, expires after 5 minutes, and is not honoured on an unchallenged first call. |
| SEC-26 | No bulk write tool, no browsing tool, no URL-fetching tool, and no membership or settings tool exists. |

### 6.10 Operations (OPS)

| ID | Requirement |
|---|---|
| OPS-1 | Every mutation writes an audit log row inside the same database transaction as the mutation. |
| OPS-2 | Workspace-scoped records are never hard-deleted. |
| OPS-3 | Logs never contain passwords, JWTs, API keys or file contents. |
| OPS-4 | Errors use the envelope in [API conventions](api/conventions.md#the-envelope) with a stable code. |
| OPS-5 | Rate limits: 300 requests per minute authenticated, 30 per minute unauthenticated, 10 per 15 minutes on auth endpoints. |
| OPS-6 | Internal endpoints reject any request without a valid service API key. |
| OPS-7 | CI runs lint, typecheck and tests for all three apps before a change reaches `main`. For now it runs locally (`scripts/ci-local.sh`); the GitHub workflow is kept but runs only by hand, to save Actions minutes. |
| OPS-8 | A transaction's detail sheet shows its audit history: who changed what, when, and from which surface (D46). |

### 6.11 Telegram (TG)

Added by D83. See [Telegram](features/telegram.md).

| ID | Requirement |
|---|---|
| TG-1 | A member connects a private Telegram chat from the Apps page with a one-time link: random, stored hashed, valid for ten minutes, usable once, and bound to the member and workspace that minted it. Nothing a Telegram message carries names a workspace or a user. |
| TG-2 | Only private chats, and only the Telegram account that opened the link, can act through a connection. Group chats are refused. |
| TG-3 | A member holds one connection per workspace and a chat one connection at a time. Disconnecting from the Apps page, `/disconnect` in the chat, signing out everywhere, resetting the password and leaving the workspace each end it. |
| TG-4 | Every update re-reads the membership row. A member who can no longer write cannot write from Telegram; one who left the workspace is disconnected. |
| TG-5 | A receipt photo or PDF sent to the bot is saved as an expense with its items and the file attached, in the default account holding the receipt's currency, through the same vault, extraction and transaction services as the web flow. A receipt without a readable total is not saved. |
| TG-6 | The reply states what was saved, every figure formatted by the API: name, amount, category, date, items, this month's expense total and the category's total, and any field to check. Its buttons recategorise the transaction or delete it after a second tap. |
| TG-7 | A category is suggested by a tool-less model call over the merchant, the item names and the workspace's expense category names, and kept only when it names one of them exactly. Otherwise the transaction is uncategorised. |
| TG-8 | A text message is a turn of the assistant in the chat's own conversation, under every control a web turn has: the turn budget, the role gate, the delete confirmation and the per-workspace rate limit. The reply is plain text. |
| TG-9 | The API receives updates by long polling from its single instance. Each update is handled at most once. No route is exposed to Telegram. |
| TG-10 | Nothing Telegram sends is logged: no message text, caption, file or reply. The bot token is never logged. |

### 6.12 Overview (OVR)

Added by D87. See [Overview](features/overview.md).

| ID | Requirement |
|---|---|
| OVR-1 | `/overview` is the workspace's front page; `/` redirects to it. It greets the reader by first name and shows one date range, the current month by default, held in `?from&to` (UI-8). |
| OVR-2 | The overview tab shows income, expenses and net for the range with the change against the period of equal length before it, the top expense category, the average monthly burn, and the tracked balance of the wallets included in totals, marked partial when a rate is missing. Every figure is computed by the API (D27). |
| OVR-3 | The metrics tab charts income and expenses per month with their averages, the income and expense breakdowns by category, and the monthly burn rate. The tab lives in `?tab=`. |
| OVR-4 | A floating composer, the prompt chips and a click on a card each start a conversation: the session is created, the conversation opens, and the question is sent there. Nothing is sent twice on reload. |
| OVR-5 | The overview declares the summary, overview and wallet balance invalidation keys, so a chat write moves its figures without a reload (D32). |

### 6.13 Usage (USG)

Added by D92. See [Usage](features/usage.md).

| ID | Requirement |
|---|---|
| USG-1 | A workspace's storage used is derived from its rows: the sum of `size` and the count over ready, non-deleted files. No counter is stored. |
| USG-2 | Every model call's input and output tokens are recorded per workspace and per feature, with the model and the member it was made for, in an append-only table. A failed record never fails the call. |
| USG-3 | A settings page, readable by any member, shows storage used and tokens for this calendar month and all time, in total and by feature. ~~Nothing is limited.~~ Limits came with D128 (section 6.23). |

### 6.14 Database (FX, ITM)

Added by D97. Reference tables under a Database group in the sidebar, below Settings. Read only.

| ID | Requirement |
|---|---|
| FX-1 | A page lists the stored daily rate snapshot, every currency against the workspace currency and the inverse, searchable by code, with a date that picks the newest snapshot on or before it. |
| ITM-1 | A page lists every line item ever bought, one row per item (trimmed, case-insensitive name, per paying currency), with its last price, when it was last bought, how many times, and its lowest and highest price. Searchable and sortable on the server. A line with a negative amount is a discount and is never listed as an item. |
| ITM-2 | Opening an item shows its price history: every purchase, newest first, with date, price per unit, quantity, total and the transaction, which links to its detail sheet. A purchase whose receipt carried discount lines says so, with their sum; the list marks an item whose latest receipt did. |
| FX-2 | Every currency picker offers the currencies of the newest stored snapshot, each with its rate against the workspace currency. The transaction form prefills the entry rate and suggests the wallet's base rate from that snapshot; the user's figure always wins (D39). |

### 6.15 Budgets (BUD)

Added by D103, from the old app's budget page. Specified in [features/budgets.md](features/budgets.md).

| ID | Requirement |
|---|---|
| BUD-1 | A budget is a monthly limit in the workspace currency on one expense category. A category has at most one live budget, held by a unique index. Its category is fixed once created; only the limit changes. Admins and owners write; every member reads. |
| BUD-2 | For a calendar month (UTC), each budget shows its limit, what its category spent (live expenses, summed in `base_amount`), what remains, the whole percentage used, and a state: `warning` from 80%, `over` past 100%. The page shows the totals over every budget whatever the search: budgeted, spent and the share used. Every figure is computed in the API (D27). |
| BUD-3 | The page is the old one: three figures, a search, New budget, and a table sortable on the server by category, budget, spent, remaining and percentage. The month, the search and the sort live in the URL; a month stepper moves between months. |
| BUD-4 | Deleting a category deletes its budget in the same transaction, with its own audit row. |
| BUD-5 | `get_budget_status` answers for one month (the current one by default) and leaves a `budget` canvas: spent and remaining against the total, a bar per budget with the fullest first, and the API's summary sentence. |
| BUD-6 | What a budget's category spent is the sum of its category shares (TXN-24), not of the transactions filed under it: an item categorised elsewhere leaves the budget, and an item categorised into it enters. |

### 6.16 Feedback (FB)

Added by D104, from the old app's feedback section.

| ID | Requirement |
|---|---|
| FB-1 | Any member may send feedback from Settings → Feedback: a type (bug, feature, other) and a message of at most 5000 characters. It is stored with the sender and the workspace, and audited. There is no screenshot and no inbox in the product; rows are read in the database. |
| FB-2 | Any member may report an answer from the AI assistant. The report is feedback of type `report`, its message carrying the reason and the chat session and message ids, stored, audited and read in the console as other feedback is. |

### 6.17 MCP (MCP)

Added by D106. Specified in [features/mcp.md](features/mcp.md).

| ID | Requirement |
|---|---|
| MCP-1 | An MCP server at `{APP_URL}/mcp`: stateless Streamable HTTP, JSON-RPC 2.0, `initialize`, `ping`, `tools/list`, `tools/call`. The app relays to the API over OWE1; the API holds every rule. |
| MCP-2 | A person makes personal access tokens in Account → MCP: a name, every workspace or a picked set, and an expiry of 30, 90 or 365 days or none. The token is shown once and stored as SHA-256. Revoking, a password change or reset, and signing out everywhere end it. |
| MCP-3 | Every call resolves its workspace inside the token's grant and a live membership, and reads the role from the membership row. A token reaching more than one workspace takes `workspace_id` on every tool. |
| MCP-4 | Tools cover the workspace's data: transactions and items, wallets and groups, categories, budgets, reports, items and rates, vault metadata, members and invites, assistant settings, feedback, and an import of rows through the CSV import. Each runs the web's own handler, so its rules apply unchanged. |
| MCP-5 | Not exposed: deleting a workspace, converting its currency, account settings and MCP tokens, file bytes, bulk update and delete. |
| MCP-6 | Per token per minute: 120 calls, 30 writes, 5 deletes. Every delete needs a second call with `confirmed: true` within five minutes. |
| MCP-7 | Every write made through MCP is audited with source `mcp` (imports keep `import`). |
| MCP-8 | A refused token gets 401 with `WWW-Authenticate` pointing at the protected-resource metadata. It never affects the browser session of whoever relays it. |
| MCP-9 | OAuth 2.1 for connector apps (claude.ai, ChatGPT): discovery metadata, dynamic client registration, PKCE S256 only, exact redirect URIs, a consent page with the workspace choice, single-use codes, rotating refresh tokens. Connected apps are listed and disconnectable in Account → MCP. |

### 6.18 Mobile (MOB)

Added by D113, from the old Flutter app. Specified in [features/mobile.md](features/mobile.md).

| ID | Requirement |
|---|---|
| MOB-1 | A Flutter app in `apps/native` for iOS and Android, under the old app's store identity (`com.oewang.app`). Each screen ported from the old Flutter app keeps its look; screens the old app never had (chat, receipt scan, vault, passkeys, Telegram) are adapted from the web app with the old app's components and tokens. |
| MOB-2 | The app calls the API directly, never through the web app (D113). Every body is OWE1, with the API's signing key pinned in the build; the access and refresh tokens live only in the platform's secure storage and are never logged. |
| MOB-3 | Sign-in, sign-up, the `/sync` workspace check (D109), workspace creation and switching, sign-out, as on the web. |
| MOB-4 | Transactions (daily, calendar, monthly, summary, search, form), accounts and groups, categories, budgets, stats and settings, on the same routes as the web. Every figure comes from the API (D27); no amount is ever a `double` (D12). |
| MOB-5 | A viewer sees no control that writes. The API still refuses the write. |
| MOB-6 | Creating, editing and deleting transactions, wallets and categories work offline. Writes queue on the device and replay in order when the connection returns. A balance shown offline is a local estimate, replaced by the API's figure after the queue drains. |
| MOB-7 | A queued edit whose row changed or was deleted elsewhere is refused by the API (`409 STALE`, D115). The app shows the conflict and the person chooses to discard their change or apply it over the current row. Nothing is overwritten silently. |
| MOB-8 | Chat with streaming answers, receipt scanning from the camera or gallery, and the vault, on the web's routes. |
| MOB-9 | Passkey sign-in, Telegram linking through its deep link, and invitation links (`/accept-invite?token=`) that open the app: a signed-out person registers or signs in, then the invitation is accepted. The address is not filled in: the API does not tell whoever holds a link which address it was sent to. |
| MOB-10 | Creating, editing and deleting debts and contacts, paying, cancelling a payment and merging contacts work offline like transactions. Each create carries a client `id` (D114) and each edit `If-Match` (D115). A queued payment's wallet delta joins the balance estimate; a replay the API refuses is shown in the sync banner (D120). |
| MOB-11 | Mobile shows and edits an item's category, shows the count of other categories on a transaction and the matched portion under a category filter (TXN-24 to TXN-27). Item writes queue offline like every other write. |

### 6.19 Push notifications (PUSH)

Added by D116. Specified in [features/mobile.md](features/mobile.md#push).

| ID | Requirement |
|---|---|
| PUSH-1 | The app registers its FCM token after sign-in and removes it on sign-out. A token FCM reports invalid is soft-deleted. |
| PUSH-2 | A receipt queued for later reading, or an import job, that ends (done or failed) pushes to the person who started it. |
| PUSH-3 | A budget whose month's spending first reaches 80%, and then 100%, of its limit pushes once per threshold per month to every member with a registered device. A transaction that jumps past both sends only the 100% push. |
| PUSH-4 | An invitation to a workspace pushes to the invited address when it belongs to an account with a registered device. The email is sent either way. |
| PUSH-5 | A push is sent after the transaction that caused it commits and never delays or fails it. A push carries a title, a body and the screen to open; never an amount the API did not format, a token or file contents. |
| PUSH-6 | Each phone can switch off receipts and imports, budget alerts and invitations separately. Everything is on until then. |
| PUSH-7 | A daily reminder to record transactions shows on the phone while someone is signed in, on by default at 19:00 on the phone's clock. It can be switched off and its time changed. |

### 6.20 Debts (DEBT)

Added by D120 and D121, from the old app's debts page. Specified in [features/debts.md](features/debts.md).

| ID | Requirement |
|---|---|
| DEBT-1 | A debt is money owed between the person and one contact: `payable` when they owe it, `receivable` when it is owed to them. It carries an amount, a currency (the workspace currency by default), a description and a due date (a `date`). Admins and owners write; every member reads. |
| DEBT-2 | A debt keeps a remaining amount, and its status is derived from it: `unpaid`, `partial` or `paid`. An edit may change the contact, amount, description and due date. An amount below what is already paid is refused (`AMOUNT_BELOW_PAID`). Type and currency are fixed once a live payment exists. |
| DEBT-3 | Deleting a debt with a live payment is refused (`DEBT_HAS_PAYMENTS`). |
| DEBT-4 | A payment is above zero and at most the remaining amount. With a wallet it writes one transaction: `expense` for a payable, `income` for a receivable, no category, on the payment's date. Without a wallet it writes none. Wallet rows are locked first, then debt rows, each in ascending id order (D13). |
| DEBT-5 | A payment through a wallet in another currency is a foreign-currency entry (TXN-20): the payment amount and the debt's currency are the transaction's `original_amount` and `original_currency_code`, and the rate prefills and stays editable (D39). The remaining amount drops in the debt's currency. |
| DEBT-6 | Bulk pay writes one payment and one transaction per debt, all or nothing. With a wallet, every debt must be in the wallet's currency (`BULK_PAY_CURRENCY_MISMATCH`). |
| DEBT-7 | Cancelling a payment soft-deletes it and its transaction, reverses the balance, and restores the remaining amount and status. |
| DEBT-8 | Deleting a payment's transaction by any route cancels the payment. Its amount, wallet, type, destination wallet, original amount and currency, and rate are locked (`PAYMENT_TRANSACTION_LOCKED`); items, name, description, category, date and attachments stay editable, because line items move no money (TXN-12). |
| DEBT-9 | A debt can be made from a transaction (`origin` = `from_transaction`). Deleting that transaction clears the link and leaves the debt as it is. |
| DEBT-10 | Split bill divides an expense equally between the person and 1 to 20 contacts and records a `receivable` per contact. Each share is floored to the currency's minor unit and the remainder stays with the person. Contacts are matched by name, case-insensitively, or created. The source is a live expense or a new one written in the same transaction. It is reached through chat, MCP and the API only, as in the old app. |
| DEBT-11 | The `/debts` page is the old one: four cards (owed to you, you owe, net position, overdue), the filter bar with Status and Type facets, the table with bulk selection, the form, detail, payment and bulk pay sheets, and the two empty states. Filters, sort and page live in the URL. Overdue means a due date before the person's local date. |
| DEBT-12 | The transaction detail lists the debts and payments tied to the transaction and offers Create debt with the transaction as its source. |
| DEBT-13 | The overview shows the old Debt balance card, the net position from the debts summary with the open count in its footer, and its prompt chip. Every figure on it comes from the API (D27). |
| DEBT-14 | Chat has `get_outstanding_debts`, `create_debt`, `pay_debt`, `update_debt`, `delete_debt` and `split_bill`, both behind a confirming turn (D122). A contact named in a tool call is matched or created. The tool amount cap applies to the wallet amount of a payment. |
| DEBT-15 | MCP has the six chat tools plus `list_contacts`, `create_contact`, `update_contact`, `delete_contact` and `merge_contacts`. Deletes, merges and `split_bill` need `confirmed` (D122). |
| DEBT-16 | The mobile app has the debts and contacts screens of the old Flutter app. |

### 6.21 Contacts (CON)

Added by D120. Specified in [features/debts.md](features/debts.md#the-contacts-page).

| ID | Requirement |
|---|---|
| CON-1 | A contact has a name (required), an email, a phone and a note. Admins and owners write; every member reads. |
| CON-2 | The `/contacts` page has four cards (total, added this month, with email, with phone), the table, the form sheet, and a detail sheet that lists the contact's debts. |
| CON-3 | Deleting a contact with any live debt, paid or not, is refused (`CONTACT_HAS_DEBTS`). |
| CON-4 | Merging contact A into contact B moves A's live debts to B and soft-deletes A, in one database transaction with its audit rows. |

### 6.22 Operator console (CSL)

Added by D124, D125 and D126. Specified in [features/console.md](features/console.md).

| ID | Requirement |
|---|---|
| CSL-1 | The console is served on its own host, `console.oewang.com`, behind Cloudflare Access. That host serves only the console and its sign-in; `/console` answers 404 on every other host. |
| CSL-2 | An operator is a user with a console role. Roles are edited in the console; each holds a set of permissions from a fixed list. Every console route checks one permission against the database on every request and answers `CONSOLE_FORBIDDEN` without it. Three roles are seeded: owner, support and viewer. |
| CSL-3 | Users: a list and a detail with email, name, sign-up date, status and workspaces with roles. |
| CSL-4 | Workspaces: a list and a detail with name, status, members and roles, wallet and transaction counts, storage and tokens this month, and last activity. |
| CSL-5 | An operator with `console.workspaces.suspend` suspends and unsuspends a workspace. A suspended workspace refuses every channel with `WORKSPACE_SUSPENDED`; its data is untouched. |
| CSL-6 | An operator with `console.workspaces.restore` restores a soft-deleted workspace. |
| CSL-7 | An operator with `console.users.disable` disables and enables a user. A disabled user cannot sign in (`USER_DISABLED`) and their sessions and Telegram links end. Nobody disables themselves or another operator. |
| CSL-8 | Feedback: every workspace's feedback with its sender, and an open or done status with an internal note. |
| CSL-9 | Usage: input and output tokens by workspace, model, feature and month. Tokens only, no money. |
| CSL-10 | Health: failed receipt jobs, sign-ups per week and AI calls per day, from the database, with links to Sentry and Coolify. |
| CSL-11 | Operators: an operator with `console.operators.manage` grants a role to a registered user or revokes it. Nobody changes their own role, the last owner stays, and a role is granted only when its permissions are all held by the granter. |
| CSL-12 | Roles: an operator with `console.roles.manage` creates, edits and deletes roles. System roles are read-only, a role in use is not deleted (`CONSOLE_ROLE_IN_USE`), and no one adds a permission they do not hold. |
| CSL-13 | Operators never see an amount, a balance, a note or the text of a transaction, and cannot sign in as a user. |
| CSL-14 | Every console write records the operator, the action, the entity and the before and after in `operator_audit`, in the same database transaction. |

### 6.23 Plans (PLN)

Added by D128. Specified in [features/plans.md](features/plans.md).

| ID | Requirement |
|---|---|
| PLN-1 | A plan has a name, a monthly token limit, a storage limit, either of which may be unlimited, and a set of features from a fixed list in code. An operator with `console.plans.manage` creates, edits and deletes plans in the console. |
| PLN-2 | Every workspace holds exactly one plan. The system plan, Free, is held by every workspace given no other, new ones included, and cannot be deleted. A plan a workspace holds is not deleted (`PLAN_IN_USE`). |
| PLN-3 | An operator with `console.plans.manage` assigns a plan to a workspace in the console. It applies from the workspace's next request. |
| PLN-4 | Tokens: at or past the plan's monthly limit, input plus output over the calendar month in UTC, a model call is refused with `QUOTA_TOKENS_EXCEEDED` before the AI service is asked. A turn already running finishes. |
| PLN-5 | Storage: an upload that would take the stored bytes past the plan's limit is refused with `QUOTA_STORAGE_EXCEEDED`. Files already stored are never touched. |
| PLN-6 | Features: a feature the plan does not include is refused at its entry point with `FEATURE_NOT_IN_PLAN`. Data it already made stays readable. |
| PLN-7 | The app shows the workspace's plan, its limits and usage against them, and names the limit or the feature when it refuses. |
| PLN-8 | Only an operator assigns a plan. There is no payment and no self-serve upgrade. |

## 7. Success metrics

| Metric | Target |
|---|---|
| Time to first recorded transaction, from a cold start, without documentation | Under 2 minutes |
| Transaction list, page 1, against a 10,000 row workspace | Under 100 ms server-side |
| Chat first token | Under 2 seconds |
| "Add a 50,000 lunch expense from my BCA wallet" | Correct transaction and balance on the first turn |
| Receipt parsing: total and date correct | At least 8 of 10 test receipts |
| Total line count across the three apps, against the old app and API combined | Under 40 percent |
| CI run time | Under 5 minutes |
| Requirements with a passing test or a browser-verified story | 100 percent |

## 8. Milestones

Detailed stories are in [backlog.md](backlog.md).

| Milestone | Stories | Outcome |
|---|---|---|
| **M0. Foundation** | US-001 to US-006 | Three apps build, schema migrates, OWE1 works across all three languages, the app shell renders. |
| **M1. Accounts** | US-007 to US-010, including US-008b and US-010b | Register, log in with rotating sessions, reset a forgotten password, manage a workspace and its members. |
| **M2. Ledger** | US-011 to US-022, including US-013b and US-018b | A usable multicurrency transaction tracker with no AI in it. First demo. |
| **M3. Files** | US-023 to US-025 | Chunked encrypted uploads, attachments, line items. |
| **M4. Assistant** | US-026 to US-032, including US-031b | Streaming chat that reads and writes the ledger. Second demo. |
| **M5. Capture** | US-033 to US-035, including US-033b | Receipt OCR and statement import. |
| **M6. Hardening** | US-036 to US-039 | Limits, headers, the injection corpus, test suite, CI, docs. |
| **M7. Telegram** | US-040 to US-042 | The Apps page, a linked Telegram chat, receipts saved from a photo, and the assistant in the chat. |
| **M8. Overview and the analysis canvas** | US-043 to US-046 | The overview front page, the analysis canvases in chat, and the chat restyle. |
| **M9. Vault and usage** | US-047 to US-050 | The vault page and its file sheet, thumbnails, tiles and the picker on transactions, and a usage page for tokens and storage. |
| **M10. Workspaces and account** | US-051 to US-052 | The workspace switcher, a workspaces page and an account area outside the app shell: profile and photo, password and sessions. |

M2 is the first milestone worth demoing, and it de-risks the stack choice before any LLM work starts.

## 9. Risks

| Risk | Mitigation |
|---|---|
| Server-sent events buffer or stall across two proxy hops (SvelteKit, then Rust, then Python) | Disable response buffering at every hop; an integration test asserts first-token latency under 2 seconds. |
| Decimal handling diverges across Rust, Python and JavaScript | Strings on the wire; `rust_decimal` in Rust, `Decimal` in Python, never a JavaScript `number` (D12). |
| The UI port drifts from the old design | Every UI story names its reference file, and browser verification is in the acceptance criteria. |
| The tool loop performs a wrong write | Schema validation and role gates in Rust, a confirmation turn before deletes, an audit log row on every write. |
| The AI service becomes a second home for business rules | It is never given a `DATABASE_URL` (D3). |
| Scope creeps back toward the old app | Section 2 is the contract. Anything listed there needs a new PRD. |
| Payload encryption is implemented three times, in three languages, and the implementations drift | Shared test vectors that all three sides run, plus an integration test driving the Node and Python clients against a live Rust API ([implementation map](api/encryption.md#implementation-map)). |
| Encryption slows the chat stream past the 2 second first-token target | The latency test runs with encryption on, not off. Per-event sealing is measured, not assumed ([efficiency](api/encryption.md#efficiency)). |
| A prompt injection in a receipt causes a write the user did not ask for | Extraction runs with no tools (D24), blast-radius caps hold in the API (D25), and an injection corpus runs in CI ([AI safety](security/ai-safety.md#testing)). |
| Serving file bytes through the API becomes a bandwidth problem | Accepted at this scale and stated in D23. Revisit with a decision record, not a quiet change. |
| Svelte 5 and SvelteKit idioms are new to the team | [Svelte best practices](best-practices/svelte-app.md) is written before M2, and reviewed at M2. |

## 10. Open questions

Three, all of them the owner's to answer. Each is a trade-off rather than a
gap in the build, and each is recorded where the work stopped rather than
quietly dropped.

| # | Question | What is known |
|---|---|---|
| Q12 | The first token of a chat turn arrives in about 2.4 seconds, against a 2 second target. Accept it, or change the model? | Measured with encryption on, which is not the cost: the gateway's `free-main` injects roughly 3.6k tokens of its own system prompt ahead of ours and routes to a varying upstream. A faster or dedicated model behind `AI_BASE_URL` is a configuration change (D67), not code. With the tool loop in place a first turn that calls a tool takes far longer again, which is expected and is not what the target measures. |
| Q13 | XLSX in the import wizard. | Not built, deliberately and twice over. The only npm build of SheetJS carries a known prototype-pollution advisory, and it would run in the browser, in the same context as the session. CSV, semicolon and tab files are parsed today. Taking the dependency is a decision, not a default. |
| Q14 | CI does not finish in five minutes on a cold cache. | Estimated 4 to 6 minutes warm, 10 to 14 cold, dominated by the Rust job, which compiles the workspace three times over (the sqlx cache check, clippy, the tests). A larger runner for that job alone is the one lever that costs no coverage. Dropping `--all-targets` from clippy would be cheapest and was rejected: it stops linting the test code. |

Resolved, all on 2026-11-02:

| # | Question | Answer |
|---|---|---|
| Q1 | Multicurrency: expose it, or leave the columns dormant? | Expose it. A wallet carries its own currency, defaulting to the workspace currency, and its balance is denominated in it. A transaction may also be entered in a third currency, converted at entry, with the original kept so the list can show both. `base_amount` is stored per row so reports stay a plain sum (D37, TXN-18 to TXN-21). Rates prefill from an API and stay editable (D39). |
| Q2 | Keep the old 7 day static session? | No. 15 minute access token plus a 30 day refresh token, rotated on every use, with family revocation on reuse (D38). |
| Q3 | Is password reset needed for the first release? | Yes, in M1. Single-use emailed token, 1 hour expiry, through Resend (D40, AUTH-10). |
| Q5 | Statement import: images and PDFs, or images only? | Both. A PDF with a text layer is parsed deterministically first; vision is the fallback (D42). |
| Q6 | Deployment target? | Coolify on the existing Hostinger VPS, files in Cloudflare R2 (D41). |
| Q7 | Is there real data in the old app to migrate? | No. The database starts empty, D16 stands. No migration story. |
| Q4 | Audit rows are written but nothing reads them. Ship a UI? | Yes, as a per-transaction history in the detail sheet, not a workspace-wide activity page (D46, OPS-8). |
| Q9 | Can a write fail because the exchange rate source is down? | No. The rate resolves same, then request, then live, then cache, then `FX_RATE_UNAVAILABLE` only when no cached rate has ever existed. A stale rate is stored with its provenance and marked in the UI (D43, TXN-22). |
| Q10 | Which exchange rate source? | exchangerate.host, free and keyless, pulled daily into the cache (D44). Since replaced by APILayer's Exchange Rate API, one keyed call a day (D96). |
| Q11 | What happens when an imported row's currency differs from the wallet's? | Each row converts with the rate for its own date. A row with no rate is skipped and reported (D45, TXN-23). |
| Q8 | Should the browser-to-web-app hop also be encrypted, accepting that data fetching must move out of SSR loads into client-side calls? | No. TLS alone on that hop, SSR stays (D26, answered 2026-11-02). The two service hops are encrypted. The accepted gap is stated in [which hops are protected](api/encryption.md#which-hops-are-protected). |

## Related docs

- [Docs index](README.md)
- [Architecture](architecture.md) and the [decision log](architecture.md#decision-log)
- [Data model](data-model.md)
- [Backlog](backlog.md)
- [Legacy app](reference/legacy-app.md)
