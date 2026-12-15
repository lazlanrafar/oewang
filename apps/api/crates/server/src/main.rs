//! The API binary: configuration, logging, middleware, router.
//!
//! Routes beyond health arrive with their features. OWE1 payload encryption
//! is US-004 and US-005; the auth extractor is US-008.
#![forbid(unsafe_code)]

mod accounts;
mod ai;
mod audit;
mod auth;
mod budgets;
mod config;
mod console;
mod contacts;
mod debts;
mod feedback;
mod fx;
#[cfg(test)]
mod hardening_tests;
mod images;
mod items;
mod limits;
mod mcp;
mod offline;
mod owe1;
mod passkeys;
mod plans;
#[cfg(test)]
mod plans_tests;
mod push;
mod receipts;
mod reports;
mod response;
mod routes;
mod state;
mod telegram;
#[cfg(test)]
mod test_support;
mod transactions;
mod usage;
mod vault;
mod workspaces;

use std::{net::SocketAddr, sync::Arc, time::Duration};

use axum::{
    http::{Request, StatusCode},
    routing::{get, post, put},
    Router,
};
use tower::ServiceBuilder;
use tower_http::{
    catch_panic::CatchPanicLayer,
    compression::CompressionLayer,
    limit::RequestBodyLimitLayer,
    request_id::{MakeRequestUuid, PropagateRequestIdLayer, SetRequestIdLayer},
    timeout::TimeoutLayer,
    trace::{MakeSpan, TraceLayer},
};
use tracing_subscriber::{layer::SubscriberExt, util::SubscriberInitExt, EnvFilter};

use oewang_domain::AppError;

use crate::{
    config::AppEnv,
    owe1::{Owe1Signer, SessionStore},
    response::{ApiError, RequestId},
    state::AppState,
};

#[tokio::main]
async fn main() -> anyhow::Result<()> {
    // Configuration first, so a missing variable fails before anything binds.
    let config = match config::Config::from_env() {
        Ok(config) => config,
        Err(error) => {
            // Logging is not up yet, and this is the one message that must be
            // readable without it.
            eprintln!("configuration error: {error}");
            std::process::exit(1);
        }
    };

    init_tracing(config.app_env);

    tracing::info!(
        env = ?config.app_env,
        port = config.port,
        "starting oewang api"
    );

    // Before the application pool, so the binary never serves a schema
    // older than the one it was compiled against.
    if let Some(url) = &config.migration_database_url {
        oewang_db::migrate(url.expose()).await?;
        tracing::info!("migrations applied");
    }

    let db = oewang_db::connect(&oewang_db::PoolConfig {
        url: config.database_url.expose().to_string(),
        max_connections: config.db_max_connections,
        acquire_timeout: config.db_acquire_timeout,
        statement_timeout: config.db_statement_timeout,
    })
    .await?;

    tracing::info!(
        max_connections = config.db_max_connections,
        "database pool ready"
    );

    // Creating a key on first start is a development convenience. In
    // production it would silently invalidate every pinned client, so that
    // path refuses and the key must be mounted from the secret store.
    let allow_create = config.app_env == AppEnv::Development;
    let owe1_signer =
        match Owe1Signer::load_or_create(&config.crypto_signing_key_file, allow_create) {
            Ok(signer) => Arc::new(signer),
            Err(error) => {
                tracing::error!(%error, "owe1 signing key unavailable");
                std::process::exit(1);
            }
        };
    tracing::info!(kid = owe1_signer.key_id(), "owe1 signing key ready");

    let owe1_sessions = SessionStore::new();
    spawn_session_sweeper(owe1_sessions.clone());

    let turns = ai::turns::TurnStore::new();
    spawn_turn_sweeper(turns.clone());
    let mcp_budget = mcp::budget::McpBudget::new();
    spawn_mcp_sweeper(mcp_budget.clone());

    let mailer = match &config.resend_api_key {
        Some(key) => oewang_clients::Mailer::resend(
            key.expose().to_string(),
            config.email_from.clone(),
            config.app_url.clone(),
        ),
        None => oewang_clients::Mailer::console(config.app_url.clone()),
    };
    tracing::info!(mailer = ?mailer, "mailer ready");

    let rates = oewang_clients::RatesClient::new(
        config.fx_api_url.clone(),
        config
            .fx_access_key
            .as_ref()
            .map(|key| key.expose().to_string()),
    );
    tracing::info!(rates = ?rates, "rate source ready");

    let files = match config.storage_backend.as_str() {
        "s3" => oewang_clients::FileStore::S3(oewang_clients::storage::S3Storage::new(
            oewang_clients::storage::S3Config {
                endpoint: config.s3_endpoint.clone(),
                bucket: config.s3_bucket.clone(),
                region: config.s3_region.clone(),
                access_key_id: config.s3_access_key_id.clone(),
                secret_access_key: config.s3_secret_access_key.expose().to_string(),
            },
        )),
        _ => oewang_clients::FileStore::Local(oewang_clients::storage::LocalStorage::new(
            config.storage_local_path.clone(),
        )),
    };
    tracing::info!(store = ?files, "file storage ready");

    // In development the client reads the keys the AI service publishes;
    // anywhere else they are pinned and the config already refused to start
    // without them.
    let ai = Arc::new(oewang_clients::Owe1Client::new(
        config.ai_service_url.clone(),
        config.ai_service_api_key.clone(),
        config.ai_signing_public_keys.clone(),
        config.app_env == config::AppEnv::Development,
        config.ai_request_timeout,
    )?);
    tracing::info!(ai = ?ai, "ai service client ready");

    let request_timeout = config.request_timeout;
    let ai_request_timeout = config.ai_request_timeout;
    let body_limit = config.body_limit_bytes;
    let addr = SocketAddr::from(([0, 0, 0, 0], config.port));

    let rate_limits = limits::RateLimiter::new(config.rate_limits);
    limits::spawn_sweeper(rate_limits.clone());

    let telegram = config.telegram.as_ref().map(|bot| telegram::Bot {
        client: oewang_clients::TelegramClient::new(
            bot.api_url.clone(),
            bot.token.expose().to_string(),
        ),
        username: bot.username.clone(),
    });

    // Push is optional everywhere (D116). A key file that is set but
    // unreadable stops the start, rather than every push failing later.
    match &config.fcm_service_account_json {
        Some(json) => {
            push::install(Arc::new(oewang_clients::FcmClient::new(
                json.expose(),
                oewang_clients::push::FCM_URL,
            )?));
            tracing::info!("push ready (fcm)");
        }
        None => tracing::info!("push off: FCM_SERVICE_ACCOUNT_JSON is not set"),
    }

    // Built from APP_URL, so a deployment whose address cannot be a relying
    // party refuses to start rather than failing at the first passkey.
    let webauthn = Arc::new(passkeys::service::relying_party(
        &config.app_url,
        &config.android_origins,
    )?);

    let state = AppState {
        db,
        config: Arc::new(config),
        owe1_signer,
        owe1_sessions,
        mailer,
        rates,
        files,
        ai,
        turns,
        mcp: mcp_budget,
        rate_limits,
        telegram,
        webauthn,
        receipt_wake: Arc::new(tokio::sync::Notify::new()),
    };

    spawn_rate_refresher(state.clone());
    telegram::poller::spawn(state.clone());
    // Receipts the reader could not answer for, retried until it can (D95).
    receipts::queue::spawn(state.clone());

    let ordinary = Router::new()
        .route("/health", get(routes::health::live))
        .route("/health/ready", get(routes::health::ready))
        // Plaintext by design: a client needs the keys before it can do
        // anything, and the handshake creates them (E2, E3).
        .route(
            "/.well-known/oewang-keys",
            get(owe1::handler::well_known_keys),
        )
        .route("/v1/handshake", post(owe1::handler::handshake_handler))
        // Everything below this line is OWE1. The exception list is
        // structural: a route only skips encryption by being registered
        // above, never by matching a path inside the middleware.
        .merge(protected_routes(state.clone()))
        // An unknown path answers in the envelope like everything else, not
        // with Axum's empty 404 (docs/api/conventions.md#the-envelope).
        .fallback(not_found);

    let app = with_timeouts(
        ordinary,
        ai_routes(state.clone()),
        request_timeout,
        ai_request_timeout,
    )
    .layer(
        // Order matters, and it is outside-in: the first layer listed
        // wraps every one below it. The body-limit and compression layers
        // sit above the trace layer because both rewrap the response body,
        // and the trace layer needs a body it can construct on its own
        // error path.
        ServiceBuilder::new()
            // Outermost: a panic becomes a 500 with a request id rather
            // than a dropped connection.
            .layer(CatchPanicLayer::new())
            // The request id is set and propagated above the rate
            // limiter, so a refusal names the request like every other
            // answer does.
            .layer(SetRequestIdLayer::x_request_id(MakeRequestUuid))
            .layer(PropagateRequestIdLayer::x_request_id())
            // Counted before anything expensive happens. A flood should
            // cost a hash lookup, not a key agreement (OPS-5, AUTH-6).
            // Above the body limit because that layer rewraps the body
            // into a type a plain middleware cannot take.
            .layer(axum::middleware::from_fn_with_state(
                state.clone(),
                limits::enforce,
            ))
            // Rejects an oversized body before a handler allocates for it.
            .layer(RequestBodyLimitLayer::new(body_limit))
            .layer(CompressionLayer::new())
            .layer(TraceLayer::new_for_http().make_span_with(RequestSpan)),
    )
    .with_state(state);

    let listener = tokio::net::TcpListener::bind(addr).await?;
    tracing::info!(%addr, "listening");

    // The connecting address is what the per-address budgets count
    // against, and it only reaches a layer through this (OPS-5).
    axum::serve(
        listener,
        app.into_make_service_with_connect_info::<SocketAddr>(),
    )
    .with_graceful_shutdown(shutdown_signal())
    .await?;

    tracing::info!("shutdown complete");
    Ok(())
}

/// Routes that require a live crypto session.
fn protected_routes(state: AppState) -> Router<AppState> {
    Router::new()
        .route("/v1/session", get(owe1::handler::session_status))
        // Auth. register, login, refresh and the two reset routes are
        // unauthenticated; the rest take the token.
        .route("/v1/auth/register", post(auth::handler::register))
        .route("/v1/auth/login", post(auth::handler::login))
        .route("/v1/auth/refresh", post(auth::handler::refresh))
        .route("/v1/auth/logout", post(auth::handler::logout))
        .route("/v1/auth/logout-all", post(auth::handler::logout_all))
        .route(
            "/v1/auth/me",
            get(auth::handler::me).patch(auth::handler::update_profile),
        )
        .route("/v1/auth/me/colors", put(auth::handler::update_colors))
        // Deleting the account (AUTH-15, D140): a person's, so any session.
        .route("/v1/auth/me/deletion", get(auth::handler::deletion_plan))
        .route("/v1/auth/me/delete", post(auth::handler::delete_account))
        .route(
            "/v1/auth/me/avatar",
            get(auth::handler::get_avatar)
                .put(auth::handler::put_avatar)
                .delete(auth::handler::delete_avatar),
        )
        .route(
            "/v1/auth/change-password",
            post(auth::handler::change_password),
        )
        .route("/v1/auth/sessions", get(auth::handler::sessions))
        // Passkeys (D110). Signing in with one is public; the rest take the
        // token.
        .route("/v1/auth/passkeys", get(passkeys::handler::list))
        .route(
            "/v1/auth/passkeys/register/start",
            post(passkeys::handler::start_registration),
        )
        .route(
            "/v1/auth/passkeys/register/finish",
            post(passkeys::handler::finish_registration),
        )
        .route(
            "/v1/auth/passkeys/{id}",
            axum::routing::delete(passkeys::handler::remove),
        )
        // Push devices (D116). The token is in the body on both.
        .route(
            "/v1/device-tokens",
            post(push::handler::register).delete(push::handler::remove),
        )
        .route(
            "/v1/auth/passkey/sign-in/start",
            post(passkeys::handler::start_sign_in),
        )
        .route(
            "/v1/auth/passkey/sign-in/finish",
            post(passkeys::handler::finish_sign_in),
        )
        .route(
            "/v1/auth/forgot-password",
            post(auth::handler::forgot_password),
        )
        .route(
            "/v1/auth/reset-password",
            post(auth::handler::reset_password),
        )
        // Workspaces and members.
        .route(
            "/v1/workspaces",
            get(workspaces::handler::list_workspaces).post(workspaces::handler::create_workspace),
        )
        // What the workspace spends: tokens and stored bytes, no limit (D92).
        .route("/v1/workspaces/current/usage", get(usage::handler::get))
        .route(
            "/v1/workspaces/current",
            get(workspaces::handler::current_workspace)
                .patch(workspaces::handler::update_workspace)
                .delete(workspaces::handler::delete_workspace),
        )
        // Converting the workspace currency once transactions exist,
        // owner only (WAL-7, D105).
        .route(
            "/v1/workspaces/current/currency/preview",
            get(workspaces::handler::currency_preview),
        )
        .route(
            "/v1/workspaces/current/currency/convert",
            post(workspaces::handler::convert_currency),
        )
        .route(
            "/v1/workspaces/current/members",
            get(workspaces::handler::list_members),
        )
        .route(
            "/v1/workspaces/current/members/{user_id}",
            axum::routing::patch(workspaces::handler::update_member)
                .delete(workspaces::handler::remove_member),
        )
        .route(
            "/v1/workspaces/current/invites",
            get(workspaces::handler::list_invites).post(workspaces::handler::create_invite),
        )
        .route(
            "/v1/workspaces/current/invites/{id}",
            axum::routing::delete(workspaces::handler::revoke_invite),
        )
        .route(
            "/v1/workspaces/accept-invite",
            post(workspaces::handler::accept_invite),
        )
        // Wallet groups, wallets and categories. Reads take any member;
        // writes take `AuthWrite`, which re-reads the membership row.
        .route(
            "/v1/wallet-groups",
            get(accounts::handler::list_groups).post(accounts::handler::create_group),
        )
        .route(
            "/v1/wallet-groups/{id}",
            axum::routing::patch(accounts::handler::update_group)
                .delete(accounts::handler::delete_group),
        )
        .route(
            "/v1/wallets",
            get(accounts::handler::list_wallets).post(accounts::handler::create_wallet),
        )
        // In the workspace currency, so no client sums money (D117).
        .route("/v1/wallets/totals", get(accounts::handler::wallet_totals))
        .route(
            "/v1/wallets/{id}",
            get(accounts::handler::get_wallet)
                .patch(accounts::handler::update_wallet)
                .delete(accounts::handler::delete_wallet),
        )
        .route(
            "/v1/wallets/{id}/set-default",
            post(accounts::handler::set_default_wallet),
        )
        // Not a balance write: the difference is recorded as a transaction,
        // which is the only thing that moves a balance (TXN-3).
        .route(
            "/v1/wallets/{id}/adjust",
            post(accounts::handler::adjust_wallet),
        )
        .route(
            "/v1/categories",
            get(accounts::handler::list_categories).post(accounts::handler::create_category),
        )
        .route(
            "/v1/categories/{id}",
            axum::routing::patch(accounts::handler::update_category)
                .delete(accounts::handler::delete_category),
        )
        // Budgets: a monthly limit per expense category (D103).
        .route(
            "/v1/budgets",
            get(budgets::handler::status).post(budgets::handler::create),
        )
        .route(
            "/v1/budgets/{id}",
            axum::routing::patch(budgets::handler::update).delete(budgets::handler::delete),
        )
        // Contacts and debts (D120, D121). The fixed sub-paths come before
        // `{id}`, so `/summary` is never read as a debt id.
        .route(
            "/v1/contacts",
            get(contacts::handler::list).post(contacts::handler::create),
        )
        .route(
            "/v1/contacts/{id}",
            get(contacts::handler::get)
                .patch(contacts::handler::update)
                .delete(contacts::handler::delete),
        )
        .route("/v1/contacts/{id}/merge", post(contacts::handler::merge))
        .route(
            "/v1/debts",
            get(debts::handler::list).post(debts::handler::create),
        )
        .route("/v1/debts/summary", get(debts::handler::summary))
        .route("/v1/debts/bulk-pay", post(debts::handler::bulk_pay))
        .route("/v1/debts/split", post(debts::handler::split))
        .route(
            "/v1/debts/{id}",
            get(debts::handler::get)
                .patch(debts::handler::update)
                .delete(debts::handler::delete),
        )
        .route("/v1/debts/{id}/payments", post(debts::handler::pay))
        .route(
            "/v1/debts/{id}/payments/{payment_id}",
            axum::routing::delete(debts::handler::cancel_payment),
        )
        // MCP (D106): the JSON-RPC endpoint the app's `/mcp` relays, and
        // the account area's tokens and connected apps.
        .route("/v1/mcp", post(mcp::handler::rpc))
        .route(
            "/v1/mcp/tokens",
            get(mcp::handler::list_tokens).post(mcp::handler::create_token),
        )
        .route(
            "/v1/mcp/tokens/{id}",
            axum::routing::delete(mcp::handler::revoke),
        )
        // OAuth for MCP connector apps (MCP-9). Register and token take no
        // caller identity; authorize and the client lookup take the session.
        .route("/v1/oauth/register", post(mcp::handler::register_client))
        .route("/v1/oauth/clients/{id}", get(mcp::handler::get_client))
        .route("/v1/oauth/authorize", post(mcp::handler::authorize))
        .route("/v1/oauth/token", post(mcp::handler::token))
        .route("/v1/mcp/connections", get(mcp::handler::list_connections))
        .route(
            "/v1/mcp/connections/{id}",
            axum::routing::delete(mcp::handler::revoke),
        )
        // The operator console. Every route takes an `Operator`, read from
        // the database per request, and checks one permission (CSL, D126).
        .route("/v1/console/me", get(console::handler::me))
        .route("/v1/console/users", get(console::handler::users))
        .route("/v1/console/users/{id}", get(console::handler::user))
        .route("/v1/console/workspaces", get(console::handler::workspaces))
        .route(
            "/v1/console/workspaces/{id}",
            get(console::handler::workspace),
        )
        .route(
            "/v1/console/workspaces/{id}/suspend",
            post(console::handler::suspend),
        )
        .route(
            "/v1/console/workspaces/{id}/unsuspend",
            post(console::handler::unsuspend),
        )
        .route(
            "/v1/console/workspaces/{id}/restore",
            post(console::handler::restore),
        )
        .route(
            "/v1/console/users/{id}/disable",
            post(console::handler::disable),
        )
        .route(
            "/v1/console/users/{id}/enable",
            post(console::handler::enable),
        )
        .route("/v1/console/feedback", get(console::handler::feedback))
        .route(
            "/v1/console/feedback/{id}",
            get(console::handler::feedback_item).patch(console::handler::update_feedback),
        )
        .route("/v1/console/overview", get(console::handler::overview))
        .route("/v1/console/usage", get(console::handler::usage))
        .route("/v1/console/health", get(console::handler::health))
        .route(
            "/v1/console/roles",
            get(console::handler::roles).post(console::handler::create_role),
        )
        .route(
            "/v1/console/roles/{id}",
            axum::routing::patch(console::handler::update_role)
                .delete(console::handler::delete_role),
        )
        .route("/v1/console/operators", get(console::handler::operators))
        .route(
            "/v1/console/operators/{id}",
            put(console::handler::grant).delete(console::handler::revoke),
        )
        .route(
            "/v1/console/plans",
            get(console::handler::plans).post(console::handler::create_plan),
        )
        .route(
            "/v1/console/plans/{id}",
            axum::routing::patch(console::handler::update_plan)
                .delete(console::handler::delete_plan),
        )
        .route(
            "/v1/console/workspaces/{id}/plan",
            put(console::handler::set_workspace_plan),
        )
        .route("/v1/console/audit", get(console::handler::audit))
        .route("/v1/console/audit/{id}", get(console::handler::audit_entry))
        // Feedback from settings, any role (FB-1).
        .route("/v1/feedback", post(feedback::handler::send))
        // Exchange rates. A suggestion for the form; nothing reads it on
        // the way out (D39).
        .route("/v1/fx/rate", get(fx::handler::rate))
        .route("/v1/fx/rates", get(fx::handler::rates))
        .route("/v1/fx/currencies", get(fx::handler::currencies))
        .route("/v1/items", get(items::handler::list))
        .route("/v1/items/history", get(items::handler::history))
        // Reports. The overview page's figures (D87).
        .route("/v1/overview", get(reports::handler::overview))
        // Transactions. The fixed sub-paths are registered before `{id}`,
        // so `/summary` is never read as a transaction id.
        .route(
            "/v1/transactions",
            get(transactions::handler::list).post(transactions::handler::create),
        )
        .route(
            "/v1/transactions/summary",
            get(transactions::handler::summary),
        )
        .route(
            "/v1/transactions/export",
            get(transactions::handler::export),
        )
        .route(
            "/v1/transactions/bulk",
            post(transactions::handler::bulk_create),
        )
        .route(
            "/v1/transactions/import/csv",
            post(transactions::handler::import_csv),
        )
        // Step one for a spreadsheet: read on the server, never in the
        // browser (D111). Answers the shape a parsed CSV has.
        .route(
            "/v1/transactions/import/xlsx",
            post(transactions::handler::import_xlsx),
        )
        // A statement that is a picture rather than a table. Answers 202
        // and a job id; the ladder runs in a task (AI-4, AI-6).
        .route(
            "/v1/transactions/import",
            post(transactions::handler::import_statement),
        )
        // `/v1/transactions/import/map-columns` waits on the AI service, so
        // it lives in `ai_routes` (D118).
        .route(
            "/v1/transactions/import/{job_id}",
            get(transactions::handler::import_job),
        )
        .route(
            "/v1/transactions/bulk-update",
            post(transactions::handler::bulk_update),
        )
        .route(
            "/v1/transactions/bulk-delete",
            post(transactions::handler::bulk_delete),
        )
        .route(
            "/v1/transactions/tidy-names",
            get(transactions::handler::tidy_names_preview)
                .post(transactions::handler::tidy_names_apply),
        )
        .route(
            "/v1/transactions/{id}",
            get(transactions::handler::get)
                .patch(transactions::handler::update)
                .delete(transactions::handler::delete),
        )
        .route(
            "/v1/transactions/{id}/history",
            get(transactions::handler::history),
        )
        .route(
            "/v1/transactions/{id}/debts",
            get(debts::handler::for_transaction),
        )
        .route(
            "/v1/transactions/{id}/items",
            get(transactions::handler::list_items).post(transactions::handler::add_item),
        )
        .route(
            "/v1/transactions/{id}/items/categorize",
            post(transactions::handler::categorize_items),
        )
        .route(
            "/v1/transactions/{id}/items/{item_id}",
            axum::routing::put(transactions::handler::replace_item)
                .delete(transactions::handler::delete_item),
        )
        // Chat sessions. Any member: a conversation belongs to the
        // workspace, and a viewer who cannot write can still ask.
        .route(
            "/v1/ai/sessions",
            get(ai::handler::list_sessions).post(ai::handler::create_session),
        )
        .route(
            "/v1/ai/sessions/{id}",
            get(ai::handler::get_session)
                .patch(ai::handler::rename_session)
                .delete(ai::handler::delete_session),
        )
        // A message of files only, stored with no model turn (OEW-135).
        .route("/v1/ai/sessions/{id}/files", post(ai::handler::post_files))
        // The saved card for a receipt confirmed beside the conversation.
        // Admin and above, by its extractor.
        .route("/v1/ai/sessions/{id}/cards", post(ai::handler::post_card))
        // The chat stream and receipt parse wait on the AI service, so they
        // live in `ai_routes` (D118).
        // Receipts waiting for the reader (D95, AI-12).
        .route(
            "/v1/receipts/pending",
            post(receipts::handler::queue_receipt),
        )
        .route("/v1/receipts/jobs", get(receipts::handler::list_jobs))
        .route("/v1/receipts/notices", get(receipts::handler::notices))
        .route(
            "/v1/receipts/notices/seen",
            post(receipts::handler::mark_seen),
        )
        // Agent settings. Read by any member, written by admin and above:
        // custom instructions reach every future turn's prompt (CHAT-10).
        .route(
            "/v1/ai/settings",
            get(ai::handler::get_settings).patch(ai::handler::update_settings),
        )
        // Telegram (D83 to D86). The member's own link in the token's
        // workspace; the bot itself is reached by long polling, not by a
        // route (D84).
        .route("/v1/integrations/telegram", get(telegram::handler::status))
        .route(
            "/v1/integrations/telegram/link-token",
            post(telegram::handler::link_token),
        )
        .route(
            "/v1/integrations/telegram/unlink",
            post(telegram::handler::unlink),
        )
        // Files. Bytes travel as base64 inside the envelope; no signed
        // object-storage URL exists anywhere (D23, VLT-3).
        .route(
            "/v1/vault/files",
            get(vault::handler::list).post(vault::handler::begin),
        )
        .route(
            "/v1/vault/files/{id}",
            get(vault::handler::get_file)
                .patch(vault::handler::update)
                .delete(vault::handler::delete_file),
        )
        .route(
            "/v1/vault/files/{id}/thumbnail",
            get(vault::handler::thumbnail),
        )
        .route(
            "/v1/vault/files/{id}/chunks/{index}",
            get(vault::handler::get_chunk).put(vault::handler::put_chunk),
        )
        .route(
            "/v1/vault/files/{id}/complete",
            post(vault::handler::complete),
        )
        // Inside OWE1, so it reads the plaintext (AUTH-4).
        .layer(axum::middleware::from_fn(
            auth::workspace_param::reject_workspace_id,
        ))
        // The two routes whose job is to name a workspace, outside that
        // layer. Switching names the one to switch into, checked against the
        // membership row (NOT_A_MEMBER). A tool call from the AI service
        // states who it acts for, checked against the membership row too (D4,
        // CHAT-4); it is internal, gated by the service key and never routable
        // from the internet (OPS-6).
        .route(
            "/v1/auth/switch-workspace",
            post(auth::handler::switch_workspace),
        )
        .route(
            "/v1/internal/tools/execute",
            post(ai::handler::execute_tool),
        )
        .layer(axum::middleware::from_fn_with_state(
            state,
            owe1::middleware::owe1_layer,
        ))
}

/// The protected routes that wait on the AI service before they answer.
///
/// Sealed and checked exactly like `protected_routes`; only their timeout
/// differs (D118).
fn ai_routes(state: AppState) -> Router<AppState> {
    Router::new()
        // One chat turn, answered as server-sent events. Any member: a
        // viewer who cannot write can still ask.
        .route("/v1/ai/chat/stream", post(ai::handler::chat_stream))
        // A receipt the user uploaded, read and checked. Persists nothing
        // (AI-1, AI-2). The bytes are already in the vault; the body names
        // the file, because a receipt does not fit in one (D23, SEC-18).
        .route("/v1/ai/receipt/parse", post(ai::handler::parse_receipt))
        .route(
            "/v1/transactions/import/map-columns",
            post(transactions::handler::map_columns),
        )
        .layer(axum::middleware::from_fn(
            auth::workspace_param::reject_workspace_id,
        ))
        .layer(axum::middleware::from_fn_with_state(
            state,
            owe1::middleware::owe1_layer,
        ))
}

/// What a route that waits on the AI service may spend around that wait:
/// reading the file, the session handshake, the usage row.
const AI_ROUTE_MARGIN: Duration = Duration::from_secs(5);

/// The request timeout bounds every route but the ones that wait on the AI
/// service, which get that service's own bound plus a margin (SEC-19, D118).
///
/// The layer bounds producing a response. A stream's body is bounded by the
/// stream itself (`ai::stream::pump`), never by this.
fn with_timeouts<S: Clone + Send + Sync + 'static>(
    ordinary: Router<S>,
    ai: Router<S>,
    request_timeout: Duration,
    ai_request_timeout: Duration,
) -> Router<S> {
    ordinary
        .layer(TimeoutLayer::with_status_code(
            StatusCode::REQUEST_TIMEOUT,
            request_timeout,
        ))
        .merge(ai.layer(TimeoutLayer::with_status_code(
            StatusCode::REQUEST_TIMEOUT,
            ai_request_timeout + AI_ROUTE_MARGIN,
        )))
}

/// Store one snapshot of every exchange rate per UTC day (D44, D96).
///
/// In-process rather than a worker service: one loop on a fixed tick, its
/// state in rows, so a restart loses nothing (D10). It looks every hour but
/// calls the source only when today's snapshot is missing, and at most
/// three times a day, because the free plan allows 100 calls a month and a
/// source that keeps failing must not spend them. The first look is
/// immediate, so a fresh deployment has rates without waiting a day.
fn spawn_rate_refresher(state: AppState) {
    const ATTEMPTS_PER_DAY: u32 = 3;

    tokio::spawn(async move {
        let mut ticker = tokio::time::interval(Duration::from_secs(60 * 60));
        let mut attempts: (chrono::NaiveDate, u32) = (chrono::NaiveDate::MIN, 0);

        loop {
            ticker.tick().await;

            let today = chrono::Utc::now().date_naive();
            if attempts.0 != today {
                attempts = (today, 0);
            }
            if attempts.1 >= ATTEMPTS_PER_DAY {
                continue;
            }

            match fx::service::refresh_cache(&state.db, &state.rates, today).await {
                Ok(fx::service::Refresh::Disabled) => {
                    tracing::warn!("rate cache: FX_ACCESS_KEY is not set, no rates fetched");
                    // Said once a day, not once an hour.
                    attempts.1 = ATTEMPTS_PER_DAY;
                }
                Ok(fx::service::Refresh::AlreadyFresh) => {
                    tracing::debug!(%today, "rate cache: today's snapshot already stored");
                }
                Ok(fx::service::Refresh::Stored { date, written }) => {
                    attempts.1 += 1;
                    tracing::info!(%date, written, "rate cache refreshed");
                }
                // A rate source that is down is not a reason to stop the
                // loop: the resolution ladder has a step for exactly this.
                Ok(fx::service::Refresh::Unavailable) => {
                    attempts.1 += 1;
                    tracing::warn!(attempt = attempts.1, "rate cache: source did not answer");
                }
                Err(error) => {
                    attempts.1 += 1;
                    tracing::warn!(%error, "rate cache refresh failed");
                }
            }
        }
    });
}

/// Drop the budgets of turns that have ended and challenges nobody
/// answered, for the same reason the sessions are swept.
/// Drop MCP minute windows and challenges that have aged out.
fn spawn_mcp_sweeper(budget: mcp::budget::McpBudget) {
    tokio::spawn(async move {
        let mut ticker = tokio::time::interval(Duration::from_secs(60));
        loop {
            ticker.tick().await;
            budget.sweep(owe1::session::now_secs());
        }
    });
}

fn spawn_turn_sweeper(turns: ai::turns::TurnStore) {
    tokio::spawn(async move {
        let mut ticker = tokio::time::interval(Duration::from_secs(60));
        loop {
            ticker.tick().await;
            let removed = turns.sweep(owe1::session::now_secs());
            if removed > 0 {
                tracing::debug!(removed, "swept chat turn budgets");
            }
        }
    });
}

/// Drop expired crypto sessions so memory tracks live sessions rather than
/// every session ever opened.
fn spawn_session_sweeper(sessions: SessionStore) {
    tokio::spawn(async move {
        let mut ticker = tokio::time::interval(Duration::from_secs(300));
        loop {
            ticker.tick().await;
            let removed = sessions.sweep(owe1::session::now_secs());
            if removed > 0 {
                tracing::debug!(removed, live = sessions.len(), "swept crypto sessions");
            }
        }
    });
}

/// Unknown path. Returns the standard envelope so a client never has to
/// special-case a bodiless 404.
async fn not_found(request: Request<axum::body::Body>) -> ApiError {
    ApiError::new(AppError::NotFound, RequestId::from_request(&request).0)
}

/// The span every request is logged under.
///
/// A struct rather than a closure because the body type at this point in the
/// stack depends on the layers above, and a closure cannot be generic over it.
///
/// Deliberately absent from the span: headers and body. Neither is ever
/// logged (OPS-3).
#[derive(Clone, Copy)]
struct RequestSpan;

impl<B> MakeSpan<B> for RequestSpan {
    fn make_span(&mut self, request: &Request<B>) -> tracing::Span {
        let request_id = request
            .headers()
            .get("x-request-id")
            .and_then(|value| value.to_str().ok())
            .unwrap_or("unknown");

        tracing::info_span!(
            "request",
            method = %request.method(),
            path = %request.uri().path(),
            request_id = %request_id,
        )
    }
}

fn init_tracing(env: AppEnv) {
    let filter = EnvFilter::try_from_default_env()
        .unwrap_or_else(|_| EnvFilter::new("oewang_server=debug,tower_http=info,info"));

    let registry = tracing_subscriber::registry().with(filter);

    match env {
        // Structured JSON in production, so a log pipeline can index it.
        AppEnv::Production => registry
            .with(tracing_subscriber::fmt::layer().json())
            .init(),
        AppEnv::Development => registry
            .with(tracing_subscriber::fmt::layer().with_target(false))
            .init(),
    }
}

async fn shutdown_signal() {
    let ctrl_c = async {
        tokio::signal::ctrl_c().await.ok();
    };

    #[cfg(unix)]
    let terminate = async {
        if let Ok(mut signal) =
            tokio::signal::unix::signal(tokio::signal::unix::SignalKind::terminate())
        {
            signal.recv().await;
        }
    };

    #[cfg(not(unix))]
    let terminate = std::future::pending::<()>();

    tokio::select! {
        _ = ctrl_c => {},
        _ = terminate => {},
    }

    tracing::info!("shutdown signal received, draining");
    // Give in-flight requests the same budget a request itself has.
    tokio::time::sleep(Duration::from_millis(50)).await;
}

#[cfg(test)]
mod tests {
    use axum::body::Body;
    use tower::ServiceExt;

    use super::*;

    /// A handler slower than the request timeout and faster than the AI one.
    async fn slow() -> &'static str {
        tokio::time::sleep(Duration::from_millis(300)).await;
        "ok"
    }

    async fn status(path: &str) -> StatusCode {
        let app = with_timeouts(
            Router::new().route("/v1/wallets", get(slow)),
            Router::new().route("/v1/ai/receipt/parse", get(slow)),
            Duration::from_millis(100),
            Duration::from_secs(1),
        );
        app.oneshot(Request::get(path).body(Body::empty()).unwrap())
            .await
            .unwrap()
            .status()
    }

    /// D118
    #[tokio::test]
    async fn should_not_cut_an_ai_route_at_the_request_timeout() {
        assert_eq!(status("/v1/ai/receipt/parse").await, StatusCode::OK);
    }

    /// SEC-19
    #[tokio::test]
    async fn should_still_cut_an_ordinary_route_at_the_request_timeout() {
        assert_eq!(status("/v1/wallets").await, StatusCode::REQUEST_TIMEOUT);
    }
}
