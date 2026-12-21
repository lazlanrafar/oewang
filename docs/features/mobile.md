# Feature: Mobile app

Status: v1 draft, 2026-11-23. Part of the [oewang docs](../README.md). Implements [PRD](../prd.md#618-mobile-mob) MOB-1 to MOB-9 and PUSH-1 to PUSH-5. Decisions: [D113 to D116, D136 to D139](../architecture.md#decision-log). Tracked as epic OEW-083.

The old Flutter app, ported to `apps/native` and moved onto the new API. Screens the old app had keep their look; the data layer underneath is new.

## Update this doc when

- Adding, removing or restyling a screen, or changing which API route it reads.
- Changing what can be written offline, how the queue replays, or how a conflict is shown.
- Changing a push trigger, its text, or the screen it opens.
- Changing how the app is configured, built, checked or released.

## Shape

```
apps/native/lib/
  config/          env (dart-define), dependency wiring (Riverpod providers)
  core/            Result, Command, router (go_router), theme tokens, money formatting
  data/
    dto/           wire shapes, decimal strings kept as strings
    repositories/  abstract interfaces
    repositories_remote/   one per resource, over ApiClient
    repositories_fake/     in-memory, for widget tests
    repositories_offline/  transactions, wallets, categories: cache reads, queued writes; wallet groups: cache reads (MOB-6)
    services/api/  ApiClient (Dio), auth interceptor, owe1/ (handshake, envelope)
    services/db/   drift: cached rows and the write queue (MOB-6)
    services/sync/ queue replay and conflict handling (MOB-6, MOB-7)
  domain/models/   what screens use
  components/      atoms, molecules, organisms (screen + view model), layouts
```

This is the old app's structure (MVVM, repository with a fake per interface, Riverpod, go_router), kept so a ported screen moves over with its view model.

Icons come from `CupertinoIcons` only, never Material `Icons` ([D136](../architecture.md#decision-log)). A ported screen keeps the old app's layout and colours but swaps its icons.

The transaction form takes its layout, type sizes and edit behaviour from Money Manager, not the old app ([D137](../architecture.md#decision-log)): an opened transaction shows Delete until a field changes, then Save.
Its input panels (keypad, calendar, category and account grids) copy Money Manager's exactly, colours included in light mode ([D138](../architecture.md#decision-log)). The system keyboard keeps its own look, with no panel header on top; a panel giving way to the keyboard stays up until the keyboard has covered it, so the form does not jump.
A grouped list (Trans. days, the currency picker's letters, the account groups on Accounts, Include in totals and the account list) is `StickySectionList`: each section's header stays pinned at the top while its rows scroll under it. `SectionHeader` is the default header, a small grey label on the panel shade.
Every screen uses the same cool greys in light mode: muted, card and accent are Money Manager's `#F7F6FA` and lines are `#E6E6E6`, in place of the web's warm greys. Dark mode is unchanged.
Filling it in behaves as Money Manager's does: the active field's coral underline, Note after the account, the keypad's typed expression in the Amount field ([D139](../architecture.md#decision-log)). The account and debt forms step through the same way: a new account opens on Group, then Name, then Amount; a new debt on Contact, then Amount, then Notes. Each step opens the next field only while it is empty, and Save sits in the form under the fields rather than above the keyboard. A new account takes any currency from the currency picker; an existing account's currency is shown only, since it locks once the account has transactions (WAL-6).

A component owns its look, as on the web: a screen passes data, a documented variant and at most its placement. Colours are named in `core/theme` (`OewangPalette` for what flips with the mode, `OewangColors` for what does not) and sizes on the `OewangFonts` scale (`micro` 10 to `displayLarge` 26); a screen writes neither a hex value nor a number for a font size. The shared pieces in `components/molecules`:

| Molecule | Used for |
|---|---|
| `TabHeader` | The bottom-tab roots (Trans., Accounts, Debts, Settings): 48pt, title centred, 17pt w500, icon actions either side |
| `PageAppBar` | Every sub-screen, Search included: back label and centred title, 17pt w500 |
| `OewangSegmentedTabs` | Every segmented control (Stats, transaction type, debt type, feedback type): card track, 2px inset, 32pt segments in a 44pt tap row |
| `MonthPickerBar` | The `< period >` bar on Trans. and Stats; the caller formats the label |
| `ListRow` | Plain list rows and action-sheet entries; `dense` and `destructive` variants |
| `EmptyState` | A list with no rows: one muted line, optional title and action |

Rows that copy a ported screen's own layout (transaction rows, the calendar, the summary cards) stay private to their screen.

## Configuration

Set at build time with `--dart-define-from-file=env/<name>.json`, never from a bundled `.env` asset:

| Key | Meaning |
|---|---|
| `API_URL` | `https://api.oewang.com` in release, `http://10.0.2.2:3002` (Android emulator) or `http://localhost:3002` (iOS simulator) in dev |
| `OWE1_SIGNING_KEYS` | The API's pinned Ed25519 public keys, `kid:base64,...`, same format as the web app's `CRYPTO_SIGNING_PUBLIC_KEYS` |
| `APP_URL` | `https://app.oewang.com`, for links that open the web app (invitations). The legal pages are on the marketing site, `oewang.com/policy` and `oewang.com/terms`, fixed in `lib/core/constants/legal_links.dart` |
| `SENTRY_DSN` | Empty disables Sentry |
| `PASSKEYS_ANDROID` | `true` shows the passkey buttons on Android. Absent or `false` (the default) hides them. Set it in `env/prod.json` only once `ANDROID_CERT_SHA256` holds the release signing key (D119, [Deployment, Mobile](../deployment.md#mobile)) |

`apps/native/env/dev.json` is committed for the local stack (iOS simulator on `localhost:3002`), and `apps/native/env/dev-android.json` is the same file for the Android emulator, which reaches the host at `10.0.2.2`. Their key is the one the local API generated on first start, so on another machine replace it in both with what `GET http://localhost:3002/.well-known/oewang-keys` answers.

Plain HTTP to the local stack is allowed in debug builds only: `android/app/src/debug/` holds a network security config that permits cleartext to `10.0.2.2` and `localhost`, so a release build keeps Android's HTTPS-only default. Dart's own `HttpClient` does not consult that policy (the API calls worked without it); it covers anything going through the platform's network stack. `apps/native/env/prod.json` is committed too and is what the store builds use; the release workflow checks it against production ([Deployment, Mobile](../deployment.md#mobile)). Other environments' files are gitignored and made where the app is built.

Public keys are not secrets. The FCM config files (`google-services.json`, `GoogleService-Info.plist`) are committed as the old app did; they identify the Firebase project and grant nothing. Both must come from the project `oewang`, the one `FCM_SERVICE_ACCOUNT_JSON` belongs to: a phone registered with another project gets no push and no error says so (`test/unit/firebase_config_test.dart`).

## Transport (D113)

- Every request after the handshake is OWE1, sealed and opened by a Dio interceptor (`lib/data/services/api/owe1/`), checked against `owe1-vectors.json` by `test/unit/owe1_vectors_test.dart`. The query string travels only in `X-Owe-Query`. The handshake's `server_time` sets the clock offset every timestamp uses, since a phone's clock is the user's to set. `CRYPTO_SESSION_UNKNOWN` and `CRYPTO_CLOCK_SKEW` run one new handshake and retry once. An unsealed answer other than a marked transport error is refused.
- `Authorization: Bearer <access>`; on `401 UNAUTHENTICATED` the auth interceptor calls `/v1/auth/refresh` once with the stored refresh token, stores the rotated pair, and retries. Concurrent 401s share that one refresh, because reusing a rotated refresh token revokes the family (AUTH-9). A refresh the API refuses (400, 401, 403) clears the tokens and signs out, keeping the write queue ([below](#offline-d114-d115)); no answer, a rate limit or a 5xx keeps them and surfaces the error.
- Money arrives and leaves as decimal strings and is held as `Decimal` (package `decimal`). A `double` amount is a bug.
- Nothing logs a token, a key, a decrypted body or file contents (OPS-3). The Dio log interceptor is off in release and prints method, path and status only in debug.
- `dio_error_mapper.dart` turns the API's refusals a person can act on into plain words instead of the developer message: `USER_DISABLED` and `WORKSPACE_SUSPENDED` (D127), and the plan's `QUOTA_TOKENS_EXCEEDED`, `QUOTA_STORAGE_EXCEEDED` and `FEATURE_NOT_IN_PLAN`, the last naming the feature from `details.feature` (D128, PLN-7). The same words come from `messageForCode` where a code arrives outside a response: a chat stream's `error` event shows them instead of "The answer did not finish".
- **Plan gating (D128, PLN-7).** `planFeaturesProvider` reads `plan.features` from `GET /v1/workspaces/current/usage`. A feature the plan is known to leave out is not offered: Chat shows the plan message in place of its prompt and disables the composer (`chat`), the Trans. tab's scan button goes (`receipt_scan`), the vault's upload button and the form's attach button go (`vault`), and Telegram's screen shows the plan message instead of Link (`telegram`; Unlink stays). When the features cannot be read (offline), nothing is hidden and the API's refusal speaks.

## Screen port map

| Old screen (`references/oewang-old/apps/native/lib/components/organisms/`) | Route(s) |
|---|---|
| `auth/auth_login_screen` | `POST /v1/auth/login`, `/v1/auth/passkey/sign-in/*` |
| `auth/auth_register_screen` | `POST /v1/auth/register` |
| `auth/auth_onboarding_screen` | `POST /v1/workspaces` (name and base currency, D109) |
| splash, `/sync` check | `GET /v1/auth/me`, `GET /v1/workspaces`, `POST /v1/auth/switch-workspace` |
| `transactions/*` daily, calendar, monthly, search | `GET /v1/transactions` |
| `transactions/transactions_summary_screen` | `GET /v1/transactions/summary`, `GET /v1/overview` |
| `transactions/transactions_form_screen` | `POST`, `PATCH`, `DELETE /v1/transactions[/{id}]`, `GET`, `POST`, `PUT /v1/transactions/{id}/items[/{item_id}]` |
| `stats/stats_screen` | `GET /v1/transactions/summary`, `GET /v1/overview` |
| `wallets/*` | `/v1/wallets*`, `/v1/wallet-groups*` |
| `categories/*` | `/v1/categories*` |
| `budgets/*` | `/v1/budgets*` |
| `settings/profile` | `/v1/auth/me`, `/v1/auth/me/avatar` |
| `settings/style` | `PUT /v1/auth/me/colors` |
| `settings/currency/settings_main_currency_screen` | `/v1/workspaces/current/currency/*` |
| `settings/workspace/*` | `GET /v1/workspaces`, `POST /v1/auth/switch-workspace`; the switcher's "New workspace" opens the onboarding form at `/settings/workspaces/new`: `POST /v1/workspaces`, then the switch, which registers the device for push there (MOB-3). A refusal (the owned-workspace limit) shows the API's message under the form |
| `settings/feedback` | `POST /v1/feedback` |
| new: delete account | `GET /v1/auth/me/deletion`, `POST /v1/auth/me/delete` |
| new: chat | `/v1/ai/sessions*`, `POST /v1/ai/chat/stream`, `POST /v1/feedback` (report an answer) |
| new: receipt scan | `POST /v1/ai/receipt/parse`, `POST /v1/receipts/pending` |
| new: vault (also the form's attachment tiles, now thumbnails) | `/v1/vault/files*` |
| new: Telegram | `/v1/integrations/telegram*` |
| `debts/*` (and its bottom tab, back to five) | `/v1/debts*` (DEBT-16, D120) |
| contacts (new screens from the web's `/contacts`; the old app picked contacts inside the debt form) | `/v1/contacts*` |

Dropped from the old app with their API: sub-currencies, Google and Apple sign-in (OAuth is a non-goal, so the email form shows without the old "Show other options" step), three locales (D15).

Settings is grouped by what a row acts on, most used first: Money (accounts, categories, budget), Tools (chat, vault, Telegram), Workspace (members, main currency), Your account (notifications, style, passkey), Support, then Log out. A row is named as the screen it opens, without "Setting". Delete Account sits apart at the very end and is the only red row (`ListRow(destructive: true)`): red means it cannot be undone, so Log out stays neutral.

Settings shows no placeholder rows: the old app's Repeat, Copy-Paste, Backup, Passcode, Alarm, Application Icon and Language rows, and the summary tab's Export to Excel card, only said "coming soon". They are gone rather than greyed out, because store review rejects features that do nothing (Apple guideline 2.1). One comes back with the screen that does its job.

What the transaction screens read, and where they differ from the old app:

- A month is loaded whole, every page of `GET /v1/transactions`, so the day, week and calendar groupings never stop at the first 100 rows as the old app did.
- The month's income and expense in the header and the Monthly tab come from `GET /v1/transactions/summary` (D27). Day, week and calendar subtotals add the rows' `base_amount` as `Decimal`, exactly, which is what the API sums too; the Summary tab's per-wallet expense card lists the summary's `by_wallet` expense rows (OEW-154), each in the wallet's own currency (`amount`), largest first. Offline it shows the last `by_wallet` the API gave for that month. `GET /v1/overview` is read by the stats port (M2), not by the transaction tabs.
- The old app's only delete was a swipe that one transaction setting turned on, and that setting went with its API. Deleting is in the edit form's app bar now, behind the same confirm dialog.
- Settings → Transactions (OEW-153) sets the week start day (Sunday or Monday: the calendar's first column, the Monthly tab's week buckets and the Stats week), the start tab (read when the app opens, so it shows on the next launch) and the swipe action (change the month, or delete a row behind the confirm dialog, writers only). The API has no resource for these, so they are kept on the phone (`PreferencesService`) and do not follow the person to another device. The month always starts on the 1st: every month total comes from the API by calendar month (D27), and a custom month start would need the API to sum by that window, so the screen shows it fixed rather than offering a choice the totals would not follow.
- A member (the read-only role) sees no add button, opens no row for editing and gets no delete (MOB-5).
- A row whose items span other categories reads its own category followed by "+N", from the API's `other_category_count` (TXN-26); the count is never worked out on the device. When a row carries `matched_amount`, the matched portion sits under the whole amount, muted (TXN-25). No screen sends a `category_id` filter yet, so that second line does not appear today.
- An opened transaction lists its line items under the description: name, category and amount, from `GET /v1/transactions/{id}/items` (MOB-11). A writer taps an item to move it to another category with the form's category panel (the transaction's type's categories), whose first cell, "No category", clears the item's own so it reads as the transaction's; the change is a `PUT` of the whole item as cached, so nothing else on it moves. The row's "+N" is reread from the API after the change, never counted here (D27). A viewer's tap on a row opens the same list read-only in a sheet, since a viewer opens no form (MOB-5). A writer adds an item from "Add item" under the list: a name, then an amount in the transaction's currency, kept as typed and refused when it holds a comma rather than guessed at (D12). It is created without a category and carries a client `id`, so it queues offline like any other create (D114). Deleting an item and editing anything but its category stay on the web.

What the other screens read, and where they differ from the old app:

| Screen | Reads | Differs |
|---|---|---|
| `settings/members` (new) | `GET`, `PATCH`, `DELETE /v1/workspaces/current/members[/{user_id}]`, `POST /v1/workspaces/current/invites` | An owner or admin invites by email with a role (Invite in the header), and taps a member to change the role or remove them behind a confirm. Every other role reads the list. The app only hides the controls: the API refuses what the role may not do (`LAST_OWNER`, an admin acting on an owner) and its message is shown. Pending invites and revoking them stay on the web |
| `stats` (Stats, Budget tabs) | `GET /v1/overview` for the period, `GET /v1/budgets?month=` | Category totals and shares are the API's: the top six and one "Other" row, where the old list had every category. The Budget tab's remaining, percent and bar come from the budgets answer |
| `stats` (Note tab) | `GET /v1/transactions/summary` `by_note` for the period | Counts and totals per note come from the API (OEW-154), in its order (count, then total); no row cap. Offline it shows the last answer for that period |
| `budgets/*` | `/v1/budgets*` | Totals, remaining and percent are the API's, past 100% when over |
| `wallets/*` | `/v1/wallets*`, `/v1/wallet-groups*` | The form's amount is the balance to reach: a change posts it to `/v1/wallets/{id}/adjust`, never a column write, and needs a connection (the wallet itself still saves offline). Assets, Liabilities, Total and the group subtotals on the Accounts tab and the include-in-totals screen are `GET /v1/wallets/totals` (D117): the API converts a foreign wallet at today's rate and the app adds nothing. A foreign wallet's row still shows its own balance in its own currency. When the API left wallets out for want of a rate, a line under the figures says "N left out, no rate", as the web's card does. Group subtotals count only wallets flagged for totals, so an unticked wallet no longer moves its group's figure on the Accounts tab either; the include-in-totals screen's figures catch up once a tick is saved, not as it is tapped. "Include in totals" writes `is_included_in_totals` on each tick and now lists ungrouped wallets. Group and category order is one `sort_order` PATCH per row; wallet order has no screen. The "Card expenses display config" row is gone: it was never saved and the API has no such setting |
| `settings/currency/settings_main_currency_screen` | `/v1/workspaces/current`, `.../currency/preview`, `.../currency/convert` | Owner only. A plain change while no transaction exists; after that, a conversion at a rate the owner confirms. The unit-position and decimal-point rows are gone (never saved) |
| `settings/style` | `PUT /v1/auth/me/colors` | Holds the old income-expense colour choice too, now saved on the user. Blue/red is stored as the default (null); red/blue as `#f87171`/`#60a5fa`. A custom web colour reads as the default |
| `settings/profile` | `/v1/auth/me`, `/v1/auth/me/avatar` | The photo is fetched as bytes, keyed by its version id |
| `settings/feedback` | `POST /v1/feedback` | No screenshot: the route takes none |
| `debts/*` | `/v1/debts*`, `/v1/contacts*`, `GET /v1/settings/rates` for the payment rate | The summary cells are `GET /v1/debts/summary` (D27), not a sum on the device, with "N left out, no rate" under them as the Accounts tab says it; offline they show the last answer. A row's actions add Payments (cancel a payment, DEBT-7). The payment screen adds a date and, when the wallet's currency differs from the debt's, a rate prefilled from the daily rates and editable (DEBT-5). A new debt is in the workspace currency: the app has no foreign-currency entry yet. The contact stays fixed on edit, as in the old app. "Import from phone" is gone: it needed the contacts permission and plugin for little use |
| contacts (new) | `/v1/contacts*` | Reached from the Debt tab's header. Search, add, edit, merge into another contact (CON-4), delete (`CONTACT_HAS_DEBTS` is shown as the API's message, CON-3) |

Delete Account (`/settings/delete-account`, `settings/delete_account/`) is in-app account deletion, which both stores require. Every role reaches it, because it acts on the user rather than a workspace, and its two routes take a token with or without a workspace.

- The screen says what goes: the profile, personal data and every workspace only the user is in, for good. `GET /v1/auth/me/deletion` lists the owned workspaces other people still use. Each gets the app's picker with "Delete workspace" or "Hand over to <member>".
- The danger button wakes only when every listed workspace has a choice and the field reads exactly `DELETE`; there is no password step. It sends `POST /v1/auth/me/delete` with `confirm` and one `{ id, action, to_user_id? }` per workspace.
- `WORKSPACE_DECISION_REQUIRED`, `INVALID_TRANSFER_TARGET` and `NOT_FOUND` mean the list moved underneath: the screen says so, loads the list again and keeps only the choices that still name a current member. Other codes show the API's message.
- On success every token of the user is already dead, so `SessionController.accountDeleted` forgets the tokens and wipes the offline store, queue included, without calling the API: no unsent-changes prompt, no logout or device-token request. The router lands on the login screen, which shows "Your account was deleted."

## Chat, receipt scan and vault (MOB-8)

Adapted from the web app's screens with the old app's components and tokens.

- **Entry points.** The More tab has an "Assistant" section with Chat and Vault, open to every role. Scan a receipt is a small button above the Trans. tab's add button, shown to writers only (the upload and the read are admin+). The Trans. header's right slot stays reserved for the sync status.
- **Chat.** `/chat` lists sessions (newest first; long press to rename or delete, delete behind a confirm; a member gets no long press, since both need write access, MOB-5), `/chat/new` makes the session on the first message, `/chat/:id` opens one. `ApiClient.stream` posts the turn and opens each event under `OWE1|sse|session|request|seq` (`owe1/owe1_stream.dart`); a dropped, reordered or unsealed event ends the turn as failed. A stream that closes without `done` or `error` is also a failure. Stop cancels the subscription, which drops the connection (CHAT-9). Tool calls render as the web's one line ("Used N tools" when several); a `delete_transaction` refused with `CONFIRMATION_REQUIRED` (D20) is a failed call, and the assistant's question is answered in the next message.
- **Report an answer.** Each stored assistant answer has a flag button (Google Play's generative AI policy). It opens `chat/chat_report_sheet.dart`: a reason (Offensive, Harmful, Wrong, Other) and an optional note, sent through the feedback repository as `POST /v1/feedback` with type `report`. The message holds the reason, the chat session id, the message id and the note; never the answer text. Any role can report, viewers included, because it writes nothing to the workspace. The message id is the one the API writes into `done`, so a stopped or failed answer has no flag until the session is opened again.
- **Analyses.** An `artifact` (spending, income, burn rate, budget) is drawn inline under its answer instead of in a side canvas, which a phone has no room for, with hatch bars (D93, `molecules/hatch_bar.dart`). Figures are the API's decimals; bar lengths read a double for geometry only (D89).
- **Saved transactions (OEW-135, OEW-140).** The `transaction` artifacts of one reply draw as one `chat/chat_transaction_table.dart`, as on the web ([chat](chat.md#saved-transaction-cards)): "Saved N transactions", a row per card (name, "· N items", category, wallet, date, amount), each row's items under the rows, and "This month" from the last card. Every figure is the card's formatted string (D27). A writer on a finished reply taps the category to change it (`POST /v1/transactions/bulk-update`, as the web's cell), the wallet (the row read and saved back through the edit form's `PATCH`; not on a transfer), an item's category (`PUT …/items/{id}` through the items repository), and the trash for delete behind a confirm. Category and item changes need a connection; wallet and delete queue offline like the form's. Afterwards the conversation is read again, since the API re-reads each card. A viewer sees the table without controls.
- **Markdown (OEW-150).** Answers render through `flutter_markdown_plus` (pure Dart, so no privacy manifest entry): lists, bold, headings and tables. Every link and image is reduced to its label before rendering (`displayText`), no link gets a tap handler and the image builder draws the alt text, so model output can neither open a URL nor make the phone fetch one ([output handling](../security/ai-safety.md#output-handling)). Flutter has no HTML engine, so raw HTML in an answer is shown as text.
- **Attachments (OEW-150, OEW-156).** A writer whose plan has `vault` and `receipt_scan` (the web composer's gate) gets a paperclip in the composer: camera or gallery, re-encoded as the receipt scan does, or a PDF through `file_picker`, uploaded through the vault, shown as chips above the field. Words with files send the ids in the turn's `attachment_ids`. Files with no words start no turn: `POST /v1/ai/sessions/{id}/files` stores them, and each is queued with `POST /v1/receipts/pending` (`session_id`, `immediate`), as on the web. While a job runs the chat asks `GET /v1/receipts/jobs?files=` every 2 s and shows the web's line (reading, or queued behind a busy reader); a saved job reloads the conversation, where the reader posted its table, a failed one shows its reason, and either is marked told with `POST /v1/receipts/notices/seen`. The asking stops when no job runs or the chat closes. A job started before the chat was opened again is not watched: the phone's messages carry file names, not ids.
- **Suggestions (OEW-150).** An empty conversation offers the web's three questions; a tap sends one.
- **Not yet on mobile:** tappable entity links (an entity link reads as its label), the receipt status line and polling under a files-only message. An item's category on a saved card cannot be cleared back to "No category" from the phone.
- **Receipt scan.** Camera or gallery through `image_picker`, re-encoded as JPEG at 2000 px and quality 85 (well under the 10 MB vault limit), uploaded in chunks, then `POST /v1/ai/receipt/parse` with the file id. A draft opens the transaction form prefilled (merchant as the name, date, total, the image attached); `RECEIPT_UNREADABLE` or a draft with neither total nor date opens it with only the image (AI-3). `AI_UNAVAILABLE`, `EXTRACTION_NO_ANSWER` or a parse that runs out of time (the client's 30 s wait, or the API's own 30 s `408`) offers `POST /v1/receipts/pending`: the image is already in the vault, so a timeout is a reader that did not answer. The category is not preselected yet, unlike the web.
- **Vault.** `/vault`: search, type (images or PDFs) and sort on the server, 30 per page, tiles from `GET .../thumbnail`. A file opens in a sheet: image preview from the assembled chunks, metadata, "Open or share" through the system share sheet (`share_plus`), and for writers rename and delete, whose confirm says how many transactions lose the file (VLT-11). Tag editing and the linked transaction list stay web-only for now.

## Offline (D114, D115)

- Offline writes cover transactions, wallets, categories, debts, debt payments (pay and cancel), contacts, including merge (MOB-10, D120), and a line item's category and creation (MOB-11). Everything else needs a connection and says so.
- Each create gets a CUID2 on the device, used as the row's `id` locally and sent to the API (D114). A transaction made offline can name a wallet or category made offline.
- The queue is a drift table, replayed strictly in order, one request at a time. A create is safe to replay; a `200` for an existing id is success.
- A queued edit carries `If-Match` with the `updated_at` it was based on. `409 STALE` stops that entry and shows the conflict: discard (drop the entry, take `details.current`) or apply anyway (resend without `If-Match`). Later entries for other rows keep going.
- Any other `4xx` marks the entry failed with the API's message, shown in the sync banner; a `5xx` or a network error leaves it queued and retries with backoff.
- A wallet balance shown while entries are queued is the cached balance plus the queued deltas, marked as an estimate. After the queue drains the app refetches and shows the API's figure.

As built (`lib/data/services/{db,sync}`, `lib/data/repositories_offline/`):

- The store is two drift tables written in plain SQL, so there is no codegen step. `cached_rows` holds each row as the JSON the API sent, so `updated_at` goes back as `If-Match` byte for byte; `write_queue` holds kind, op, entity id, the request body, the cached row at queue time (`before_json`, what a discarded failure puts back and the old side of a balance delta), the base `updated_at`, status (`queued`, `sending`, `failed`, `conflict`), the API's message, `details.current` on a conflict, attempts and created_at. Both are keyed by workspace, so a workspace switch neither shows nor replays another workspace's rows. The switch also changes the bearer token, so a replay that is running stops before its next request and leaves the rest queued until that workspace is current again, and a direct write that sees the switch is refused unsent. Every queued request also names its workspace to the auth interceptor, which cancels it before it leaves when the stored token's `wid` is another workspace's, so a request caught between the token change and the workspace change stays queued as well.
- A write goes straight to the API when the device is online and nothing is queued or in conflict. Offline, behind a queue, or when that request gets no answer, it is queued and applied to the cache at once. A direct edit sends no `If-Match`, like the web; a queued one always does.
- When an entry lands, the edits queued behind it for the same row take the `updated_at` it answered as their base. A conflict holds back later entries for its row only. Discarding it does not rebase them, so each later edit is checked against the current row in turn rather than applied silently.
- `401` and `429` are retried like a `5xx`. A `404` on a delete counts as done. A refused entry stays in the banner until it is discarded; discarding puts back the row as it was before the change.
- Reads: wallets, wallet groups and categories refresh whole from the API when online and answer from the cache, so the account form can still pick a group offline. A whole month of transactions (what the month tabs read) refreshes every page on its first page and answers from the cache; other ranges read the API online and the cached months offline. The month summary falls back to the cached rows' `base_amount` and the last workspace currency seen; the Accounts tab's figures are the last `/v1/wallets/totals` answer kept in the cache, marked "Estimate, syncing" while a transaction or wallet write is queued (the queued deltas are flagged, not added), and it reloads after every transaction save, queued or sent. Offline with no answer ever kept, the tab says it has no connection. A row queued offline holds its own amount as `base_amount` until it syncs, and a queued transfer between two currencies estimates the receiving side with the sent amount.
- Pulling a data screen down refetches what it shows (Trans. tab views and their month totals, Stats, Accounts with its totals, Debts, Payments, Contacts, Budget setting, Categories, Vault, Members, Chats) through the shared `molecules/pull_to_refresh`. The same read rules apply, so offline the pull answers from the cache; a failed refetch shows the screen's own error.
- Replay runs on start, when connectivity returns, when the app comes back to the foreground, after a workspace change, and on a backoff timer (2 s doubling to 5 min) after a failed attempt. There is no background task.
- A member never queues: the write goes to the API, which refuses it, or the network error is shown.
- Signing out (log out or delete account) empties both tables, in every workspace, so the next person on the phone neither sees the cached rows nor replays the queue under their own token. The log-out dialog says how many unsent changes it will discard. A refresh the API refuses is not a choice the person made, so it empties only the cache and keeps the queue: the same user signing back in replays it. Each sign-in records the user id; a sign-in by another user, or with no user recorded, empties the queue first.
- Debts: a queued payment through a wallet adds its wallet delta to the balance estimate and lowers the cached debt's remaining amount; the cached status follows the API's rule (DEBT-2). A replay the API refuses (`PAYMENT_EXCEEDS_REMAINING` because the debt was paid on the web meanwhile, `DEBT_HAS_PAYMENTS`, `CONTACT_HAS_DEBTS`) is a failed entry like any other `4xx`. A queued split bill does not exist: split bill has no screen (DEBT-10).
- Line items are cached per transaction under the kind `transactions/{id}/items`, the request path as for payments. A queued item change replays as `PUT` without `If-Match`: the item routes have no version, so the last write wins.
- Not offline: wallet and category reorder, wallet group writes, a wallet's opening balance (`/adjust`), attachments.

## Push (D116)

| Event | Who | `route` |
|---|---|---|
| Queued receipt done | the person who queued it | `/transactions?detail={transaction_id}` |
| Queued receipt failed | the person who queued it | `/vault?file={vault_file_id}` |
| Statement import job done or failed | the person who started it | `/transactions` |
| Budget reaches 80%, then 100% | every member with a device | `/budgets?month=YYYY-MM` |
| Invitation | the invited account, if it exists | `/workspaces` |

The data payload is `{ "route": "/budgets?month=2026-11" }` and the like; the app maps it to a go_router location and opens the item it names ([in the app](#push-links-telegram-and-passkeys-in-the-app-push-1-mob-9)). Text is built and formatted by the API. The receipt and import routes are the web's own (the receipt notice opens `/transactions?detail=`, the vault opens `?file=`).

- A receipt sent from Telegram is answered in Telegram, where it was sent, and is not pushed.
- The invitation push opens the workspace list, not the accept-invite flow: the invitation token is a credential and a push is shown on a lock screen, so it never carries one. The email, sent either way, holds the link that accepts.
- A budget push goes to members' devices whatever workspace their app has open; the route names the month, not the workspace.
- Devices register through `POST /v1/device-tokens` and are removed through `DELETE /v1/device-tokens` ([endpoints](../api/endpoints.md#auth)). Both need a session with a workspace, because the change is audited in it; the app registers again after creating, joining or switching to one.
- Push is off when `FCM_SERVICE_ACCOUNT_JSON` is unset ([deployment](../deployment.md)).

## Checks

Flutter runs on the host, pinned by `apps/native/.fvmrc` (an exception to running everything in containers: iOS builds need Xcode).

```bash
cd apps/native
fvm flutter analyze
fvm flutter test
```

The end-to-end path against the running stack (sign in through `/sync`, sign up, create a workspace, create, edit and delete a transaction) is an integration test, with screenshots:

```bash
SCREENSHOT_DIR=/tmp/shots fvm flutter drive -d <simulator id> \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/transactions_flow_test.dart \
  --dart-define-from-file=env/dev.json
```

The M2 screens (accounts and their opening balance, groups, include in totals, categories, a budget and the expense that spends it, stats, profile name, colours, feedback, members, then the read-only role) are `integration_test/m2_screens_flow_test.dart`. It signs in as its own owner and viewer, passed as `--dart-define=M2_EMAIL=... M2_PASSWORD=... M2_VIEWER_EMAIL=... M2_VIEWER_PASSWORD=...`; add `M2_SIGNUP=true` and `M2_VIEWER_SIGNUP=true` on the first run only, since register is rate limited. Push permission is faked out there: the iOS prompt is a system alert that outlives the app and blanks simulator screenshots.

Push registration and taps (each item push opens a transaction, a vault file and a budget month it creates or names, PUSH-5), an invitation link opened signed in (wrong account) and signed out, Telegram's screen and the passkey button run the same way from `integration_test/m5_integrations_flow_test.dart` (PUSH-1, MOB-9). It replaces FCM with a fake (a simulator has no APNs token, and the notification permission dialog cannot be tapped from a test) and needs `--dart-define=M5_USERS=<stamp> --dart-define=M5_RUN=<stamp> --dart-define=M5_PASSWORD=<password>`: keep `M5_USERS` between runs, since registering is rate limited, and change `M5_RUN` every run. Each run makes a workspace the owner owns, and an account may own 10, so about nine runs fill an owner: then start a new `M5_USERS`.

The parity stories run from `integration_test/m6_parity_flow_test.dart`: a workspace from the switcher's "New workspace", a USD account in an IDR workspace and a transfer into it that asks what arrived, a transaction's line items recategorised, cleared and added online and then offline with the queue replayed, members invited, re-roled and removed while a viewer sees items and members read-only, the transaction settings across a relaunch (a new provider scope), and the Summary and Note figures against `GET /v1/transactions/summary`. It needs `--dart-define=M6_USERS=<stamp> --dart-define=M6_RUN=<stamp> --dart-define=M6_PASSWORD=<password>`, kept and renewed as for M5. Plan gates run against a feature set the test states, because assigning a plan needs an operator in the console; only the scan button is checked against the real plan. Screenshots are requested through `/tmp/oew-m6/req-<name>`, as M2 does.

The offline debt payment (US-073) runs from `integration_test/m7_debts_offline_flow_test.dart`: it signs up, makes a contact and a debt of 100,000 online, records a payment of 40,000 offline from the Debt tab, reconnects, and checks against the API that exactly one payment landed, 60,000 remains and the account moved by 40,000. Offline is made as in M3, and the M3 host script answers its screenshots.

The M4 path (receipt scan, then the vault, then a chat turn over the sealed stream, then a second chat for MOB-8 parity: the empty chat's suggestions, a Markdown answer, a PDF attached through the document picker, and a photo with no words that shows the reader's status and then the saved table) is `integration_test/m4_ai_flow_test.dart`. It replaces the photo and document pickers' platforms with ones that return fixture files, and needs the real AI service. Copy the fixtures out of `~/Documents` first: a simulator app that opens a file there blocks on macOS privacy and freezes.

```bash
mkdir -p /tmp/oew-fixtures && cp integration_test/fixtures/* /tmp/oew-fixtures/
fvm flutter drive -d <simulator id> \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/m4_ai_flow_test.dart \
  --dart-define-from-file=env/dev.json \
  --dart-define=FIXTURES=/tmp/oew-fixtures \
  --dart-define=M4_EMAIL=<email> --dart-define=M4_PASSWORD=<password>
```

Without `M4_EMAIL` it signs up a new account and prints the credentials. The receipt step accepts either outcome: the prefilled form, saved, or the queue offer when the reader does not answer; the run prints `M4_RECEIPT` with which one happened.

### On an Android emulator

The same flows run on an emulator (Pixel 8, API 36 image with Play services) against the local stack, with `env/dev-android.json` and `-d emulator-5554`. What differs from the simulator:

- **Host side.** An emulator's `/tmp` is not the Mac's, and its screen and keys are reached through adb. Pipe the run into `integration_test/android_host.sh`: it echoes the output, saves `adb exec-out screencap` to `$SHOTS/<name>.png` on each screenshot line (`M2SHOT`, `M3SHOT`, `M4_SHOT`, `M5MARK`) and presses the system back key on `BACKKEY`. M2 prints `M2SHOT` when it cannot write its request file. M1 uses the binding's own screenshots, which on Android need the surface swapped for an image once; the test does that.
- **Fixtures.** Push them where the app can read them: `adb shell mkdir -p /data/local/tmp/oew-fixtures && adb push integration_test/fixtures/* /data/local/tmp/oew-fixtures/`, then `--dart-define=FIXTURES=/data/local/tmp/oew-fixtures`. `flutter drive` uninstalls the app after each run, so nothing can be put in the app's own directories beforehand.
- **Passkeys.** M5 expects the passkey buttons exactly where the device offers them: on Android only in a `PASSKEYS_ANDROID=true` build (D119).
- **Back key.** `integration_test/android_back_flow_test.dart` presses the real back key (through the host script) over the add form's keypad panel, the form, a pushed settings screen, the workspace sheet, the log-out dialog, and two chat screens with the keyboard up. Each press closes only what is on top. It signs in as an existing owner: `--dart-define=BACK_EMAIL=... --dart-define=BACK_PASSWORD=...`. Back at a tab's root leaves the app, so that one is checked by hand.
- **Gboard.** Its "Try out your stylus" card can cover the screen after a pointer tap on a text field; `adb shell settings put secure stylus_handwriting_enabled 0` keeps it away from screenshots.

```bash
fvm flutter drive -d emulator-5554 \
  --driver=test_driver/integration_test.dart \
  --target=integration_test/m3_offline_flow_test.dart \
  --dart-define-from-file=env/dev-android.json \
  --dart-define=M3_EMAIL=<email> --dart-define=M3_PASSWORD=<password> \
  2>&1 | SHOTS=/tmp/oew-android/m3 integration_test/android_host.sh
```

`scripts/ci-local.sh` runs the analyzer and `flutter test` in its `native` stage; the device flows run by hand.

## Release

Version `2.0.0+10` in `pubspec.yaml`. Store builds come only from `.github/workflows/mobile-release.yml`, run by hand; its secrets, the build number rule and the owner's manual steps are in [Deployment, Mobile](../deployment.md#mobile).

- **Permissions.** Android declares `POST_NOTIFICATIONS` itself; iOS carries purpose strings for the camera and the photo library only. Nothing reads the phone's contacts (debt contacts are the workspace's own, `/v1/contacts*`), so neither platform asks for them: a store reviewer flags a permission the app never uses.
- **iOS privacy manifest.** `ios/Runner/PrivacyInfo.xcprivacy` (a Runner resource) says the app does no tracking and lists what it collects, all linked to the user and used only to run the app: email address, name, photos (receipts, avatar), financial info (transactions), user content (chat), crash data (Sentry) and a device ID (the push token). Its required-reason APIs are user defaults (`CA92.1`, `shared_preferences`) and, for `sqlite3.framework`, which `drift` builds through native assets without a manifest of its own, file timestamps (`C617.1`) and disk space (`E174.1`). Flutter, Sentry, Firebase and the other plugins ship their own manifests. A new plugin or native asset without one adds its APIs here.

## Push, links, Telegram and passkeys in the app (PUSH-1, MOB-9)

- **Device token.** `SessionController` tells `PushService` every session change. Each time the session enters a workspace (sign-in, creating, joining or switching to one) the FCM token is registered with `POST /v1/device-tokens`; the first time is when the app asks permission to notify, never on the sign-in screen. A refreshed token is registered while in a workspace. Sign-out sends `DELETE /v1/device-tokens` before the session's tokens are cleared; a failure never blocks it. The token is never logged.
- **Notification settings (PUSH-6, PUSH-7, D143).** Settings, Notifications, saved on the phone in `PreferencesService`. Three switches mute receipts and imports, budget alerts and invitations: a change registers the device again with the new `muted` list, and goes back with a message when the API refuses it. The daily reminder is a local notification (`PushMessaging.scheduleDaily`), on at 19:00 until changed. `PushService` sets it whenever the session enters a workspace, so every app start refreshes it for the phone's clock, and cancels it on sign-out. A tap opens the transactions tab. When the phone blocks the app's notifications the screen says so, and allowing them later registers the device and sets the reminder. Android uses an inexact alarm, which may be a few minutes late and needs no extra permission, and `RECEIVE_BOOT_COMPLETED` to survive a restart.
- **Tapping a push.** Cold start, background and foreground (on Android shown by `flutter_local_notifications`, since FCM shows nothing while the app is open; on iOS by the Firebase plugin, told to through `setForegroundNotificationPresentationOptions`, which the daily reminder needs too) all read `data.route` and map it with `pushLocation`: `/transactions?detail=` to the transactions tab with `detail`, `/vault?file=` to `/vault?file=`, `/transactions` to the transactions tab, `/budgets?month=` to budget settings with `month`, `/workspaces` to More (the workspace switcher). Anything else, or a malformed parameter, opens home; a location no route matches also opens home. While the session loads, the splash keeps the location as `next` and hands it on.
- **The item a push names (PUSH-5).** The screens read the parameter, so a tap opens the item, not just its list:
  - `detail`: the transactions tab loads the row with `GET /v1/transactions/{id}` (offline, or with no answer, the cached row) and opens its edit form over the list. A viewer stays on the list, as a row tap does (MOB-5).
  - `file`: the vault loads the file with `GET /v1/vault/files/{id}` and opens its sheet over the grid.
  - `month`: budget settings shows that month's budgets and spending, named in the title ("Budget, Oct 2026").
  - A deleted or unknown transaction or file (`404`) says so in a snackbar and leaves the list showing; any other error shows its message.
  - `detail` and `file` are dropped from the location as soon as they are read, so tapping the same push again opens the item again.
- **Invitation links.** `https://app.oewang.com/accept-invite?token=` is a universal link (`applinks:app.oewang.com`) and a verified Android app link. Flutter's own deep linking hands it to go_router, so no link package is needed. Signed in, the accept screen accepts, switches the session into the workspace (which registers the device there) and opens home; refused, it says the invitation may be expired, used or for another address, naming the signed-in one, as the web does. Signed out, the token is kept in memory and the person goes to sign up (the API does not reveal the invited address, so nothing is prefilled); after sign-up or sign-in the router brings them back to accept it.
- **Telegram.** Settings, Telegram shows `GET /v1/integrations/telegram`; Link opens the one-time `deep_link` in Telegram and the status reloads when the app resumes; Unlink ends it.
- **Passkeys.** "Sign in with a passkey" on the login screen and "Add a passkey" in Settings run the API's ceremonies through the `passkeys` package. Adding asks for the current password first, in a dialog, and sends it with the finish call (D142); a refused password uses up the ceremony, so it shows the error and the next tap starts a new one. iOS sends the origin `https://app.oewang.com`, which the API's relying party accepts because `webcredentials:app.oewang.com` is in the site's association file. Android sends `android:apk-key-hash:<base64url SHA-256 of the signing certificate>`, which the API accepts only for the fingerprints in `ANDROID_CERT_SHA256` (D119), so the buttons show on Android only in a build with the `PASSKEYS_ANDROID=true` define, and only on Android 9 (API 28) or later, where the package reports support. The package brings Credential Manager and its permissions itself; the app's manifest needs no `asset_statements` entry.
- **Association files.** The web app serves both, public and without cookies: `/.well-known/apple-app-site-association` (invitation links and `webcredentials` for `P9VXA8S55P.com.oewang.app`, fixed in code) and `/.well-known/assetlinks.json` (`handle_all_urls` for the verified invitation link and `get_login_creds` for passkeys, for `com.oewang.app` and the fingerprints in `ANDROID_CERT_SHA256`; `[]` while that is unset, so Android app links stay unverified until then).

## Related docs

- [PRD](../prd.md#618-mobile-mob) and [decision log](../architecture.md#decision-log)
- [Payload encryption](../api/encryption.md) and [API conventions](../api/conventions.md#idempotency)
- [Legacy app](../reference/legacy-app.md)
