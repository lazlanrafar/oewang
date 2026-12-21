# Feature: Plans

Status: v0.3, 2026-11-28. Part of the [oewang docs](../README.md). Implements [PRD](../prd.md) PLN-1 to PLN-8. Decision D128. Epic OEW-130, stories OEW-131 to OEW-134.

A plan limits a workspace: AI tokens per calendar month, stored bytes, and which features it may use. Operators define plans and assign them in the [console](console.md). There is no payment and no self-serve upgrade.

## Update this doc when

- Adding a feature to the `Feature` list, or an entry point that checks one.
- Changing how a limit is counted, when it is checked, or what a refusal answers.
- Changing the console's plan screens or the plan a new workspace gets.

## Rules

- Every workspace holds exactly one plan (`workspaces.plan_id`).
- The system plan, Free, is held by every workspace given no other, new ones included, and cannot be deleted. It ships unlimited with every feature, so the deploy that starts enforcing blocks nobody (D128).
- The system plan's limits and features are edited in the console like any plan's, because the rollout is Free unlimited first and limits set once real usage is seen, which must not need a migration (D128). Its name stays: it is the plan every new workspace holds, under the readable id `free`. Unlike the system console role, it is not fixed, because nothing depends on Free holding everything.
- A plan a workspace holds is not deleted (`PLAN_IN_USE`). Plans are soft deleted.
- A null limit is unlimited.
- Tokens count input plus output over the calendar month in UTC, the same month as the [usage](usage.md) page.

## Data (OEW-131)

`plans` and `plan_features` (migration `0025_plans.sql`), and `workspaces.plan_id`, not null, default `free`. Columns in the [data model](../data-model.md#plans-plan_features). The default is what gives a new workspace the system plan, whichever path creates it.

The checks read a workspace's plan with `repositories::plans::workspace_plan(executor, workspace_id)`: `Option<WorkspacePlan { plan_id, name, max_tokens_month, max_storage_bytes, features: Vec<Feature> }>`, none for an unknown or deleted workspace. It takes the pool or a transaction.

## Console (OEW-131)

Every route and screen needs `console.plans.manage`, which the seeded `owner` role holds and `support` and `viewer` do not.

| Route | What |
|---|---|
| `GET /v1/console/plans` | Live plans with their features and how many workspaces hold each |
| `POST /v1/console/plans` | Create. Audited `plan.created` |
| `PATCH /v1/console/plans/{id}` | Edit. The system plan's limits and features too; renaming it is refused. Audited `plan.updated` |
| `DELETE /v1/console/plans/{id}` | Soft delete; refused for the system plan and with `PLAN_IN_USE` while any workspace, deleted ones included, holds it. Audited `plan.deleted` |
| `PUT /v1/console/workspaces/{id}/plan` | Assign. Audited `workspace.plan_changed` with the workspace row before and after |

The screen is `/console/plans`, in the System group of the sidebar: the standard list screen, with the name search in `?search=` and two empty states, none yet and none matching. A row opens the plan sheet: name, tokens a month and storage in MB, each empty for unlimited, and a checkbox per feature; a new plan starts with every feature ticked. The system plan opens with its name read only and a line saying why; its row menu has Edit but no Delete. Deleting asks first. The workspaces table has a plan column, and the workspace sheet a plan picker for an operator with the permission.

Bodies and answers are in [endpoints](../api/endpoints.md#console). A limit is a whole number from 0 to 9007199254740991, the largest a JavaScript number holds exactly, or null for unlimited. Each change writes its `operator_audit` row in the same transaction (CSL-14). Deleted workspaces count as holders because restoring one must find its plan; the console assigns a plan to a deleted workspace for that reason.

## Features

A fixed list in code, like console permissions, because each one is a check at an entry point (D128, D125). Operators choose which of them a plan includes; they cannot add one.

| Key | Entry points that refuse it | Stays readable and usable without it |
|---|---|---|
| `chat` | `POST /v1/ai/chat/stream` (`ai::handler::chat_stream`), before the rate limit and before the message is written; `POST /v1/ai/sessions/{id}/files` and `POST /v1/ai/sessions/{id}/cards`, which only a chat turn uses; `PATCH /v1/ai/settings`, which passes with `chat` or `telegram` because both kinds of turn read the settings, and is refused as `chat` with neither (OEW-141) | Past conversations: `GET /v1/ai/sessions`, `GET /v1/ai/sessions/{id}`; rename and delete. `POST /v1/ai/sessions` makes an empty conversation and spends nothing, so it is not checked |
| `telegram` | `POST /v1/integrations/telegram/link-token` (`telegram::link::issue`); redeeming it with `/start <token>` (`telegram::link::start`), which answers the plan line and leaves the token unspent (OEW-141); every incoming message (`telegram::message::handle`) and button tap (`telegram::callback::handle`) from a linked chat, after the link and membership checks | The link is never deleted. `/disconnect` still works, as do `GET /v1/integrations/telegram` and `POST /v1/integrations/telegram/unlink`. A message gets one plain line naming the plan, never silence |
| `receipt_scan` | `POST /v1/ai/receipt/parse` and every other read of a receipt, through `ai::service::parse_receipt`: the bot's photo and the queue's retries; `POST /v1/receipts/pending` (`receipts::handler::queue_receipt`); the bot's photo is also refused before it is downloaded (`telegram::receipt::handle`) | Saved expenses and their files. `GET /v1/receipts/notices` and marking them seen. A job already queued is not read: it waits with the queue's backoff, as a suspended workspace's does, and reads if the feature comes back |
| `statement_import` | `POST /v1/transactions/import` (`transactions::statement::start`), before the file is read or a job is written | `GET /v1/transactions/import/{job_id}`, and every imported transaction. CSV and spreadsheet import (`/import/csv`, `/import/xlsx`, `/import/map-columns`) are not statement import and are not checked |
| `mcp` | Every `tools/call` on `POST /v1/mcp` (`mcp::service::call`), in the workspace the call resolves to, so a token that reaches several workspaces is refused only where the plan leaves MCP out | `initialize`, `tools/list` and `list_workspaces`, which read the token rather than a workspace. Tokens and connected apps are listed, created and revoked in the account area as before |
| `vault` | `POST /v1/vault/files` (`vault::handler::begin`), before a file row is reserved | Listing, details, chunks, thumbnails, rename, retag and delete of stored files, and every attachment. An upload begun before the change may finish |

There is no MCP tool, chat tool or Telegram command that uploads a file, scans a receipt or imports a statement, so the table is every entry point. The AI service checks nothing: it has no database (D3), and the chat tools it calls back with run inside a turn the stream already let through.

Two combinations are worth knowing. The web uploads a receipt or a statement into the vault before it asks for the read, so on the web both need `vault` as well; the bot stores the photo itself and needs `telegram` and `receipt_scan` only. A Telegram question is a Telegram message, not a web chat turn, so it needs `telegram` and not `chat`.

### How the check works

One function, `plans::require(executor, workspace_id, feature)` in `apps/api/crates/server/src/plans.rs`, reads the plan through `repositories::plans::workspace_plan` on every call. Nothing is cached in the token or in process memory, so an operator's change applies on the next request without a new sign-in. An unknown or deleted workspace passes the check, so the caller's own answer (`NOT_A_MEMBER`, `NOT_FOUND`) stands as it did before plans existed.

`FEATURE_NOT_IN_PLAN` is a 403 with the feature key in `details.feature`, so the app can name it (PLN-7). 403, because the caller is signed in and the request is well formed, but this workspace may not do this until an operator changes its plan: the same reading as `WORKSPACE_SUSPENDED`. Not 402, which promises a payment path the product does not have (PLN-8); not 409, which says the request conflicts with a row's state and might succeed once that row changes; not 404, because the route exists and hiding it helps nobody.

## Limits

Both limits are read from `workspace_plan` and measured against the [usage](usage.md) figures, so what the settings page shows is what is enforced. The checks live in `server/src/usage/mod.rs`: `ensure_tokens_left` (also `Meter::check`) and `ensure_storage_left`.

### Tokens (PLN-4)

At or past `max_tokens_month`, input plus output over the calendar month in UTC, a model call is refused before the AI service is asked. A refused call sends nothing and writes no `ai_usage` row.

| Check site | Covers |
|---|---|
| `ai/extraction.rs` `parse_receipt` | Receipt scan: web, Telegram, the receipt queue (D95) |
| `transactions/statement.rs` `start` | Statement import, before the 202 and before a job row is written (OEW-141) |
| `ai/extraction.rs` `extract_statement` | Statement import again, inside the job: a job accepted before the limit was crossed fails with the code |
| `receipts/handler.rs` `queue_receipt` | `POST /v1/receipts/pending`, immediate or not, before a job is written (OEW-141) |
| `telegram/receipt.rs` `handle` | The bot's photo, before it is downloaded or stored, so a refused photo leaves no file (OEW-141) |
| `ai/extraction.rs` `map_columns` | CSV column mapping |
| `ai/extraction.rs` `categorize`, `categorize_items` | Category proposals. A refusal is "no proposal", like any failure of these calls, so a receipt read before the limit still saves |
| `transactions/service.rs` `suggest_item_categories` | `POST /v1/transactions/{id}/items/categorize`, the explicit ask: answers `QUOTA_TOKENS_EXCEEDED` when the model would be asked, rather than 200 with nothing proposed. Items that history alone answers still pass (OEW-141) |
| `ai/service.rs` `begin_turn` | A chat turn, web and Telegram, before the user's message is written |

The check runs before a call, never during one. A chat turn already streaming when the limit is crossed finishes and is recorded in full; the next turn is refused. A workspace can therefore end a month somewhat past its limit, by at most the calls that were already running.

A queued receipt (D95) refused by the limit stays queued and is retried on the usual backoff, as one queued before a suspension is.

### Storage (PLN-5)

Starting an upload adds the declared size to the held bytes and refuses it when the sum would pass `max_storage_bytes`. Held bytes are ready, live files plus uploads begun in the last day and not finished, so an upload in flight holds its room; one abandoned for a day stops holding it (`vault::held_bytes`). Reaching the limit exactly is allowed. Files already stored are never touched, even when an operator lowers the limit below what is stored.

The check runs inside the transaction that writes the file row, under a per-workspace advisory lock (`vault::lock_storage`), so uploads begun together are checked one after another and cannot overshoot (OEW-141). `complete` checks again, counting the finishing file however old it is: an upload that no longer fits (the limit was lowered meanwhile) is refused with `QUOTA_STORAGE_EXCEEDED` and discarded, as a wrong type is.

Every stored file starts in `vault::service::begin`, the only caller of `vault::insert_file`, and finishes in `vault::service::complete`, so the check is in those two places:

| Path | Through |
|---|---|
| Vault upload | `POST /v1/vault/files` |
| Receipt upload (web, mobile) | The same route, then `POST /v1/ai/receipt/parse` names the file |
| Statement upload | The same route, then `POST /v1/transactions/import` names the file |
| Chat attachment | The same route; a turn names already uploaded files |
| Telegram receipt photo | `telegram/receipt.rs` `store`, which calls `vault::begin` in process |

The usage page still shows ready files only: an upload in flight is room held, not bytes stored.

### Telegram

The bot answers a refusal with one plain sentence (`render::QUOTA_TOKENS`, `render::QUOTA_STORAGE`), from `telegram/message.rs`, rather than an error. A receipt photo is checked for tokens before it is downloaded, so a refused photo is never stored (OEW-141).

## Refusals

All three refusals are 403. Not 402, because there is no payment to make (PLN-8). Not 429, because 429 means "slow down" and comes with `Retry-After`: a client that honours it would retry a request that fails the same way until the month turns or an operator changes the plan, and storage never frees itself with time. 403 says the request was understood and the caller is who they say, and the workspace's plan does not allow it.

| Code | Status | When |
|---|---|---|
| `QUOTA_TOKENS_EXCEEDED` | 403 | A model call at or past the plan's monthly token limit (OEW-132) |
| `QUOTA_STORAGE_EXCEEDED` | 403 | An upload that would take stored bytes past the plan's limit (OEW-132) |
| `FEATURE_NOT_IN_PLAN` | 403 | A feature the plan does not include, at one of the entry points above; `details.feature` names it (OEW-133) |

## In the app (OEW-134)

The usage endpoint's `plan` carries `features`, the keys the plan includes. The dashboard layout reads it once per navigation (it already did for the sidebar) and publishes the keys through `$lib/workspace-data.svelte.ts`; a page asks `featureGate()('receipt_scan', 'vault')` for the first one missing. One read, no per-page fetch. When the read fails nothing is withheld: the API still refuses, and a failed read must not take every entry point away. The reason a control is off reads "{feature} is not in this workspace's plan." (`plan.not_included`).

| Feature | What the web app does without it |
|---|---|
| `chat` | The composer (`chat-input.svelte`) is disabled with the reason as its placeholder, on the conversation page and the overview, and so is its commands (`/`) button. The chat page's suggestions and the overview's chips are disabled; an overview card that asks says the reason in a toast. With no conversations, the chat page's "New chat" is disabled with the reason as its description. Inside a conversation, the header's new-chat button (`chat-header.svelte`) is disabled with the reason as its title. Past conversations stay open, renamable and deletable |
| `receipt_scan` | The transactions page's "Scan receipt" dialog shows the reason in place of the dropzone. Needs `vault` too, and names whichever is missing. The composer's attach button needs both as well, because a photo sent alone is read as a receipt (OEW-141) |
| `statement_import` | The import page's statement button is disabled with the reason beneath it. Needs `vault` too. CSV and spreadsheet import stay |
| `vault` | The vault page's Upload button is disabled with the reason under the title, the empty state offers no upload, and a drop does nothing. Listing, opening and editing files stay. The composer's attach button is disabled with the reason as its title, and a file dropped on it says the reason |
| `telegram` | The Apps page's Connect is disabled, the card shows a "Not in plan" badge and the detail sheet the reason. An existing link stays shown and can be disconnected |
| `mcp` | Nothing is hidden: tokens belong to a person and MCP is limited per workspace. `/account/mcp` reads the plan itself (it is outside the dashboard) and notes that the current workspace's plan leaves MCP out, and that a token still works in the other workspaces it reaches |

The file picker (`molecules/file-picker`) takes the reason as `uploadOff`: a transaction's detail sheet passes it without `vault`, so its upload button is disabled and a drop says why, while picking a stored file stays. Every other upload control (the file picker inside a dropzone) is left to the refusal below.

### Refusals in the app

`$lib/errors.ts` maps the three codes to `errors.quota_tokens_exceeded`, `errors.quota_storage_exceeded` and `errors.feature_not_in_plan`. For `FEATURE_NOT_IN_PLAN`, `details.feature` is carried to the page and named (`errors.feature_not_in_plan_named`, with the console's feature label); a feature this build does not know gets the generic sentence. The API client keeps `details.feature` on `ApiError.feature`, and a route passes it on as `error(status, code, { feature })` or in a form action's `fail()`. How each surface shows it:

| Surface | Where the message appears |
|---|---|
| Chat | The stream route answers the refusal before the stream opens; the page reads its code and shows it under the conversation, where a failed turn's error already shows |
| Receipt scan | The receipt panel's failed state (`requestReceipt` carries code and feature) |
| Statement import | The statement modal's error line when starting a job; a token refusal inside an accepted job arrives as the job's `error` and shows in the same modal |
| CSV column mapping | `QUOTA_TOKENS_EXCEEDED` from `map-columns` replaces the "map by hand" line with its sentence; mapping by hand still works (OEW-141) |
| Uploads (vault, receipt, statement, chat attachments) | Every web upload starts at `POST /vault/files`; `uploadErrorMessage` turns a plan refusal into its sentence, so the dropzone, the composer's toast and the vault page's upload toast say it instead of "upload failed" |
| Telegram connect | The Apps page's form error |

## Related docs

- [Usage](usage.md): what is recorded, which a limit is measured against.
- [Console](console.md): where plans are managed.
- [Data model](../data-model.md): the `plans` and `plan_features` tables.
