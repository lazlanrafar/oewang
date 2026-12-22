# Deployment

Status: v0.2, 2026-11-05. Part of the [oewang docs](README.md). Implements [PRD](prd.md) OPS-6, OPS-7, SEC-8, SEC-20 and the deployment half of [D41](architecture.md#decision-log).

Three containers plus PostgreSQL on Coolify, on the existing Hostinger VPS, with files in Cloudflare R2 (D41). Provisioned on 2026-11-05; what exists is under [Production on Coolify](#production-on-coolify). What is still undecided is listed under [Open questions](#open-questions) rather than filled in with a plausible guess.

## Update this doc when

- A service gains or loses an environment variable, or one changes its meaning.
- A route moves between the public and the internal surface.
- The storage backend, the database topology or the proxy in front changes.
- A health check path or its semantics changes.
- An item under [Open questions](#open-questions) is decided. Move it into the body; do not leave both.

## What runs where

| Unit | Image source | Port | Reachable from |
|---|---|---|---|
| `app` | `apps/app`, SvelteKit on `@sveltejs/adapter-node` | 3000 | The internet, through the proxy |
| `marketing` | `apps/marketing`, SvelteKit on `@sveltejs/adapter-node` | 3003 | The internet, through the proxy |
| `api` | `apps/api`, Rust Axum | 3002 | The internet, through the proxy, minus the internal routes below |
| `ai` | `apps/ai`, Python FastAPI on uvicorn | 3004 | The internal network only (OPS-6) |
| `postgres` | PostgreSQL 16 | 5432 | `api` only |
| Cloudflare R2 | managed | 443 | `api` only |

The call graph is fixed by the architecture and the deployment has to preserve it:

- The browser talks to `app` and to nothing else (D5). `app` is the only client of `api`.
- `api` is the only process with a database connection (D3) and the only holder of the R2 credentials.
- `ai` calls back into `api` at `API_INTERNAL_URL` to do anything with data (D4). It holds no database URL, no storage key and no user token.

There is no background worker and no queue (D10). The one asynchronous job, statement import, runs as a tokio task inside `api`, so `api` is stateful across a restart in the sense that an in-flight import is lost. Drain or accept that on deploy.

The dev images (`Dockerfile.dev` in each app) mount source and run watchers.
They are not production images.

`apps/api/Dockerfile` and `apps/ai/Dockerfile` are. Both are multi-stage: the
image that runs holds a binary or a virtual environment, an unprivileged user
and nothing else, so there is no compiler and no package manager for anyone
who reaches the container to use. Both declare a `HEALTHCHECK` against
`/health`, the liveness route, never `/health/ready`.

Two things about the API image are worth knowing before changing it. It
copies `.sqlx`, the committed query cache, which is what lets it compile
without a database; a query added without `cargo sqlx prepare` fails the
build rather than the deployment. And it copies `migrations`, because
`sqlx::migrate!` embeds them at compile time, so they are a build input as
well as something the separate migration step runs.

Image sizes as built on 2026-11-03: `api` 168 MB, `ai` 343 MB.

`apps/app/Dockerfile` is the web app's: `adapter-node`'s server under bun, with a `HEALTHCHECK` against the app's own `/health`.

## Production on Coolify

Coolify project `oewang`, environment `production`. It replaced oewang old on 2026-11-05: the old `app`, `admin`, `api`, `artificial-intelligence` and `worker` applications were deleted, and `website` (oewang.com) moved to `apps/marketing` on 2026-12-15. A snapshot of the old environment is on the owner's machine, not in the repository.

| Unit | Image | Domain |
|---|---|---|
| `app` | `ghcr.io/lazlanrafar/oewang/app` | app.oewang.com |
| `marketing` | `ghcr.io/lazlanrafar/oewang/marketing` | oewang.com, www.oewang.com |
| `api` | `ghcr.io/lazlanrafar/oewang/api` | api.oewang.com |
| `ai` | `ghcr.io/lazlanrafar/oewang/ai` | none (OPS-6) |

- **Images.** `.github/workflows/build-and-push.yml` builds each app's production Dockerfile on a push to `main` that touches it, pushes `:<sha>` and `:latest`, then deploys `:<sha>` on Temuku and waits for the result. The repository secrets `TEMUKU_HUB` and `TEMUKU_{APP,API,AI,MARKETING}_TOKEN` (one deploy token per app, valid until 2027-12-20) drive that step. The packages are public, like the repository.
- **Database.** Logical database `oewang_v2` on the shared PostgreSQL 18 instance (pgvector) in the Temuku project `infra` (host `infra-postgres`, since 2026-12-20; copied from the Coolify instance, which still holds the copy of that day), with the two roles described under [Migrations](#migrations). The old app's `oewang` database is on the same instance and untouched.
- **Signing keys.** Generated on 2026-11-05 on the owner's machine (`~/.config/oewang/prod/`) and mounted into `api` and `ai` as Temuku files. That directory is the only copy outside Temuku.
- **Model gateway.** `AI_BASE_URL` points at the self-hosted CLIProxyAPI on the shared `coolify` Docker network, `http://cpa-fchxjxv5tdiuh1ijtqfskqzf:8317` (D135), and `AI_API_KEY` is one of its client keys. Models: chat `oewang-chat`, a CLIProxyAPI alias served by Codex `gpt-5.6-luna` with Antigravity `claude-sonnet-5-5-medium` as last-resort fallback (Codex credential at priority 10, Antigravity at 1 to 4), vision `gemini-3.6-flash(low)` → `gpt-5.6-terra` → `gpt-6-luna`. Preview deployments and the project's shared `MODEL_*` variables use the same gateway. The previous gateway, 9router (`http://9router:20128`, combo `oewang-model`), was deleted on 2026-12-09; its data is backed up on the owner's machine (`~/.config/9router/`).

## Exactly one instance of each service

This is the constraint that decides the whole deployment shape, so it is
stated before anything else: **`api` and `ai` each run as a single instance
with a single worker.** Not for now, not until traffic grows: adding a
second one today breaks the product, quietly and intermittently.

Four pieces of state live in process memory, and each of them is correct
only while one process holds it:

| State | Where | What a second instance does to it |
|---|---|---|
| OWE1 crypto sessions | Both services | A request reaching the instance that did not run the handshake answers `CRYPTO_SESSION_UNKNOWN`. Each client re-handshakes once and retries, so with two instances roughly half of all calls pay a handshake and some fail the retry too |
| Per-turn tool budgets (`TurnStore`) | `api` | A turn's cap is counted against the instance that opened it. A tool call routed elsewhere is refused as a `turn_id` the API never minted (D68) |
| Rate limit windows | `api` | Each instance counts separately, so the effective limit is multiplied by the instance count (OPS-5, SEC-17) |
| In-flight statement imports | `api`, as tokio tasks (D10) | A deploy kills them. The job row stays `pending` and reports stale after ten minutes, and the modal offers a retry, so nothing is lost, but nothing finishes either |

`ai` additionally runs `uvicorn --workers 1` for the same reason: workers are
separate processes and do not share the session store.

What to do instead of scaling out, in order: the API is a Rust process doing
database round trips, so vertical headroom goes a long way; when it genuinely
runs out, the fix is to move crypto sessions and the turn budgets to shared
storage, and that is a decision record, not a configuration change.

A deploy is therefore a brief interruption rather than a rolling handover.
Clients re-handshake on the next call, which is one extra round trip, and an
in-flight chat stream ends with an `AI_UNAVAILABLE` event after the reply so
far has been persisted (CHAT-9).

## Environment variables

Every variable below is read at startup and validated there: a missing or malformed required one stops the process rather than failing at first use. The source of truth is `.env.example` at the repository root, `apps/api/crates/server/src/config.rs` and `apps/ai/app/config.py`. The lists here are derived from those three; nothing is invented.

Values marked **secret** go in Coolify's secret store, not in a plain environment entry, and never in the repository.

### api

| Variable | Required | Notes |
|---|---|---|
| `APP_ENV` | no | Only `development` relaxes anything; any other value, a typo or no value at all is production, so the checks below fail closed. The same rule holds on `app` (Secure cookies, pinned keys) |
| `API_PORT` | no | Defaults to 3002 |
| `DATABASE_URL` | yes, **secret** | The application role. Owns no DDL rights; see [Migrations](#migrations) |
| `MIGRATION_DATABASE_URL` | yes, **secret** | The migration role. Required in production, so a release never starts without applying its migrations; see [Migrations](#migrations) |
| `DB_MAX_CONNECTIONS`, `DB_ACQUIRE_TIMEOUT_SECS`, `DB_STATEMENT_TIMEOUT_SECS` | no | Pool shape |
| `JWT_SECRET` | yes, **secret** | Minimum 32 characters. Rotating it invalidates every session |
| `ACCESS_TOKEN_TTL`, `REFRESH_TOKEN_TTL` | no | Defaults 15m and 30d |
| `APP_URL` | yes | Public URL of the web app. Used in invite and password reset links |
| `AI_SERVICE_URL` | yes | Internal URL of `ai` |
| `AI_SERVICE_API_KEY` | yes, **secret** | Minimum 32 characters when `APP_ENV=production`. Compared in constant time |
| `AI_REQUEST_TIMEOUT_SECS`, `CHAT_STREAM_TIMEOUT_SECS` | no | Budgets on the `api` to `ai` hop. The first also bounds the routes that wait on the AI service, plus 5 seconds, in place of `REQUEST_TIMEOUT_SECS` (D118) |
| `CHAT_MAX_TOOL_AMOUNT` | no | Blast-radius cap on one chat tool write (SEC-24, D25) |
| `CRYPTO_SIGNING_KEY_FILE` | yes | Path to the mounted PEM. See [Signing keys](#owe1-signing-keys) |
| `AI_SIGNING_PUBLIC_KEYS` | yes | The AI service's pinned public keys, `kid:base64url` pairs, comma separated. A production client with none refuses to start |
| `OWE1_ENABLED` | no | Must be `true` outside development; the config refuses otherwise |
| `STORAGE_BACKEND` | yes | `s3`. Production refuses `local`, which writes inside the container and loses every file on the next deploy |
| `S3_ENDPOINT`, `S3_BUCKET`, `S3_REGION` | yes | See [Object storage](#object-storage-cloudflare-r2) |
| `S3_ACCESS_KEY_ID` | yes, **secret** | R2 access key id |
| `S3_SECRET_ACCESS_KEY` | yes, **secret** | R2 secret access key |
| `RESEND_API_KEY` | yes, **secret** | Required when `APP_ENV=production`; without it the mailer falls back to the console, which in production means password reset silently does nothing |
| `EMAIL_FROM` | yes | Sender identity on reset and invite mail |
| `FX_API_URL` | no | Defaults to `https://api.apilayer.net/exchangerate` (D96) |
| `FX_ACCESS_KEY` | yes, **secret** | APILayer Exchange Rate key. Without it no rates are fetched; writes still work from the cache or a typed rate (TXN-22). The free plan is 100 calls a month and the job spends about 30, so one key covers production and one local machine, not more |
| `FCM_SERVICE_ACCOUNT_JSON` | no, **secret** | Push to the mobile app (D116). The whole JSON key file of a Firebase service account with the Cloud Messaging role (Firebase console, Project settings, Service accounts, Generate new private key), on one line. Unset turns push off and the API logs `push off` at startup; nothing else changes. Set but unreadable stops the start |
| `TRUST_PROXY_HEADERS` | yes | **Set this to `true`.** Behind a proxy every request arrives from the proxy, so with it off the rate limiter buckets the whole internet together. With it on, the `x-forwarded-for` entry `TRUSTED_PROXY_HOPS` from the right is read, the one the outermost trusted proxy appended, which is only safe because the proxy is the only thing that can reach the port. Both halves of that sentence have to be true at once |
| `TRUSTED_PROXY_HOPS` | yes behind Cloudflare | Default `1`. The number of proxies that append to `x-forwarded-for`. **Set `2` behind Cloudflare and Traefik**: Traefik trusts Cloudflare's ranges, so the header arrives as `<client>, <cloudflare edge>` and the last entry is Cloudflare's, which would put every caller in one bucket. A header with fewer entries (a caller that bypassed Cloudflare, whose header Traefik rewrote to the one address it saw) is read from its leftmost entry |
| `APP_RELAY_KEY` | yes | At least 32 random characters, the same value as on `app`. The API refuses to start in production without it. It is what makes the app's `x-client-ip` believable, so the rate limits count each browser rather than the app's one address ([hardening](security/hardening.md#whose-address-is-counted), D112) |
| `RATE_LIMIT_*`, `UPLOADS_PER_WORKSPACE_PER_DAY`, `REQUEST_TIMEOUT_SECS`, `BODY_LIMIT_BYTES` | no | Limits, documented in [hardening](security/hardening.md#rate-limits-and-resource-limits) |
| `RUST_LOG` | no | Production wants something quieter than the development default, for example `oewang_api=info,warn`. The binary is `oewang-api`, so its log target is `oewang_api`; a filter naming `oewang_server` silences every line |

`STORAGE_LOCAL_PATH` is read but unused when the backend is `s3`.

### ai

Read by `apps/ai/app/config.py` as lowercase settings; the environment names are the uppercase forms below.

| Variable | Required | Notes |
|---|---|---|
| `APP_ENV` | yes | `production` |
| `PORT` | no | Defaults to 3004 |
| `AI_SERVICE_API_KEY` | yes, **secret** | The same value as the API's |
| `API_INTERNAL_URL` | yes | Internal URL of `api` |
| `API_TIMEOUT_SECS` | no | One tool call's ceiling |
| `AI_BASE_URL` | no | Empty calls Anthropic directly; set it to a gateway that speaks the Anthropic protocol to use anything else (D67) |
| `AI_API_KEY` | yes, **secret** | The key for whichever of the two the line above selects |
| `AI_CHAT_MODEL`, `AI_VISION_PRIMARY`, `AI_VISION_SECONDARY`, `AI_VISION_TERTIARY` | no | Model ids as the provider or gateway names them |
| `AI_QUALITY_THRESHOLD`, `AI_EXTRACTION_BUDGET_MS`, `AI_MAX_STEPS`, `AI_MAX_OUTPUT_TOKENS` | no | The extraction ladder and the tool loop |
| `MODEL_TIMEOUT_SECS`, `MODEL_MAX_RETRIES` | no | Default model call ceiling and retry count (titles, column mapping, categorization) |
| `CHAT_CALL_TIMEOUT_SECS` | no | One chat round's ceiling, default 75: a multi-transaction turn takes 30 to 70 s on the gateway. Keep under the api's `AI_REQUEST_TIMEOUT_SECS` |
| `EXTRACTION_CALL_TIMEOUT_SECS` | no | One extraction pass's ceiling, default 75, with an 85 s budget: a long receipt takes a vision pass 30 to 70 s on the gateway, and a second pass squeezed into the remainder only times out too. Keep `AI_EXTRACTION_BUDGET_MS` under the api's `AI_REQUEST_TIMEOUT_SECS`, and that plus 5 s under Cloudflare's 100 |
| `CRYPTO_SIGNING_KEY_FILE` | yes | This service signs its own handshake, so it holds its own key, a different one from the API's |
| `CRYPTO_SIGNING_PUBLIC_KEYS` | yes | The **API's** pinned public keys. Empty is a development-only path |
| `OWE1_ENABLED` | no | Must be `true` outside development |
| `RATE_LIMIT_PER_MINUTE`, `HANDSHAKE_RATE_LIMIT_PER_MINUTE` | no | Per caller |

**Four variables must not reach this container**: `DATABASE_URL`, `JWT_SECRET`, `S3_SECRET_ACCESS_KEY`, `RESEND_API_KEY`. The service checks for them at startup and refuses to start if one arrives (D3, D4). This is a real constraint on the deployment, not a formality: a Coolify shared-environment entry that applies to a whole project would hand all four to this container and it would not boot. Keep the AI service's environment separate from the API's, or scope the shared entries.

### app

The SvelteKit server reads these from the process environment.

| Variable | Required | Notes |
|---|---|---|
| `APP_ENV` | yes | `production`. Without it, a missing pinned key degrades instead of refusing |
| `PORT` | no | adapter-node, defaults to 3000 |
| `BODY_SIZE_LIMIT` | no | adapter-node's request body cap. The image sets `8M`, because a CSV import posts every row as one form field and adapter-node's own default (512K) refuses a large statement |
| `HOST_HEADER`, `PROTOCOL_HEADER` | yes | `host` and `x-forwarded-proto`. adapter-node builds each request's URL from them, so `app.oewang.com` and `console.oewang.com` each see their own origin: the host gate (D124) and the form check compare against it. `ORIGIN` is **not** set, because it pins every request to one host and the console would then answer 404 and refuse its own forms. Never `x-forwarded-host`: Traefik trusts Cloudflare's forwarded headers, so a client could send one through Cloudflare and pose as the console host; `Host` is what Cloudflare and Traefik route by |
| `CONSOLE_HOST` | for the console | `console.oewang.com`. Unset, no host serves the console |
| `CF_ACCESS_TEAM_DOMAIN`, `CF_ACCESS_AUD` | with `CONSOLE_HOST` | `latoe.cloudflareaccess.com` and the audience tag of the Access application "Oewang Console". Missing either outside development refuses every console request |
| `CONSOLE_SENTRY_URL`, `CONSOLE_COOLIFY_URL` | no | Links on the console's health page |
| `API_URL` | yes | Internal URL of `api` |
| `CRYPTO_SIGNING_PUBLIC_KEYS` | yes | The API's pinned public keys. `apps/app/src/lib/server/api.ts` throws at startup when `APP_ENV=production` and this is empty |
| `OWE1_ENABLED` | no | Anything other than the string `false` is on |
| `ADDRESS_HEADER`, `XFF_DEPTH` | yes behind a proxy | adapter-node's own. `X-Forwarded-For`, and the depth is the number of proxies in front: `2` behind Cloudflare and Coolify's Traefik once Traefik trusts Cloudflare's ranges ([reverse proxy](#reverse-proxy)), `1` behind Traefik alone. Wrong, and every browser is the proxy's address: the session list shows it and the API's per-address rate limits collapse into one |
| `APP_RELAY_KEY` | yes | The same value as on `api`. Sent with `x-client-ip`; without it the API ignores the address (D112) |

`OWE1_VECTORS_PATH` is a test-only variable. It does not belong in a deployed environment.

## OWE1 signing keys

Two keys, not one: the API signs hop 2's handshake, the AI service signs hop 3's ([encryption](api/encryption.md#server-signing-keys)).

- Each is an Ed25519 private key, PKCS#8 PEM, file mode `0600`, mounted read-only from Coolify's secret store at the path in that service's `CRYPTO_SIGNING_KEY_FILE`.
- **Never created on first start in production.** `apps/api/crates/server/src/main.rs` passes `allow_create` only when `APP_ENV` is `Development`; outside that the loader fails and the process exits with status 1. This is deliberate: a key generated on a restart would be a new `kid`, every pinned client would reject every handshake, and the failure would look like a transport fault rather than a missing mount. The hard exit turns that into an obvious crash loop.
- Generate once, outside the VPS, and put the PEM in the secret store:

  ```bash
  openssl genpkey -algorithm ed25519 -out owe1-signing-key.pem
  chmod 600 owe1-signing-key.pem
  ```

- The matching public keys are served at `GET /.well-known/oewang-keys` on each service, plaintext, and are pinned by the clients: `CRYPTO_SIGNING_PUBLIC_KEYS` on `app` and on `ai` pins the API's; `AI_SIGNING_PUBLIC_KEYS` on `api` pins the AI service's. Read the `kid` from the running service's well-known endpoint and paste the pair in; do not derive it by hand.
- Rotation: publish the new key, deploy the clients pinning both, switch signing, remove the old key after 90 days ([encryption](api/encryption.md#server-signing-keys)).

Nothing writes a key to disk at runtime, and nothing logs one ([hardening](security/hardening.md#secrets)).

## Migrations

The application role owns no DDL rights in production ([hardening](security/hardening.md#database)). Migrations therefore run as a separate role, before the application pool opens.

Two roles on the same database:

| Role | Rights | Used by |
|---|---|---|
| Migration role (`oewang_migrator`) | Owns the schema, full DDL | `MIGRATION_DATABASE_URL` |
| Application role (`oewang_app`) | `SELECT`, `INSERT`, `UPDATE` on every table, `DELETE` on `telegram_updates`, `plan_features` and `console_role_permissions` only, `USAGE` on sequences. No `CREATE`, no `DROP`, no `ALTER` | `DATABASE_URL` |

The step: `api` applies its embedded migrations over one connection as the `MIGRATION_DATABASE_URL` role, closes it, and only then opens the application pool. The variable is required in production; in development the step is skipped when it is unset. A migration that fails stops the process, so the old container keeps serving.

A migration the binary does not know is ignored rather than refused, so rolling back to an older image after a newer one migrated still starts. That is only safe while every migration is backward compatible with the release before it, so:

- Add first, remove later. A new column is nullable or has a default, so the previous release can still insert without it.
- **A column drop ships one release after the code stops reading it.** Release N stops reading and writing the column; release N+1 drops it. Rolling back from N+1 lands on N, which does not need it.
- The same holds for a renamed column or table: add the new one, move the code, drop the old one a release later.
- `scripts/migrations.py` (run by `scripts/ci-local.sh` and `ci.yml`) holds every migration after 0030 to this. A `DROP COLUMN`, `DROP TABLE`, `RENAME` or `ALTER COLUMN … TYPE`/`SET NOT NULL` fails it unless the file carries a `-- contract: <why>` line naming the release that stopped using the thing, and an `ADD COLUMN … NOT NULL` without a `DEFAULT` always fails it. Earlier migrations are never edited, since sqlx refuses a changed checksum.

Both URLs sit in the `api` container's environment. The split therefore does not protect against someone who controls that container, who holds the data either way. It protects against SQL that reaches the application pool: an injected statement runs as a role that cannot drop or alter anything.

The application deletes from three tables, none of them workspace data: `telegram_updates`, a de-duplication log of Telegram update ids whose old rows are pruned, and `plan_features` and `console_role_permissions`, whose sets are replaced whole when an operator saves a plan or a console role (each change is audited). Migration `0026` grants `DELETE` on the last two; it was missing until then, and both console saves failed in production with `permission denied`.

The roles were created once, as `postgres`:

```sql
CREATE ROLE oewang_migrator LOGIN PASSWORD '...';
CREATE ROLE oewang_app LOGIN PASSWORD '...';
CREATE DATABASE oewang_v2 OWNER oewang_migrator;
\c oewang_v2
REVOKE CREATE ON SCHEMA public FROM PUBLIC;
GRANT USAGE ON SCHEMA public TO oewang_app;
ALTER DEFAULT PRIVILEGES FOR ROLE oewang_migrator IN SCHEMA public
  GRANT SELECT, INSERT, UPDATE ON TABLES TO oewang_app;
ALTER DEFAULT PRIVILEGES FOR ROLE oewang_migrator IN SCHEMA public
  GRANT USAGE, SELECT ON SEQUENCES TO oewang_app;
```

`DELETE` on `telegram_updates` is granted after the first migration has created the table.

Notes that matter in practice:

- The migrations are in `apps/api/migrations` and are tracked in `_sqlx_migrations`. The runner is idempotent, so a repeated step is a no-op.
- The application role has no `DELETE` grant to lose: nothing in the application issues one against a workspace-scoped table (OPS-2, soft delete only).
- A new table created by a migration is owned by the migration role. The default privileges above grant it to the application role automatically; a table that needs `DELETE` needs its own grant.
- `cargo sqlx prepare --check` in CI guarantees the committed `.sqlx` cache matches the schema the migrations produce, so the binary that ships was compiled against the schema it will run against.

## Object storage: Cloudflare R2

R2 is used through its S3-compatible API. The client in `apps/api/crates/clients/src/storage/s3.rs` is a small SigV4 signer, path style, three signed headers.

| Variable | Value |
|---|---|
| `STORAGE_BACKEND` | `s3` |
| `S3_ENDPOINT` | `https://<account-id>.r2.cloudflarestorage.com` |
| `S3_BUCKET` | the bucket name |
| `S3_REGION` | `auto`. R2 expects `auto` in the SigV4 credential scope; this is not a placeholder |
| `S3_ACCESS_KEY_ID`, `S3_SECRET_ACCESS_KEY` | An R2 API token scoped to **object read and write on that one bucket**, nothing wider |

Two consequences of D23 that shape the deployment:

- **No signed object-storage URL exists anywhere.** File bytes travel through the API in encrypted chunks, inside the OWE1 envelope ([encryption](api/encryption.md#file-bytes)). A browser never holds a URL into R2, and R2 is never reached from the internet.
- **The bucket stays private and un-fronted.** No public bucket, no R2 custom domain, no CDN in front of it. The cost is API bandwidth for every download, which was accepted in D23; the benefit is that bytes are never outside the envelope.

The bucket needs no CORS configuration, because no browser request ever reaches it.

## Health checks

| Service | Path | Meaning |
|---|---|---|
| `api` | `GET /health` | Liveness. Static `{"status":"ok"}`, no dependencies touched |
| `api` | `GET /health/ready` | Readiness. Runs `SELECT 1` against the pool. 200 with `{"status":"ok","database":"ok"}`, or 503 with `{"status":"degraded","database":"unavailable"}` |
| `ai` | `GET /health` | Liveness |
| `app` | `GET /health` | Liveness |
| `marketing` | `GET /health` | Liveness |

Both API health routes answer in plaintext, outside OWE1 (E1): they carry no data and a load balancer holds no crypto session. That is what makes them usable as a container health check.

Use `/health` for the container's liveness probe and `/health/ready` as the gate the proxy uses before sending traffic to a new `api`. Pointing liveness at `/health/ready` would restart the API every time PostgreSQL blinks, which turns a database hiccup into an outage.

## Reverse proxy

Coolify's proxy terminates TLS and is the only thing that may reach a container port. The containers listen on the internal network; no port is published to the host.

| Host | Backend |
|---|---|
| The app domain | `app:3000` |
| The API domain | `api:3002` |

`ai:3004` gets no route at all. It is reachable from `api` over the internal network and from nowhere else (OPS-6). The port published in `infra/docker-compose.yml` is for local debugging and has no counterpart here.

### Must never be routable from the internet

- **`/v1/internal/*` on the API.** Service-to-service only, called by the AI service, gated by `x-api-key` and compared in constant time ([endpoints](api/endpoints.md#internal), OPS-6). The key is a second line, not the first: the first is that the path is not routed. Block it at the proxy, with a 404, and keep the API's own gate as well. Two controls, because either one failing alone should not expose the route.
- **The whole AI service.** Including its `/health`.
- **PostgreSQL and R2.** Neither is reached from a browser in any flow.

Three further proxy requirements:

- **Do not buffer responses.** Chat streams server-sent events through `app` from `api`. A buffering proxy turns a streamed answer into a long pause and then a wall of text.
- **Set `x-forwarded-for` honestly**, and set `TRUST_PROXY_HEADERS=true` on the API so the rate limiter reads it. The API reads only the entry `TRUSTED_PROXY_HOPS` from the right, the one the outermost trusted proxy appended. The header is only trustworthy because nothing else can reach the port; if that ever stops being true, this setting has to come back off.
- **Cloudflare is in front of Traefik.** Both domains are proxied by Cloudflare, so Traefik's peer is a Cloudflare edge. Traefik discards forwarded headers from a peer it does not trust and writes its own, which makes every browser's address a Cloudflare edge's. Trust Cloudflare's published ranges on Traefik's entry points (`--entrypoints.http.forwardedHeaders.trustedIPs=...` and the same for `https`, from cloudflare.com/ips) and set `XFF_DEPTH=2` on `app`: Cloudflare's entry is then second from the right, and anything a browser sent sits to its left, unread. `CF-Connecting-IP` is not used, because anyone who finds the origin's address can send it straight to Traefik; a request that skips Cloudflare has one entry, so adapter-node finds no address at depth 2 and the API counts it against the app's own (D112).
- **Cloudflare must not rewrite the HTML.** Its Email Obfuscation replaces each address with a link, so Svelte fails to hydrate and rebuilds the form, losing what was typed. `apps/app/src/app.html` wraps the body in `<!--email_off-->` to stop it. `Cache-Control: no-transform` would too, but it also turns off Cloudflare's compression.
- **Leave the security headers to the application.** The CSP is issued by SvelteKit with a per-request nonce (`apps/app/vite.config.ts`, SEC-15). A proxy that adds its own `Content-Security-Policy` will fight it and break hydration quietly.

## Deploy order

1. Build and push the three images.
2. Run the migration step as the migration role. It must succeed before anything else moves.
3. Deploy `api`, wait for `/health/ready`.
4. Deploy `ai`.
5. Deploy `app`.

`api` before `ai` because the AI service's client pins the API's signing key and reads nothing from it at startup, but every call it makes needs the API up. `app` last because it is the only thing the user sees, so it should be the last to change.

## Mobile

`apps/native` ships through `.github/workflows/mobile-release.yml`: Android to the Play internal track, iOS to TestFlight, identity `com.oewang.app`, Apple team `P9VXA8S55P`. It runs only by hand, like `ci.yml`:

```bash
gh workflow run mobile-release.yml --ref development -f platform=both   # or android, ios
```

Without `--ref` it builds the default branch. A `check` job on Linux runs first: `env/prod.json` must point at `https://api.oewang.com` and `https://app.oewang.com` and must hold every key `GET https://api.oewang.com/.well-known/oewang-keys` publishes, then `flutter analyze` and `flutter test`. Only then do the two build jobs start. The Flutter version comes from `apps/native/.fvmrc`.

**Release configuration** is `apps/native/env/prod.json`, committed, public values only. After an [OWE1 key rotation](#owe1-signing-keys) update its `OWE1_SIGNING_KEYS` and ship a new build before the old key is retired: an installed app pinned only to the old key refuses every handshake. `SENTRY_DSN` stays empty in the file and is filled in at build time from the `NATIVE_SENTRY_DSN` secret, if set.

**Build number** = the `+N` of `version:` in `apps/native/pubspec.yaml` plus the workflow's run number (so `2.0.0+7` and run 1 upload build 8). Both stores reject a number they have seen, and the run number only goes up, so uploads never collide. Raise the version name for a release users should see as new; never lower `+N`. Re-running a finished run reuses its number, so dispatch a new run instead of re-running one whose upload succeeded.

**Closed testing and production are manual.** CI stops at the internal track. Play Console, the track, Create release, Add from library picks the bundle CI uploaded.

### GitHub secrets

Set with `gh secret set NAME` on `lazlanrafar/oewang`. The source of every value is the Boekti vault (project `OEW`); never the repository, a commit or a log. On 2026-11-23 none of these existed on the repository.

| Secret | Job | Value |
|---|---|---|
| `ANDROID_KEYSTORE_BASE64` | android | `base64 -i upload-keystore.jks` |
| `ANDROID_KEYSTORE_PASSWORD` | android | keystore password |
| `ANDROID_KEY_ALIAS` | android | key alias, usually `upload` |
| `ANDROID_KEY_PASSWORD` | android | key password |
| `PLAY_SERVICE_ACCOUNT_JSON` | android | the service account's whole JSON key file |
| `IOS_CERT_P12_BASE64` | ios | `base64 -i dist_cert.p12`, the Apple Distribution certificate with its private key |
| `IOS_CERT_PASSWORD` | ios | the `.p12` export password |
| `IOS_PROVISIONING_PROFILE_BASE64` | ios | `base64 -i profile.mobileprovision`, App Store profile for `com.oewang.app` |
| `PROVISIONING_PROFILE_NAME` | ios | that profile's name as the Developer portal shows it |
| `ASC_KEY_ID` | ios | App Store Connect API key ID |
| `ASC_ISSUER_ID` | ios | App Store Connect issuer ID |
| `ASC_API_KEY_P8` | ios | the `.p8` file's text |
| `NATIVE_SENTRY_DSN` | both, optional | the Flutter project's DSN; blank ships without Sentry |

A missing required secret fails its job before anything is built, naming the secret. The keychain password is generated per run and needs no secret.

### Manual steps for the owner

1. **Android upload key.** It is not on the development laptop. Look for the old app's `upload-keystore.jks` and its passwords in the password manager or the Boekti vault. If it is lost, and the app is enrolled in Play App Signing, request an upload key reset in Play Console (Setup, App integrity, App signing, Request upload key reset) with a new keystore from `keytool -genkey -v -keystore upload-keystore.jks -keyalg RSA -keysize 2048 -validity 10000 -alias upload`; Google takes a day or two. Store the file and both passwords in the vault before setting the secrets.
2. **Play service account.** Play Console, Setup, API access: link a Google Cloud service account, grant it Release manager on the app, download its JSON key.
3. **App Store Connect API key.** Users and Access, Integrations, App Store Connect API: create a key with the App Manager role. The `.p8` downloads once; store it in the vault at once, with the key ID and issuer ID.
4. **iOS signing.** In the Developer portal for team `P9VXA8S55P`: an Apple Distribution certificate exported as `.p12` with a password, and an App Store provisioning profile for `com.oewang.app` with Push Notifications and Sign in with Apple, which `Runner.entitlements` asks for.
5. Put every value in the Boekti vault, then set the secrets above from it.
6. Dispatch the workflow against `development`, then check both jobs: `gh run view <id> --json jobs -q '.jobs[] | "\(.name): \(.conclusion)"'`.

Locally, without `android/key.properties`, `flutter build appbundle --release` signs with the debug key (`android/app/build.gradle.kts`). Such a build installs on a device but Play refuses it.

### Android passkeys and app links

Off until the signing fingerprint is known (D119). When it is:

1. **The fingerprint.** Play Console, Test and release, App integrity, App signing: copy the **App signing key certificate** SHA-256 (`AB:CD:...`, 32 pairs). That is the key the installed app carries. Optionally add the upload key's SHA-256 from the same page (for a locally signed release build) and a debug key's (`keytool -list -v -keystore ~/.android/debug.keystore -alias androiddebugkey -storepass android`) for testing on an emulator.
2. **`ANDROID_CERT_SHA256` on both `api` and `app`** in Coolify, the same value on each: the fingerprints comma-separated. The API accepts passkeys from those certificates; the app answers `/.well-known/assetlinks.json` with them. Redeploy both. A malformed value stops the API at startup, naming the variable.
3. **Check** `curl -s https://app.oewang.com/.well-known/assetlinks.json` lists `com.oewang.app` with both relations, and Google's checker agrees: `https://digitalassetlinks.googleapis.com/v1/statements:list?source.web.site=https://app.oewang.com&relation=delegate_permission/common.get_login_creds`.
4. **`"PASSKEYS_ANDROID": true` in `apps/native/env/prod.json`**, then cut an Android release. Earlier builds keep the buttons hidden.

Invitation links on Android become verified app links at step 2 as well; until then they open in the browser.

## Backups

Configured outside this repository. What is recorded here was set on the Coolify instance before the database moved:

- **Daily, `oewang_v2` only**, at 18:00 UTC (01:00 WIB), to the R2 storage Coolify already uses. Seven dumps kept on the server, thirty days in R2. Added on 2026-11-25; the first run succeeded.
- **Weekly, every database** (`pg-dump-all`), to the same storage, from the instance's own schedule.

Since 2026-12-20 the live `oewang_v2` is on Temuku's `infra-postgres` ([above](#production-on-coolify)). The Coolify schedules above dump the copy left behind on the old instance, which no longer changes, so they do not back up production any more.

What backs up production now is Temuku's daily backup of `infra-postgres` (checked on 2026-12-21 with the Temuku MCP `get_backups`): it is on, keeps fourteen days, and dumps every database on the instance, `oewang_v2` included (owner `oewang_migrator`, about 600 KB a dump), each encrypted with Temuku's age key and stored in the backup repository Temuku is connected to. Temuku's own restore test covers only the `postgres` database, so a restore of `oewang_v2` is still unproven until the rehearsal below runs on one of these dumps. Uploaded files live in R2 and are not part of any dump.

### Restore rehearsal

`scripts/restore-test.sh <dump>` restores one dump into a throwaway PostgreSQL 18 + pgvector container on the machine that runs it, then checks that every migration recorded in it succeeded and that it is at the newest migration of the checkout, and prints row counts of the main tables to compare with production. It never connects to a server; the dump is fetched by hand first. It reads the custom format (`pg_dump -Fc`, also gzipped) and plain SQL, gzipped or not; a plain dump must name the production roles `oewang_migrator` and `oewang_app`, which the script creates. The container has no port and no volume and is removed on exit, and the dump file is the owner's to delete afterwards.

Rehearse after each change of backup target, and at least once a quarter. Record the date and the dump it used here.

## Open questions

Each of these needs the repository owner's decision. None of them is a value this document should guess.

- **A private R2 bucket.** Production uses the old app's bucket `oewang` and its access key, because no other key exists yet. That bucket has a public custom domain (`cdn.oewang.com`), which breaks [the rule above](#object-storage-cloudflare-r2): an object's bytes are reachable by anyone who learns its key. The fix is a new bucket with no custom domain and a token scoped to it, created in the Cloudflare dashboard.
- **A second copy of the signing keys.** The only copy outside Coolify is on the owner's laptop. A password manager entry would survive losing it.
- **A tested restore of the live database.** Temuku dumps `oewang_v2` daily (see [Backups](#backups)), but no restore of one of those dumps has been rehearsed: decrypt one with the age key and run `scripts/restore-test.sh` on it. A finance app without a tested restore is an open risk, not a detail.
- **`bun audit` is gated at `--audit-level=high` in CI**, not at any advisory. [Hardening](security/hardening.md#dependencies) says a known vulnerability fails the build. Today the tree carries one low-severity advisory, `GHSA-gcqx-w48m-w2h4` in `deepmerge`, reached through `@sveltejs/vite-plugin-svelte`, a build-time dependency. Either the threshold stays and hardening is amended to say so, or the threshold comes off and that advisory gets resolved first.
- **`cargo audit` ignores RUSTSEC-2023-0071** (Marvin attack, `rsa`, medium). Since sqlx 0.9 the only path left is `rsa` 0.10.0-rc.19 through `webauthn-rs` -> `crypto-glue`, which is compiled and used to verify passkey RS256 signatures with public keys. The attack needs an RSA private key to time, and the API holds none. The fix is `rsa` 0.10.0, which `crypto-glue` 0.2.2 cannot resolve to; the ignore is written into `.github/workflows/ci.yml` with its reason and should come off when webauthn-rs moves to `rsa` 0.10.0. (`libsqlite3-sys`, RUSTSEC-2026-0459, was fixed by the same sqlx upgrade: it is 0.40 in `Cargo.lock` and never compiled, since sqlx 0.9 no longer pulls the SQLite or MySQL drivers into a PostgreSQL-only build.)
- **Log destination and retention.** The API emits structured JSON in production. Nothing says where it goes or how long it is kept, and [hardening](security/hardening.md#logging) sets rules about what must never appear in it.

## Related docs

- [Architecture](architecture.md) for the three apps, the configuration table and D41.
- [Hardening](security/hardening.md) for secrets, dependencies and the database roles.
- [Payload encryption](api/encryption.md) for the signing keys and for why file bytes go through the API.
- [API endpoints](api/endpoints.md) for the internal route surface.
- [Backlog](backlog.md), story US-038.

## The operator console

`console.oewang.com` is a second domain on the Coolify `app` application (D124), with its own DNS record proxied through Cloudflare like `app`. In front of it, the Cloudflare Zero Trust organisation `latoe.cloudflareaccess.com` holds the Access application "Oewang Console" (self-hosted, one-time PIN by email, 24 hour session) whose only policy admits the owner's email. Adding an operator means adding their email to that policy as well as giving them a role in the console.

Access answers every path of the host with its login page, including the two that must reach the server without a person: Temuku's domain check and the Let's Encrypt HTTP-01 challenge the proxy uses to issue and renew the console's certificate. Two narrower Access applications bypass Access for those paths only, for everyone: "Oewang Console, Temuku domain check" (`console.oewang.com/.well-known/temuku`) and "Oewang Console, ACME challenge" (`console.oewang.com/.well-known/acme-challenge`, added 2026-12-21). Access picks the most specific path, so the rest of the host still asks for the login. Without the second one the certificate, issued before Access was in front, would fail to renew and the console would answer Cloudflare's 526 once it expired (2027-01-30).

The first owner is set once, after the release that runs migration 0022, on the production database:

```sql
UPDATE users SET console_role_id = 'owner' WHERE lower(email) = lower('<owner email>');
```
