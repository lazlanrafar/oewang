//! Service tests for the ledger.
//!
//! The balance arithmetic itself is unit-tested in `oewang_domain::ledger`
//! without a database. What is tested here is the part that only a database
//! can answer: that the row, the balances and the audit entry commit
//! together, that a reversal is exact, and that two concurrent writes
//! against one wallet produce the exact final balance.

use chrono::{DateTime, TimeZone, Utc};
use oewang_domain::{ledger::TransactionType, AppError};
use rust_decimal::Decimal;
use sqlx::PgPool;

use crate::{
    audit::Actor,
    transactions::service::{self, Page, SortField, SortOrder, TransactionInput},
};

/// The configured ceiling, out of the way of these tests: what they
/// are about is the bytes and the rows, not the daily allowance (SEC-18).
const UPLOADS_PER_DAY: i64 = 200;
use crate::transactions::service::IMPORT_LIMIT;
use oewang_domain::files::MAX_FILE_BYTES;

const WORKSPACE: &str = "ws_test";
const USER: &str = "usr_test";

fn actor() -> Actor<'static> {
    Actor::web(WORKSPACE, USER)
}

fn decimal(value: &str) -> Decimal {
    value.parse().unwrap()
}

fn day(day: u32) -> DateTime<Utc> {
    Utc.with_ymd_and_hms(2026, 11, day, 9, 0, 0).unwrap()
}

async fn fixture(pool: &PgPool, currency: &str) {
    sqlx::query(
        "INSERT INTO users (id, email, password_hash) VALUES ($1, 'test@example.com', 'x')",
    )
    .bind(USER)
    .execute(pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO workspaces (id, name, slug, currency_code) VALUES ($1, 'Test', 'test', $2)",
    )
    .bind(WORKSPACE)
    .bind(currency)
    .execute(pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO user_workspaces (id, workspace_id, user_id, role)
         VALUES ('m_test', $1, $2, 'owner')",
    )
    .bind(WORKSPACE)
    .bind(USER)
    .execute(pool)
    .await
    .unwrap();
}

async fn wallet(pool: &PgPool, id: &str, currency: &str) -> String {
    sqlx::query(
        "INSERT INTO wallets (id, workspace_id, name, currency_code) VALUES ($1, $2, $1, $3)",
    )
    .bind(id)
    .bind(WORKSPACE)
    .bind(currency)
    .execute(pool)
    .await
    .unwrap();
    id.to_string()
}

async fn category(pool: &PgPool, id: &str, kind: &str) -> String {
    sqlx::query("INSERT INTO categories (id, workspace_id, name, type) VALUES ($1, $2, $1, $3)")
        .bind(id)
        .bind(WORKSPACE)
        .bind(kind)
        .execute(pool)
        .await
        .unwrap();
    id.to_string()
}

async fn cache_rate(pool: &PgPool, base: &str, quote: &str, date: &str, rate: &str) {
    sqlx::query(
        "INSERT INTO exchange_rates (id, base_code, quote_code, date, rate)
         VALUES ($1, $2, $3, $4::date, $5::numeric)",
    )
    .bind(cuid2::create_id())
    .bind(base)
    .bind(quote)
    .bind(date)
    .bind(rate)
    .execute(pool)
    .await
    .unwrap();
}

async fn balance(pool: &PgPool, wallet_id: &str) -> Decimal {
    sqlx::query_scalar::<_, Decimal>("SELECT balance FROM wallets WHERE id = $1")
        .bind(wallet_id)
        .fetch_one(pool)
        .await
        .unwrap()
}

async fn audit_actions(pool: &PgPool, entity_id: &str) -> Vec<String> {
    sqlx::query_scalar::<_, String>(
        "SELECT action FROM audit_logs WHERE workspace_id = $1 AND entity_id = $2
         ORDER BY created_at, id",
    )
    .bind(WORKSPACE)
    .bind(entity_id)
    .fetch_all(pool)
    .await
    .unwrap()
}

fn expense<'a>(wallet_id: &'a str, amount: &str) -> TransactionInput<'a> {
    TransactionInput {
        kind: TransactionType::Expense,
        wallet_id,
        to_wallet_id: None,
        category_id: None,
        amount: decimal(amount),
        to_amount: None,
        original_amount: None,
        original_currency_code: None,
        exchange_rate: None,
        requested_base_rate: None,
        date: day(2),
        name: Some("Lunch"),
        description: None,
        attachment_ids: None,
    }
}

// ------------------------------------------------------------------ create

#[sqlx::test(migrations = "../../migrations")]
async fn should_move_the_balance_for_each_type(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    let bank = wallet(&pool, "w_bank", "IDR").await;

    service::create(&pool, actor(), expense(&cash, "50000"))
        .await
        .unwrap();
    assert_eq!(balance(&pool, &cash).await, decimal("-50000"));

    service::create(
        &pool,
        actor(),
        TransactionInput {
            kind: TransactionType::Income,
            amount: decimal("9500000"),
            ..expense(&bank, "0")
        },
    )
    .await
    .unwrap();
    assert_eq!(balance(&pool, &bank).await, decimal("9500000"));

    service::create(
        &pool,
        actor(),
        TransactionInput {
            kind: TransactionType::Transfer,
            to_wallet_id: Some(&cash),
            to_amount: Some(decimal("100000")),
            amount: decimal("100000"),
            ..expense(&bank, "0")
        },
    )
    .await
    .unwrap();

    assert_eq!(balance(&pool, &bank).await, decimal("9400000"));
    assert_eq!(balance(&pool, &cash).await, decimal("50000"));
}

/// A same-currency transfer moves one amount: a different `to_amount`
/// would credit money from nowhere, and a stale one (the AI tool keeps the
/// old value when only `amount` changes) would make money disappear.
#[sqlx::test(migrations = "../../migrations")]
async fn should_move_one_amount_on_a_same_currency_transfer(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    let bank = wallet(&pool, "w_bank", "IDR").await;
    let transfer = |amount: &str, to_amount: &str| TransactionInput {
        kind: TransactionType::Transfer,
        to_wallet_id: Some(&cash),
        to_amount: Some(decimal(to_amount)),
        amount: decimal(amount),
        ..expense(&bank, "0")
    };

    let row = service::create(&pool, actor(), transfer("100000", "150000"))
        .await
        .unwrap();
    assert_eq!(row.to_amount, Some(decimal("100000")));
    assert_eq!(balance(&pool, &bank).await, decimal("-100000"));
    assert_eq!(balance(&pool, &cash).await, decimal("100000"));

    service::update(&pool, actor(), &row.id, transfer("150000", "100000"), None)
        .await
        .unwrap();
    assert_eq!(balance(&pool, &bank).await, decimal("-150000"));
    assert_eq!(balance(&pool, &cash).await, decimal("150000"));
}

/// OPS-1
#[sqlx::test(migrations = "../../migrations")]
async fn should_write_the_audit_row_in_the_same_transaction(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;

    let row = service::create(&pool, actor(), expense(&cash, "50000"))
        .await
        .unwrap();

    assert_eq!(
        audit_actions(&pool, &row.id).await,
        vec!["transaction.created"]
    );
    assert_eq!(row.source, "web", "the surface is recorded, not assumed");
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_leave_no_trace_when_a_create_is_refused(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;

    // A wallet from nowhere: the row is refused before anything is written.
    let error = service::create(&pool, actor(), expense("w_ghost", "50000"))
        .await
        .unwrap_err();
    assert!(matches!(error, AppError::WalletNotFound), "{error:?}");

    assert_eq!(balance(&pool, &cash).await, Decimal::ZERO);
    let total: i64 = sqlx::query_scalar("SELECT count(*) FROM audit_logs")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(total, 0);
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_a_category_from_another_workspace(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    sqlx::query(
        "INSERT INTO workspaces (id, name, slug, currency_code)
         VALUES ('ws_other', 'Other', 'other', 'IDR')",
    )
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query(
        "INSERT INTO categories (id, workspace_id, name, type)
         VALUES ('c_theirs', 'ws_other', 'Food', 'expense')",
    )
    .execute(&pool)
    .await
    .unwrap();

    let error = service::create(
        &pool,
        actor(),
        TransactionInput {
            category_id: Some("c_theirs"),
            ..expense(&cash, "1000")
        },
    )
    .await
    .unwrap_err();

    assert!(matches!(error, AppError::CategoryNotFound), "{error:?}");
}

// ----------------------------------------------------------- multicurrency

/// The worked example from docs/data-model.md: USD 50 from the USD wallet in
/// an IDR workspace, converted once at write time.
#[sqlx::test(migrations = "../../migrations")]
async fn should_store_the_base_amount_in_the_workspace_currency(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let wise = wallet(&pool, "w_wise", "USD").await;
    cache_rate(&pool, "USD", "IDR", "2026-11-02", "16250").await;

    let row = service::create(&pool, actor(), expense(&wise, "50"))
        .await
        .unwrap();

    assert_eq!(row.amount, decimal("50.0000"), "the wallet's own currency");
    assert_eq!(row.base_amount, decimal("812500.0000"), "for reporting");
    assert_eq!(row.base_rate, decimal("16250.00000000"));
    assert_eq!(row.base_rate_source, "live");
    assert_eq!(
        balance(&pool, &wise).await,
        decimal("-50"),
        "the balance moves in USD"
    );
}

/// The other worked example: USD 50 paid from the IDR wallet. The entry
/// currency differed, so the three foreign columns are filled.
#[sqlx::test(migrations = "../../migrations")]
async fn should_keep_what_the_user_typed_when_the_entry_currency_differed(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let bca = wallet(&pool, "w_bca", "IDR").await;

    let row = service::create(
        &pool,
        actor(),
        TransactionInput {
            amount: decimal("812500"),
            original_amount: Some(decimal("50")),
            original_currency_code: Some("usd"),
            exchange_rate: Some(decimal("16250")),
            ..expense(&bca, "0")
        },
    )
    .await
    .unwrap();

    assert_eq!(row.amount, decimal("812500.0000"));
    assert_eq!(row.original_amount, Some(decimal("50.0000")));
    assert_eq!(row.original_currency_code.as_deref(), Some("USD"));
    assert_eq!(
        row.base_rate_source, "same",
        "the wallet is already the workspace currency"
    );
    assert_eq!(row.base_amount, decimal("812500.0000"));
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_a_foreign_entry_whose_arithmetic_does_not_hold(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let bca = wallet(&pool, "w_bca", "IDR").await;

    let error = service::create(
        &pool,
        actor(),
        TransactionInput {
            amount: decimal("800000"),
            original_amount: Some(decimal("50")),
            original_currency_code: Some("USD"),
            exchange_rate: Some(decimal("16250")),
            ..expense(&bca, "0")
        },
    )
    .await
    .unwrap_err();

    assert!(matches!(error, AppError::Validation(_)), "{error:?}");
}

/// Every step of the resolution ladder, in order (TXN-22, D43).
#[sqlx::test(migrations = "../../migrations")]
async fn should_walk_every_step_of_the_rate_ladder(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let idr = wallet(&pool, "w_idr", "IDR").await;
    let usd = wallet(&pool, "w_usd", "USD").await;

    // 1. Same currency: rate one, nothing looked up.
    let same = service::create(&pool, actor(), expense(&idr, "1000"))
        .await
        .unwrap();
    assert_eq!(same.base_rate_source, "same");
    assert_eq!(same.base_rate, decimal("1.00000000"));

    // 5. Nothing at all: refused, and the form asks for a rate.
    let nothing = service::create(&pool, actor(), expense(&usd, "50"))
        .await
        .unwrap_err();
    assert!(
        matches!(nothing, AppError::FxRateUnavailable),
        "{nothing:?}"
    );

    // 2. The request: the rate the user confirmed wins over any lookup.
    let requested = service::create(
        &pool,
        actor(),
        TransactionInput {
            requested_base_rate: Some(decimal("16000")),
            ..expense(&usd, "50")
        },
    )
    .await
    .unwrap();
    assert_eq!(requested.base_rate_source, "user");
    assert_eq!(requested.base_amount, decimal("800000.0000"));

    // 3. The source's rate for the day, read from where it was cached.
    cache_rate(&pool, "USD", "IDR", "2026-11-02", "16250").await;
    let live = service::create(&pool, actor(), expense(&usd, "50"))
        .await
        .unwrap();
    assert_eq!(live.base_rate_source, "live");
    assert_eq!(live.base_amount, decimal("812500.0000"));

    // 4. The source is down and the day has no rate: the newest one, marked.
    let stale = service::create(
        &pool,
        actor(),
        TransactionInput {
            date: day(5),
            ..expense(&usd, "50")
        },
    )
    .await
    .unwrap();
    assert_eq!(stale.base_rate_source, "cache");
    assert_eq!(
        stale.base_rate_date.to_string(),
        "2026-11-02",
        "the row records how old the rate it used was"
    );
}

/// The daily snapshot stores every currency against the source's base
/// (EUR on the free plan), so a pair the cache never held directly is read
/// through it: IDR per USD is (IDR per EUR) / (USD per EUR) (D96).
#[sqlx::test(migrations = "../../migrations")]
async fn should_read_a_pair_through_the_snapshot_base(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let usd = wallet(&pool, "w_usd", "USD").await;
    cache_rate(&pool, "EUR", "EUR", "2026-11-02", "1").await;
    cache_rate(&pool, "EUR", "USD", "2026-11-02", "1.12").await;
    cache_rate(&pool, "EUR", "IDR", "2026-11-02", "20000").await;

    let row = service::create(&pool, actor(), expense(&usd, "50"))
        .await
        .unwrap();
    assert_eq!(row.base_rate_source, "live");
    assert_eq!(row.base_rate, decimal("17857.14285714"));
    assert_eq!(row.base_amount, decimal("892857.1429"));

    // A later day with no snapshot falls back to the newest one, marked.
    let stale = service::create(
        &pool,
        actor(),
        TransactionInput {
            date: day(5),
            ..expense(&usd, "50")
        },
    )
    .await
    .unwrap();
    assert_eq!(stale.base_rate_source, "cache");
    assert_eq!(stale.base_rate, decimal("17857.14285714"));
    assert_eq!(stale.base_rate_date.to_string(), "2026-11-02");
}

/// The free plan allows 100 calls a month, so the daily job must not call
/// the source for a day it already has, however often the process restarts.
#[sqlx::test(migrations = "../../migrations")]
async fn should_not_call_the_rate_source_for_a_day_already_stored(pool: PgPool) {
    use crate::fx::service::{refresh_cache, Refresh};
    use oewang_clients::RatesClient;

    let today = day(2).date_naive();
    // An unreachable host: if the job called it, the answer would be
    // `Unavailable`, not `AlreadyFresh`.
    let keyed = RatesClient::new("http://rates.invalid".into(), Some("k".into()));
    let keyless = RatesClient::new("http://rates.invalid".into(), None);

    assert_eq!(
        refresh_cache(&pool, &keyless, today).await.unwrap(),
        Refresh::Disabled
    );
    assert_eq!(
        refresh_cache(&pool, &keyed, today).await.unwrap(),
        Refresh::Unavailable
    );

    cache_rate(&pool, "EUR", "EUR", "2026-11-02", "1").await;
    assert_eq!(
        refresh_cache(&pool, &keyed, today).await.unwrap(),
        Refresh::AlreadyFresh
    );
}

/// The rates list reads the newest snapshot on or before a day and states
/// every currency in the workspace's own (FX-1, D96).
/// FX-2
#[sqlx::test(migrations = "../../migrations")]
async fn should_list_a_snapshot_against_the_workspace_currency(pool: PgPool) {
    use crate::fx::service::list_rates;
    use oewang_db::repositories::fx::{SnapshotFilters, SnapshotSort};
    use oewang_domain::Page;

    fixture(&pool, "IDR").await;
    for (date, usd) in [("2026-11-02", "1.12"), ("2026-11-05", "1.10")] {
        cache_rate(&pool, "EUR", "EUR", date, "1").await;
        cache_rate(&pool, "EUR", "USD", date, usd).await;
        cache_rate(&pool, "EUR", "IDR", date, "20000").await;
    }

    let newest = SnapshotFilters::default();
    let (home, rows, total) = list_rates(
        &pool,
        WORKSPACE,
        &newest,
        SnapshotSort::CodeAsc,
        Page::new(None, None),
    )
    .await
    .unwrap();
    assert_eq!(home, "IDR");
    assert_eq!(total, 2, "the home currency is not listed against itself");
    assert_eq!(rows[0].currency_code, "EUR");
    assert_eq!(rows[1].currency_code, "USD");
    assert_eq!(rows[1].rate, decimal("18181.81818182"));
    assert_eq!(rows[1].inverse, decimal("0.00005500"));
    assert_eq!(rows[1].date.to_string(), "2026-11-05");

    let earlier = SnapshotFilters {
        search: Some("us"),
        on_or_before: Some(day(3).date_naive()),
    };
    let (_, rows, total) = list_rates(
        &pool,
        WORKSPACE,
        &earlier,
        SnapshotSort::CodeAsc,
        Page::new(None, None),
    )
    .await
    .unwrap();
    assert_eq!(total, 1);
    assert_eq!(rows[0].rate, decimal("17857.14285714"));
    assert_eq!(rows[0].date.to_string(), "2026-11-02");

    // The pickers' list: the newest snapshot, the home currency first at one.
    let (_, all) = crate::fx::service::list_currencies(&pool, WORKSPACE)
        .await
        .unwrap();
    let codes: Vec<_> = all.iter().map(|row| row.currency_code.as_str()).collect();
    assert_eq!(codes, ["IDR", "EUR", "USD"]);
    assert_eq!(all[0].rate, Decimal::ONE);
    assert_eq!(all[2].rate, decimal("18181.81818182"));
}

/// What the PRD promises about history: today's rate moving does not move
/// yesterday's total, because the conversion already happened (TXN-19).
#[sqlx::test(migrations = "../../migrations")]
async fn should_not_move_a_historical_total_when_todays_rate_changes(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let usd = wallet(&pool, "w_usd", "USD").await;
    cache_rate(&pool, "USD", "IDR", "2026-11-02", "16250").await;

    service::create(&pool, actor(), expense(&usd, "50"))
        .await
        .unwrap();

    let before = total_expense(&pool).await;

    // The rate doubles overnight.
    sqlx::query("UPDATE exchange_rates SET rate = 32500 WHERE date = '2026-11-02'")
        .execute(&pool)
        .await
        .unwrap();

    assert_eq!(
        total_expense(&pool).await,
        before,
        "a report is a plain sum of base_amount"
    );
}

async fn total_expense(pool: &PgPool) -> Decimal {
    let (by_type, _) = service::summary(pool, WORKSPACE, &Default::default())
        .await
        .unwrap();
    by_type
        .into_iter()
        .find(|row| row.r#type == "expense")
        .map(|row| row.total)
        .unwrap_or_default()
}

/// OEW-154: the summary adds up per wallet and per trimmed note, so a
/// client never sums money itself (D27).
#[sqlx::test(migrations = "../../migrations")]
async fn should_total_the_summary_by_wallet_and_by_note(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    let bank = wallet(&pool, "w_bank", "IDR").await;
    for input in [
        expense(&cash, "50000"),
        TransactionInput {
            name: Some(" Lunch "),
            ..expense(&bank, "20000")
        },
        TransactionInput {
            name: None,
            ..expense(&cash, "5000")
        },
    ] {
        service::create(&pool, actor(), input).await.unwrap();
    }

    let (by_wallet, by_note) =
        service::summary_by_wallet_and_note(&pool, WORKSPACE, &Default::default())
            .await
            .unwrap();

    let wallets: Vec<_> = by_wallet
        .iter()
        .map(|row| {
            (
                row.wallet_id.as_str(),
                row.r#type.as_str(),
                row.total,
                row.amount,
                row.count,
            )
        })
        .collect();
    assert_eq!(
        wallets,
        [
            ("w_cash", "expense", decimal("55000"), decimal("55000"), 2),
            ("w_bank", "expense", decimal("20000"), decimal("20000"), 1),
        ]
    );

    let notes: Vec<_> = by_note
        .iter()
        .map(|row| (row.note.as_str(), row.total, row.count))
        .collect();
    assert_eq!(
        notes,
        [("Lunch", decimal("70000"), 2), ("", decimal("5000"), 1)],
        "a padded note groups with its trimmed self, no note is the empty string"
    );
}

// ------------------------------------------------------------------ update

/// TXN-4
#[sqlx::test(migrations = "../../migrations")]
async fn should_reverse_the_old_effect_and_apply_the_new_one(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;

    let row = service::create(&pool, actor(), expense(&cash, "50000"))
        .await
        .unwrap();
    assert_eq!(balance(&pool, &cash).await, decimal("-50000"));

    service::update(&pool, actor(), &row.id, expense(&cash, "87500"), None)
        .await
        .unwrap();

    assert_eq!(
        balance(&pool, &cash).await,
        decimal("-87500"),
        "not -137500: the old effect was reversed, not stacked on"
    );
}

/// All nine transitions, plus a changed wallet, against a real database.
#[sqlx::test(migrations = "../../migrations")]
async fn should_recompute_every_type_transition(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let a = wallet(&pool, "w_a", "IDR").await;
    let b = wallet(&pool, "w_b", "IDR").await;

    let types = [
        TransactionType::Expense,
        TransactionType::Income,
        TransactionType::Transfer,
    ];

    for from in types {
        for to in types {
            // A fresh pair of balances per case, so each one is read alone.
            sqlx::query("UPDATE wallets SET balance = 0")
                .execute(&pool)
                .await
                .unwrap();

            let make = |kind: TransactionType, amount: &str| TransactionInput {
                kind,
                to_wallet_id: matches!(kind, TransactionType::Transfer).then_some(b.as_str()),
                to_amount: matches!(kind, TransactionType::Transfer).then(|| decimal(amount)),
                amount: decimal(amount),
                ..expense(&a, "0")
            };

            let row = service::create(&pool, actor(), make(from, "50000"))
                .await
                .unwrap();
            service::update(&pool, actor(), &row.id, make(to, "87500"), None)
                .await
                .unwrap();

            let (expected_a, expected_b) = match to {
                TransactionType::Expense => (decimal("-87500"), Decimal::ZERO),
                TransactionType::Income => (decimal("87500"), Decimal::ZERO),
                TransactionType::Transfer => (decimal("-87500"), decimal("87500")),
            };

            assert_eq!(
                balance(&pool, &a).await,
                expected_a,
                "{from:?} -> {to:?} on the source"
            );
            assert_eq!(
                balance(&pool, &b).await,
                expected_b,
                "{from:?} -> {to:?} on the target"
            );

            service::delete(&pool, actor(), &row.id).await.unwrap();
        }
    }
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_follow_a_transaction_that_moves_to_another_wallet(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let a = wallet(&pool, "w_a", "IDR").await;
    let b = wallet(&pool, "w_b", "IDR").await;

    let row = service::create(&pool, actor(), expense(&a, "50000"))
        .await
        .unwrap();
    service::update(&pool, actor(), &row.id, expense(&b, "50000"), None)
        .await
        .unwrap();

    assert_eq!(
        balance(&pool, &a).await,
        Decimal::ZERO,
        "the first wallet is made whole"
    );
    assert_eq!(balance(&pool, &b).await, decimal("-50000"));
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_record_before_and_after_on_an_update(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;

    let row = service::create(&pool, actor(), expense(&cash, "50000"))
        .await
        .unwrap();
    service::update(&pool, actor(), &row.id, expense(&cash, "87500"), None)
        .await
        .unwrap();

    let entry: (Option<serde_json::Value>, Option<serde_json::Value>) = sqlx::query_as(
        "SELECT before, after FROM audit_logs WHERE entity_id = $1 AND action = 'transaction.updated'",
    )
    .bind(&row.id)
    .fetch_one(&pool)
    .await
    .unwrap();

    assert_eq!(entry.0.unwrap()["amount"], serde_json::json!("50000.0000"));
    assert_eq!(entry.1.unwrap()["amount"], serde_json::json!("87500.0000"));
}

// ------------------------------------------------------------------ delete

/// TXN-5
#[sqlx::test(migrations = "../../migrations")]
async fn should_reverse_the_balance_when_a_transaction_is_deleted(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let a = wallet(&pool, "w_a", "IDR").await;
    let b = wallet(&pool, "w_b", "IDR").await;

    let transfer = service::create(
        &pool,
        actor(),
        TransactionInput {
            kind: TransactionType::Transfer,
            to_wallet_id: Some(&b),
            to_amount: Some(decimal("50000")),
            amount: decimal("50000"),
            ..expense(&a, "0")
        },
    )
    .await
    .unwrap();

    service::delete(&pool, actor(), &transfer.id).await.unwrap();

    assert_eq!(balance(&pool, &a).await, Decimal::ZERO);
    assert_eq!(balance(&pool, &b).await, Decimal::ZERO);
    assert!(matches!(
        service::find(&pool, WORKSPACE, &transfer.id)
            .await
            .unwrap_err(),
        AppError::TransactionNotFound
    ));
    assert_eq!(
        audit_actions(&pool, &transfer.id).await,
        vec!["transaction.created", "transaction.deleted"]
    );
}

// ------------------------------------------------------------- concurrency

/// Two parallel creates against one wallet give the exact final balance.
///
/// The balance moves by a bound delta on a locked row, never by writing a
/// total that was read a moment ago, which is the shape that loses a write
/// under concurrency.
/// TXN-6
#[sqlx::test(migrations = "../../migrations")]
async fn should_give_the_exact_balance_when_two_writes_race(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;

    let mut handles = Vec::new();
    for _ in 0..8 {
        let pool = pool.clone();
        let cash = cash.clone();
        handles.push(tokio::spawn(async move {
            service::create(&pool, actor(), expense(&cash, "1000"))
                .await
                .unwrap();
        }));
    }
    for handle in handles {
        handle.await.unwrap();
    }

    assert_eq!(balance(&pool, &cash).await, decimal("-8000"));
}

/// Parallel edits of one row leave the balance the row's final amount says.
///
/// Each edit reverses the amount it read. Read without the row lock, two
/// edits reverse the same old amount and the wallet drifts for good.
/// TXN-4, TXN-6
#[sqlx::test(migrations = "../../migrations")]
async fn should_reverse_the_current_amount_when_two_edits_race(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    let id = service::create(&pool, actor(), expense(&cash, "1000"))
        .await
        .unwrap()
        .id;

    let mut handles = Vec::new();
    for step in 2..10 {
        let (pool, cash, id) = (pool.clone(), cash.clone(), id.clone());
        handles.push(tokio::spawn(async move {
            let amount = format!("{step}000");
            service::update(&pool, actor(), &id, expense(&cash, &amount), None)
                .await
                .unwrap();
        }));
    }
    for handle in handles {
        handle.await.unwrap();
    }

    let amount = service::find(&pool, WORKSPACE, &id).await.unwrap().amount;
    assert_eq!(balance(&pool, &cash).await, -amount);
}

/// Two transfers in opposite directions cannot deadlock, because both lock
/// their wallets in ascending ID order (D13).
/// TXN-6
#[sqlx::test(migrations = "../../migrations")]
async fn should_not_deadlock_on_opposite_transfers(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let a = wallet(&pool, "w_a", "IDR").await;
    let b = wallet(&pool, "w_b", "IDR").await;

    let transfer = |from: String, to: String| {
        let pool = pool.clone();
        tokio::spawn(async move {
            for _ in 0..10 {
                service::create(
                    &pool,
                    actor(),
                    TransactionInput {
                        kind: TransactionType::Transfer,
                        wallet_id: Box::leak(from.clone().into_boxed_str()),
                        to_wallet_id: Some(Box::leak(to.clone().into_boxed_str())),
                        to_amount: Some(decimal("100")),
                        amount: decimal("100"),
                        ..expense("", "0")
                    },
                )
                .await
                .unwrap();
            }
        })
    };

    let one = transfer(a.clone(), b.clone());
    let other = transfer(b.clone(), a.clone());
    one.await.unwrap();
    other.await.unwrap();

    assert_eq!(
        balance(&pool, &a).await,
        Decimal::ZERO,
        "ten each way nets to nothing"
    );
    assert_eq!(balance(&pool, &b).await, Decimal::ZERO);
}

// -------------------------------------------------------------------- bulk

/// Two identical rows in one file are two transactions (two Rp 15,000
/// GOPAY debits on one day); the same file again is all duplicates.
/// TXN-16
#[sqlx::test(migrations = "../../migrations")]
async fn should_skip_a_duplicate_rather_than_fail_the_import(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;

    let rows = || {
        vec![
            expense(&cash, "50000"),
            expense(&cash, "50000"),
            expense(&cash, "87500"),
        ]
    };

    let outcome = service::bulk_create(&pool, actor(), rows(), IMPORT_LIMIT)
        .await
        .unwrap();
    assert_eq!((outcome.created, outcome.duplicates), (3, 0));
    assert!(outcome.skipped.is_empty());

    // A re-imported statement: every row, the repeated one included, is
    // a duplicate rather than a failed statement.
    let again = service::bulk_create(&pool, actor(), rows(), IMPORT_LIMIT)
        .await
        .unwrap();
    assert_eq!((again.created, again.duplicates), (0, 3));
    assert_eq!(balance(&pool, &cash).await, decimal("-187500"));
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_report_a_bad_row_and_commit_the_rest(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;

    let outcome = service::bulk_create(
        &pool,
        actor(),
        vec![
            expense(&cash, "50000"),
            TransactionInput {
                amount: Decimal::ZERO,
                ..expense(&cash, "0")
            },
            expense(&cash, "87500"),
        ],
        IMPORT_LIMIT,
    )
    .await
    .unwrap();

    assert_eq!(outcome.created, 2);
    assert_eq!(outcome.skipped.len(), 1);
    assert_eq!(outcome.skipped[0].index, 1);
    assert_eq!(outcome.skipped[0].code, "AMOUNT_NOT_POSITIVE");
    assert_eq!(balance(&pool, &cash).await, decimal("-137500"));
}

/// An imported row converts at the rate for its own date, not today's, and
/// a row with no rate for its date is skipped and reported (TXN-23, D45).
#[sqlx::test(migrations = "../../migrations")]
async fn should_convert_each_imported_row_at_its_own_dates_rate(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let usd = wallet(&pool, "w_usd", "USD").await;
    cache_rate(&pool, "USD", "IDR", "2026-11-02", "16250").await;
    cache_rate(&pool, "USD", "IDR", "2026-11-03", "16500").await;

    let outcome = service::bulk_create(
        &pool,
        actor(),
        vec![
            TransactionInput {
                date: day(2),
                ..expense(&usd, "10")
            },
            TransactionInput {
                date: day(3),
                ..expense(&usd, "10")
            },
            // No rate was ever cached for this day.
            TransactionInput {
                date: day(4),
                ..expense(&usd, "10")
            },
        ],
        IMPORT_LIMIT,
    )
    .await
    .unwrap();

    assert_eq!(outcome.created, 2);
    assert_eq!(outcome.skipped.len(), 1);
    assert_eq!(
        outcome.skipped[0].code, "FX_RATE_UNAVAILABLE",
        "reported apart from an invalid row, because the fix is a rate backfill"
    );

    let totals: Vec<Decimal> =
        sqlx::query_scalar("SELECT base_amount FROM transactions ORDER BY date")
            .fetch_all(&pool)
            .await
            .unwrap();
    assert_eq!(totals, vec![decimal("162500.0000"), decimal("165000.0000")]);
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_apply_a_bulk_category_change_in_one_transaction(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    let food = category(&pool, "c_food", "expense").await;

    let mut ids = Vec::new();
    for amount in ["1000", "2000", "3000"] {
        ids.push(
            service::create(&pool, actor(), expense(&cash, amount))
                .await
                .unwrap()
                .id,
        );
    }

    let affected = service::bulk_update(&pool, actor(), &ids, Some(&food))
        .await
        .unwrap();
    assert_eq!(affected, 3);

    let (rows, _) = service::list(
        &pool,
        WORKSPACE,
        &Default::default(),
        Default::default(),
        Default::default(),
        Page::new(None, None),
    )
    .await
    .unwrap();

    assert!(rows
        .iter()
        .all(|row| row.category_id.as_deref() == Some(food.as_str())));
    assert_eq!(
        balance(&pool, &cash).await,
        decimal("-6000"),
        "a label change moves no money"
    );
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_reverse_every_balance_on_a_bulk_delete(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;

    let mut ids = Vec::new();
    for amount in ["1000", "2000", "3000"] {
        ids.push(
            service::create(&pool, actor(), expense(&cash, amount))
                .await
                .unwrap()
                .id,
        );
    }
    assert_eq!(balance(&pool, &cash).await, decimal("-6000"));

    assert_eq!(service::bulk_delete(&pool, actor(), &ids).await.unwrap(), 3);
    assert_eq!(balance(&pool, &cash).await, Decimal::ZERO);

    for id in &ids {
        assert_eq!(
            audit_actions(&pool, id).await.last().unwrap(),
            "transaction.deleted"
        );
    }
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_cap_a_bulk_action(pool: PgPool) {
    fixture(&pool, "IDR").await;

    let ids: Vec<String> = (0..501).map(|n| format!("t_{n}")).collect();
    assert!(service::bulk_delete(&pool, actor(), &ids).await.is_err());
    assert!(service::bulk_delete(&pool, actor(), &[]).await.is_err());
}

// -------------------------------------------------------------- list, read

#[sqlx::test(migrations = "../../migrations")]
async fn should_filter_search_and_page_the_list(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    let bank = wallet(&pool, "w_bank", "IDR").await;
    let food = category(&pool, "c_food", "expense").await;

    service::create(
        &pool,
        actor(),
        TransactionInput {
            name: Some("Warung Tekko"),
            category_id: Some(&food),
            ..expense(&cash, "50000")
        },
    )
    .await
    .unwrap();
    service::create(
        &pool,
        actor(),
        TransactionInput {
            name: Some("Gojek"),
            date: day(3),
            ..expense(&cash, "24000")
        },
    )
    .await
    .unwrap();
    service::create(
        &pool,
        actor(),
        TransactionInput {
            name: Some("Electricity"),
            date: day(4),
            ..expense(&bank, "412000")
        },
    )
    .await
    .unwrap();

    let page = Page::new(None, None);
    async fn matching(pool: &PgPool, filters: service::TransactionFilters<'_>) -> (usize, i64) {
        let (rows, total) = service::list(
            pool,
            WORKSPACE,
            &filters,
            Default::default(),
            Default::default(),
            Page::new(None, None),
        )
        .await
        .unwrap();
        (rows.len(), total)
    }

    assert_eq!(
        matching(
            &pool,
            service::TransactionFilters {
                wallet_ids: Some(std::slice::from_ref(&cash)),
                ..Default::default()
            }
        )
        .await,
        (2, 2)
    );
    assert_eq!(
        matching(
            &pool,
            service::TransactionFilters {
                category_ids: Some(std::slice::from_ref(&food)),
                ..Default::default()
            }
        )
        .await
        .0,
        1
    );

    // Case-insensitive, and the pattern is bound, never formatted in.
    assert_eq!(
        matching(
            &pool,
            service::TransactionFilters {
                search: Some("tekko"),
                ..Default::default()
            }
        )
        .await
        .0,
        1
    );
    assert_eq!(
        matching(
            &pool,
            service::TransactionFilters {
                search: Some("%"),
                ..Default::default()
            }
        )
        .await
        .0,
        0,
        "a wildcard typed by a user is a literal percent sign"
    );
    assert_eq!(
        matching(
            &pool,
            service::TransactionFilters {
                start_date: Some(day(3)),
                end_date: Some(day(3)),
                ..Default::default()
            }
        )
        .await
        .0,
        1,
        "an end date is inclusive of its whole day"
    );

    let (rows, total) = service::list(
        &pool,
        WORKSPACE,
        &Default::default(),
        Default::default(),
        Default::default(),
        Page::new(Some(2), Some(2)),
    )
    .await
    .unwrap();
    assert_eq!((rows.len(), total), (1, 3), "page two of three rows");
    let _ = page;
}

/// Several categories are a union, not an intersection: a row carrying any
/// one of them belongs in the list. The filter bar sends one `category_id`
/// per chip, so the shape the user sees is the shape the query takes.
#[sqlx::test(migrations = "../../migrations")]
async fn should_match_any_of_several_categories(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    let food = category(&pool, "c_food", "expense").await;
    let transport = category(&pool, "c_transport", "expense").await;
    let rent = category(&pool, "c_rent", "expense").await;

    for (name, category_id) in [
        ("Warung Tekko", &food),
        ("Gojek", &transport),
        ("Kontrakan", &rent),
    ] {
        service::create(
            &pool,
            actor(),
            TransactionInput {
                name: Some(name),
                category_id: Some(category_id.as_str()),
                ..expense(&cash, "50000")
            },
        )
        .await
        .unwrap();
    }
    // An uncategorized row, which no id can match.
    service::create(&pool, actor(), expense(&cash, "1000"))
        .await
        .unwrap();

    async fn matching(pool: &PgPool, category_ids: &[String]) -> usize {
        let (rows, total) = service::list(
            pool,
            WORKSPACE,
            &service::TransactionFilters {
                category_ids: Some(category_ids),
                ..Default::default()
            },
            Default::default(),
            Default::default(),
            Page::new(None, None),
        )
        .await
        .unwrap();
        assert_eq!(rows.len() as i64, total, "the count matches the page");
        rows.len()
    }

    assert_eq!(
        matching(&pool, &[]).await,
        4,
        "an empty list is no filter, not a filter that matches nothing"
    );
    assert_eq!(
        matching(&pool, std::slice::from_ref(&food)).await,
        1,
        "one id narrows to that one category, as it always did"
    );
    assert_eq!(
        matching(&pool, &[food.clone(), transport.clone()]).await,
        2,
        "two ids are the union of both"
    );
    assert_eq!(
        matching(&pool, &[food.clone(), transport.clone(), rent.clone()]).await,
        3,
        "the uncategorized row still belongs to none of them"
    );
}

/// The same union over wallets, where a row can sit on either leg. A
/// transfer belongs to both of its wallets and is still one row.
#[sqlx::test(migrations = "../../migrations")]
async fn should_match_any_of_several_wallets(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    let bank = wallet(&pool, "w_bank", "IDR").await;
    let savings = wallet(&pool, "w_savings", "IDR").await;

    for wallet_id in [&cash, &bank, &savings] {
        service::create(&pool, actor(), expense(wallet_id, "50000"))
            .await
            .unwrap();
    }
    service::create(
        &pool,
        actor(),
        TransactionInput {
            kind: TransactionType::Transfer,
            to_wallet_id: Some(&bank),
            to_amount: Some(decimal("100000")),
            amount: decimal("100000"),
            ..expense(&savings, "0")
        },
    )
    .await
    .unwrap();

    async fn matching(pool: &PgPool, wallet_ids: &[String]) -> usize {
        let (rows, total) = service::list(
            pool,
            WORKSPACE,
            &service::TransactionFilters {
                wallet_ids: Some(wallet_ids),
                ..Default::default()
            },
            Default::default(),
            Default::default(),
            Page::new(None, None),
        )
        .await
        .unwrap();
        assert_eq!(rows.len() as i64, total, "the count matches the page");
        rows.len()
    }

    assert_eq!(matching(&pool, &[]).await, 4, "an empty list is no filter");
    assert_eq!(
        matching(&pool, std::slice::from_ref(&cash)).await,
        1,
        "one id behaves exactly as it did before"
    );
    assert_eq!(
        matching(&pool, std::slice::from_ref(&savings)).await,
        2,
        "the transfer out of savings still matches its own wallet"
    );
    assert_eq!(
        matching(&pool, &[cash.clone(), bank.clone()]).await,
        3,
        "the union holds both wallets' rows and the transfer that lands in one"
    );
    assert_eq!(
        matching(&pool, &[bank.clone(), savings.clone()]).await,
        3,
        "a transfer matching on both legs is still one row"
    );
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_bound_the_list_by_amount(pool: PgPool) {
    // The bound is on `base_amount`, the workspace's own currency, so one
    // number means the same thing whichever wallet a row sits in.
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;

    for amount in ["12000", "50000", "412000"] {
        service::create(&pool, actor(), expense(&cash, amount))
            .await
            .unwrap();
    }

    async fn matching(pool: &PgPool, filters: service::TransactionFilters<'_>) -> usize {
        let (rows, _) = service::list(
            pool,
            WORKSPACE,
            &filters,
            Default::default(),
            Default::default(),
            Page::new(None, None),
        )
        .await
        .unwrap();
        rows.len()
    }

    assert_eq!(
        matching(
            &pool,
            service::TransactionFilters {
                min_amount: Some(decimal("50000")),
                ..Default::default()
            }
        )
        .await,
        2,
        "a lower bound is inclusive"
    );
    assert_eq!(
        matching(
            &pool,
            service::TransactionFilters {
                max_amount: Some(decimal("50000")),
                ..Default::default()
            }
        )
        .await,
        2,
        "an upper bound is inclusive"
    );
    assert_eq!(
        matching(
            &pool,
            service::TransactionFilters {
                min_amount: Some(decimal("20000")),
                max_amount: Some(decimal("100000")),
                ..Default::default()
            }
        )
        .await,
        1,
        "both bounds narrow to the band between them"
    );
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_sort_the_list_by_name(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;

    for name in ["Warung Tekko", "Gojek", "Electricity"] {
        service::create(
            &pool,
            actor(),
            TransactionInput {
                name: Some(name),
                ..expense(&cash, "1000")
            },
        )
        .await
        .unwrap();
    }

    async fn names(pool: &PgPool, order: SortOrder) -> Vec<String> {
        let (rows, _) = service::list(
            pool,
            WORKSPACE,
            &Default::default(),
            SortField::Name,
            order,
            Page::new(None, None),
        )
        .await
        .unwrap();
        rows.into_iter().filter_map(|row| row.name).collect()
    }

    assert_eq!(
        names(&pool, SortOrder::Ascending).await,
        vec!["Electricity", "Gojek", "Warung Tekko"]
    );
    assert_eq!(
        names(&pool, SortOrder::Descending).await,
        vec!["Warung Tekko", "Gojek", "Electricity"]
    );
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_join_the_names_the_table_renders(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    let bank = wallet(&pool, "w_bank", "IDR").await;
    let food = category(&pool, "c_food", "expense").await;

    let row = service::create(
        &pool,
        actor(),
        TransactionInput {
            kind: TransactionType::Transfer,
            to_wallet_id: Some(&bank),
            to_amount: Some(decimal("1000")),
            amount: decimal("1000"),
            category_id: Some(&food),
            ..expense(&cash, "0")
        },
    )
    .await
    .unwrap();

    let detail = service::find(&pool, WORKSPACE, &row.id).await.unwrap();
    assert_eq!(detail.wallet_name, "w_cash");
    assert_eq!(detail.to_wallet_name.as_deref(), Some("w_bank"));
    assert_eq!(detail.category_name.as_deref(), Some("c_food"));
    assert_eq!(detail.wallet_currency_code, "IDR");
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_not_list_a_soft_deleted_row(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;

    let row = service::create(&pool, actor(), expense(&cash, "1000"))
        .await
        .unwrap();
    service::delete(&pool, actor(), &row.id).await.unwrap();

    let (rows, total) = service::list(
        &pool,
        WORKSPACE,
        &Default::default(),
        Default::default(),
        Default::default(),
        Page::new(None, None),
    )
    .await
    .unwrap();
    assert!(rows.is_empty());
    assert_eq!(total, 0);
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_return_the_history_of_one_transaction(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;

    let row = service::create(&pool, actor(), expense(&cash, "50000"))
        .await
        .unwrap();
    service::update(&pool, actor(), &row.id, expense(&cash, "87500"), None)
        .await
        .unwrap();

    let history = service::history(&pool, WORKSPACE, &row.id).await.unwrap();

    assert_eq!(history.len(), 2);
    assert_eq!(history[0].action, "transaction.updated", "newest first");
    assert_eq!(history[0].user_email, "test@example.com");
    assert_eq!(history[0].source, "web");
}

// ------------------------------------------------------------------ export

#[sqlx::test(migrations = "../../migrations")]
async fn should_export_unformatted_decimals_and_mark_the_rows(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;

    service::create(
        &pool,
        actor(),
        TransactionInput {
            name: Some("Lunch"),
            // A comma in free text must not shift the columns after it.
            description: Some("Lunch, with the team"),
            ..expense(&cash, "50000")
        },
    )
    .await
    .unwrap();

    let csv = service::export(
        &pool,
        actor(),
        &Default::default(),
        Default::default(),
        Default::default(),
    )
    .await
    .unwrap();

    let lines: Vec<&str> = csv.lines().collect();
    assert!(lines[0].starts_with("Date,Type,Amount,Category,Wallet,To Wallet,Description"));
    assert!(lines[1].starts_with("2026-11-02,expense,50000.0000,"));
    assert!(lines[1].contains("\"Lunch, with the team\""));

    let exported: bool = sqlx::query_scalar("SELECT is_exported FROM transactions LIMIT 1")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert!(exported, "an export marks what it covered (TXN-10)");
}

// --------------------------------------------------------------- isolation

#[sqlx::test(migrations = "../../migrations")]
async fn should_not_reach_another_workspaces_transaction(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    sqlx::query(
        "INSERT INTO workspaces (id, name, slug, currency_code)
         VALUES ('ws_other', 'Other', 'other', 'IDR')",
    )
    .execute(&pool)
    .await
    .unwrap();

    let row = service::create(&pool, actor(), expense(&cash, "1000"))
        .await
        .unwrap();

    let intruder = Actor::web("ws_other", USER);
    assert!(matches!(
        service::find(&pool, "ws_other", &row.id).await.unwrap_err(),
        AppError::TransactionNotFound
    ));
    assert!(matches!(
        service::delete(&pool, intruder, &row.id).await.unwrap_err(),
        AppError::TransactionNotFound
    ));
    assert_eq!(balance(&pool, &cash).await, decimal("-1000"), "untouched");
}

// ------------------------------------------------------------- csv import

/// The shape an Indonesian bank export has, end to end (TXN-11, D28).
#[sqlx::test(migrations = "../../migrations")]
async fn should_import_a_statement_and_report_what_it_could_not_read(pool: PgPool) {
    use oewang_domain::csv_import::ColumnMapping;

    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    let food = category(&pool, "c_food", "expense").await;

    let mapping = ColumnMapping {
        date: Some("Tanggal".into()),
        name: Some("Keterangan".into()),
        amount_out: Some("Debet".into()),
        amount_in: Some("Kredit".into()),
        category: Some("Kategori".into()),
        ..Default::default()
    };

    let row = |date: &str, name: &str, out: &str, incoming: &str, kind: &str| {
        [
            ("Tanggal", date),
            ("Keterangan", name),
            ("Debet", out),
            ("Kredit", incoming),
            ("Kategori", kind),
        ]
        .into_iter()
        .map(|(k, v)| (k.to_string(), v.to_string()))
        .collect::<std::collections::BTreeMap<_, _>>()
    };

    let rows = vec![
        row("02/11/2026", "WARUNG TEKKO", "50.000", "", "Food"),
        row("01/11/2026", "GAJI", "", "9.500.000", ""),
        // Unreadable: reported, not fatal.
        row("whenever", "BROKEN", "1.000", "", ""),
        // The same row again in one file is a second purchase (TXN-16).
        row("02/11/2026", "WARUNG TEKKO", "50.000", "", "Food"),
    ];

    let categories = [("food".to_string(), food.clone())].into_iter().collect();

    let outcome = service::import_rows(
        &pool,
        actor().with_source(crate::audit::SOURCE_IMPORT),
        &cash,
        &mapping,
        &rows,
        &categories,
        IMPORT_LIMIT,
    )
    .await
    .unwrap();

    assert_eq!(outcome.created, 3);
    assert_eq!(outcome.duplicates, 0);
    assert_eq!(outcome.skipped.len(), 1);
    assert_eq!(
        outcome.skipped[0].index, 2,
        "the index is the file's line, not the batch's"
    );

    // The debit became an expense and the credit an income, and the sign
    // rule is in code rather than in the model (D28).
    assert_eq!(balance(&pool, &cash).await, decimal("9400000"));

    let categorised: Option<String> =
        sqlx::query_scalar("SELECT category_id FROM transactions WHERE name = 'WARUNG TEKKO'")
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(categorised.as_deref(), Some(food.as_str()));

    // Every imported row says where it came from (D14).
    let sources: Vec<String> = sqlx::query_scalar("SELECT DISTINCT source FROM transactions")
        .fetch_all(&pool)
        .await
        .unwrap();
    assert_eq!(sources, vec!["import"]);
}

/// The guarantee the whole design rests on: the model maps column names and
/// never sees a figure (D28, AI-9).
#[test]
fn should_keep_every_amount_out_of_what_the_model_is_shown() {
    use oewang_domain::csv_import::ColumnMapping;

    let mapping = ColumnMapping {
        date: Some("Tanggal".into()),
        amount_out: Some("Debet".into()),
        ..Default::default()
    };

    // A mapping is column names and nothing else. Serializing it is the
    // only thing that crosses to the AI service, so a figure appearing in
    // this string would be a figure the model could read.
    let wire = serde_json::to_string(&mapping).unwrap();

    assert!(wire.contains("Debet"));
    assert!(
        !wire.chars().any(|c| c.is_ascii_digit()),
        "a mapping carries no figures: {wire}"
    );
}

// ------------------------------------------------- attachments and items

/// A one-chunk JPEG, uploaded through the vault so the join rows have a
/// real file to point at.
async fn uploaded_file(pool: &PgPool, store: &crate::vault::tests::MemoryStore) -> String {
    let bytes = {
        let mut jpeg = vec![0xFF, 0xD8, 0xFF, 0xE0];
        jpeg.resize(64, 0x42);
        jpeg
    };

    let begun = crate::vault::service::begin(
        pool,
        actor(),
        "receipt.jpg",
        "image/jpeg",
        bytes.len() as i64,
        UPLOADS_PER_DAY,
        MAX_FILE_BYTES,
    )
    .await
    .unwrap();

    crate::vault::service::put_chunk(pool, store, WORKSPACE, &begun.file.id, 0, &bytes)
        .await
        .unwrap();
    crate::vault::service::complete(pool, store, actor(), &begun.file.id)
        .await
        .unwrap()
        .id
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_sync_attachments_without_deleting_the_file(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    let store = crate::vault::tests::MemoryStore::default();

    let first = uploaded_file(&pool, &store).await;
    let second = uploaded_file(&pool, &store).await;

    let attached = vec![first.clone(), second.clone()];
    let row = service::create(
        &pool,
        actor(),
        TransactionInput {
            attachment_ids: Some(&attached),
            ..expense(&cash, "50000")
        },
    )
    .await
    .unwrap();

    let files = service::list_attachments(&pool, WORKSPACE, &row.id)
        .await
        .unwrap();
    assert_eq!(files.len(), 2);

    // Drop one. The join row goes; the file stays (VLT-5).
    let kept = vec![first.clone()];
    service::update(
        &pool,
        actor(),
        &row.id,
        TransactionInput {
            attachment_ids: Some(&kept),
            ..expense(&cash, "50000")
        },
        None,
    )
    .await
    .unwrap();

    let files = service::list_attachments(&pool, WORKSPACE, &row.id)
        .await
        .unwrap();
    assert_eq!(files.len(), 1);
    assert_eq!(files[0].file_id, first);

    assert!(
        crate::vault::service::find(&pool, WORKSPACE, &second)
            .await
            .is_ok(),
        "the detached file is still a file"
    );

    // An absent list leaves the attachments alone, which is what a bulk
    // edit and an import want.
    service::update(
        &pool,
        actor(),
        &row.id,
        TransactionInput {
            attachment_ids: None,
            ..expense(&cash, "87500")
        },
        None,
    )
    .await
    .unwrap();
    assert_eq!(
        service::list_attachments(&pool, WORKSPACE, &row.id)
            .await
            .unwrap()
            .len(),
        1
    );
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_a_file_from_another_workspace(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    let store = crate::vault::tests::MemoryStore::default();
    let file = uploaded_file(&pool, &store).await;

    sqlx::query(
        "INSERT INTO workspaces (id, name, slug, currency_code)
         VALUES ('ws_other', 'Other', 'other', 'IDR')",
    )
    .execute(&pool)
    .await
    .unwrap();
    sqlx::query("UPDATE vault_files SET workspace_id = 'ws_other' WHERE id = $1")
        .bind(&file)
        .execute(&pool)
        .await
        .unwrap();

    let ids = vec![file];
    let error = service::create(
        &pool,
        actor(),
        TransactionInput {
            attachment_ids: Some(&ids),
            ..expense(&cash, "50000")
        },
    )
    .await
    .unwrap_err();

    assert!(matches!(error, AppError::FileNotFound), "{error:?}");
    assert_eq!(
        balance(&pool, &cash).await,
        Decimal::ZERO,
        "and nothing was written"
    );
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_keep_line_items_off_the_balance(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    let food = category(&pool, "c_food", "expense").await;

    let row = service::create(&pool, actor(), expense(&cash, "87500"))
        .await
        .unwrap();

    let item = service::add_item(
        &pool,
        actor(),
        &row.id,
        service::ItemInput {
            name: "Nasi goreng",
            brand: None,
            quantity: Some(decimal("1")),
            unit: Some("pcs"),
            unit_price: Some(decimal("35000")),
            amount: decimal("35000"),
            category_id: Some(&food),
            notes: None,
        },
    )
    .await
    .unwrap();

    assert_eq!(item.amount, decimal("35000.0000"));
    assert_eq!(
        balance(&pool, &cash).await,
        decimal("-87500"),
        "an item moves no money; only the transaction's own amount does (TXN-12)"
    );

    // The item total is deliberately not forced to match the transaction.
    let items = service::list_items(&pool, WORKSPACE, &row.id)
        .await
        .unwrap();
    assert_eq!(items.len(), 1);

    service::replace_item(
        &pool,
        actor(),
        &row.id,
        &item.id,
        service::ItemInput {
            name: "Nasi goreng spesial",
            brand: None,
            quantity: None,
            unit: None,
            unit_price: None,
            amount: decimal("40000"),
            category_id: None,
            notes: None,
        },
    )
    .await
    .unwrap();

    let items = service::list_items(&pool, WORKSPACE, &row.id)
        .await
        .unwrap();
    assert_eq!(items[0].name, "Nasi goreng spesial");
    assert_eq!(items[0].amount, decimal("40000.0000"));

    service::delete_item(&pool, actor(), &row.id, &item.id)
        .await
        .unwrap();
    assert!(service::list_items(&pool, WORKSPACE, &row.id)
        .await
        .unwrap()
        .is_empty());

    assert_eq!(
        audit_actions(&pool, &item.id).await,
        vec![
            "transaction_item.created",
            "transaction_item.updated",
            "transaction_item.deleted"
        ]
    );
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_an_item_on_another_workspaces_transaction(pool: PgPool) {
    fixture(&pool, "IDR").await;
    let cash = wallet(&pool, "w_cash", "IDR").await;
    sqlx::query(
        "INSERT INTO workspaces (id, name, slug, currency_code)
         VALUES ('ws_other', 'Other', 'other', 'IDR')",
    )
    .execute(&pool)
    .await
    .unwrap();

    let row = service::create(&pool, actor(), expense(&cash, "1000"))
        .await
        .unwrap();

    let error = service::add_item(
        &pool,
        Actor::web("ws_other", USER),
        &row.id,
        service::ItemInput {
            name: "Anything",
            brand: None,
            quantity: None,
            unit: None,
            unit_price: None,
            amount: decimal("1"),
            category_id: None,
            notes: None,
        },
    )
    .await
    .unwrap_err();

    assert!(matches!(error, AppError::TransactionNotFound), "{error:?}");
}

// ------------------------------------------------------- statement imports

/// The job row is the only thing the asynchronous import path writes on its
/// own, and the modal reads nothing else, so what is tested here is that it
/// is scoped, that it finishes, and that a job nobody finished reports as
/// stale rather than as running (AI-4, AI-6).
mod statement_jobs {
    use super::*;
    use oewang_db::repositories::transactions as repo;

    use crate::transactions::statement;

    async fn vault_file(pool: &PgPool) -> String {
        let id = "file_statement";
        sqlx::query(
            "INSERT INTO vault_files (id, workspace_id, name, key, size, type, status)
             VALUES ($1, $2, 'statement.pdf', 'k', 10, 'application/pdf', 'ready')",
        )
        .bind(id)
        .bind(WORKSPACE)
        .execute(pool)
        .await
        .unwrap();
        id.to_string()
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_record_the_document_a_job_read(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let file = vault_file(&pool).await;

        let job = repo::insert_import_job(&pool, "job_1", WORKSPACE, USER, &file)
            .await
            .unwrap();

        assert_eq!(job.status, "pending");
        // Without this a retry after a failure would have to upload the
        // statement again (AI-6).
        assert_eq!(job.vault_file_id.as_deref(), Some(file.as_str()));
        assert_eq!(job.imported, None, "a pending job counts nothing yet");
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_not_find_a_job_from_another_workspace(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let file = vault_file(&pool).await;
        repo::insert_import_job(&pool, "job_1", WORKSPACE, USER, &file)
            .await
            .unwrap();

        let error = statement::find(&pool, "ws_other", "job_1")
            .await
            .unwrap_err();

        assert!(matches!(error, AppError::ImportJobNotFound), "{error:?}");
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_keep_the_three_counts_apart(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let file = vault_file(&pool).await;
        repo::insert_import_job(&pool, "job_1", WORKSPACE, USER, &file)
            .await
            .unwrap();

        repo::finish_import_job(
            &pool,
            "job_1",
            repo::JobOutcome {
                status: "succeeded",
                imported: 40,
                skipped: 2,
                duplicates: 4,
                ..Default::default()
            },
        )
        .await
        .unwrap();

        let job = statement::find(&pool, WORKSPACE, "job_1").await.unwrap();
        assert_eq!(job.status, "succeeded");
        assert_eq!(
            (job.imported, job.skipped, job.duplicates),
            (Some(40), Some(2), Some(4))
        );
        assert!(!statement::is_stale(&job), "a finished job is not stale");
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_keep_the_review_list_beside_the_counts(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let file = vault_file(&pool).await;
        repo::insert_import_job(&pool, "job_1", WORKSPACE, USER, &file)
            .await
            .unwrap();

        let review = serde_json::json!({
            "rows": [
                { "date": "2026-11-02", "name": "WARUNG TEKKO", "amount": "87500",
                  "direction": "expense", "status": "imported" },
                { "date": "2026-11-02", "name": "WARUNG TEKKO", "amount": "87500",
                  "direction": "expense", "status": "duplicate" },
            ],
            "truncated": false,
        });

        repo::finish_import_job(
            &pool,
            "job_1",
            repo::JobOutcome {
                status: "succeeded",
                imported: 1,
                duplicates: 1,
                review: Some(&review),
                ..Default::default()
            },
        )
        .await
        .unwrap();

        let job = statement::find(&pool, WORKSPACE, "job_1").await.unwrap();
        let stored = job.review.expect("the review list was written");

        // A count cannot answer "which of my rows was the duplicate", and
        // that is the question the review screen exists for (TXN-16).
        assert_eq!(stored["rows"][1]["status"], "duplicate");
        assert_eq!(stored["truncated"], false);
    }

    /// The job's own import step, run twice over one statement's rows: the
    /// second run writes nothing and counts every row as a duplicate (AI-6).
    /// The model is left out because the rows it returns are the input here;
    /// what is under test is everything after it.
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_create_nothing_when_a_statement_is_imported_again(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;

        let row = |date: &str, name: &str, amount: &str, direction: &str| {
            statement::shape(&crate::ai::extraction::StatementRow {
                date: Some(date.into()),
                description: Some(name.into()),
                amount: Some(amount.into()),
                direction: Some(direction.into()),
            })
        };
        let rows = vec![
            row("2026-11-02", "WARUNG TEKKO", "87500", "expense"),
            row("2026-11-01", "SALARY", "12000000", "income"),
        ];

        let mapping = statement::mapping();
        let categories = std::collections::BTreeMap::new();
        let import = || {
            service::import_rows(
                &pool,
                actor().with_source(crate::audit::SOURCE_IMPORT),
                &cash,
                &mapping,
                &rows,
                &categories,
                IMPORT_LIMIT,
            )
        };

        let first = import().await.unwrap();
        assert_eq!((first.created, first.duplicates), (2, 0));

        let again = import().await.unwrap();
        assert_eq!((again.created, again.duplicates), (0, 2));
        assert_eq!(balance(&pool, &cash).await, decimal("11912500"));
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_record_a_failure_as_a_code_and_nothing_else(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let file = vault_file(&pool).await;
        repo::insert_import_job(&pool, "job_1", WORKSPACE, USER, &file)
            .await
            .unwrap();

        repo::finish_import_job(
            &pool,
            "job_1",
            repo::JobOutcome {
                status: "failed",
                error: Some("STATEMENT_UNREADABLE"),
                ..Default::default()
            },
        )
        .await
        .unwrap();

        let job = statement::find(&pool, WORKSPACE, "job_1").await.unwrap();
        assert_eq!(job.error.as_deref(), Some("STATEMENT_UNREADABLE"));
        // A message could quote the statement back (OPS-3).
        assert!(!job.error.unwrap().contains(' '));
    }
}

// ---------------------------------------------------------- offline writes

/// Client ids on create (D114) and `If-Match` on edit (D115).
mod offline_writes {
    use axum::{
        extract::{Json, Path, State},
        http::StatusCode,
    };
    use oewang_domain::Role;

    use super::*;
    use crate::{
        auth::extractor::AuthWrite,
        offline::IfMatch,
        response::RequestId,
        test_support,
        transactions::handler::{self, TransactionBody},
    };

    const ID: &str = "tz4a98xxat96iws9zmbrgj3a";

    async fn create_with(
        pool: &PgPool,
        actor: Actor<'_>,
        id: &str,
        wallet_id: &str,
    ) -> Result<(String, bool), AppError> {
        service::create_with_id(pool, actor, Some(id), expense(wallet_id, "50000"), &[])
            .await
            .map(|(row, created)| (row.id, created))
    }

    async fn rows(pool: &PgPool, id: &str) -> i64 {
        sqlx::query_scalar("SELECT count(*) FROM transactions WHERE id = $1")
            .bind(id)
            .fetch_one(pool)
            .await
            .unwrap()
    }

    async fn other_workspace(pool: &PgPool) {
        sqlx::query(
            "INSERT INTO workspaces (id, name, slug, currency_code)
             VALUES ('ws_other', 'Other', 'other', 'IDR')",
        )
        .execute(pool)
        .await
        .unwrap();
    }

    /// MOB-6: a replay after a lost response books the money once.
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_create_once_under_a_client_id_and_answer_the_repeat(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;

        assert_eq!(
            create_with(&pool, actor(), ID, &cash).await.unwrap(),
            (ID.to_string(), true)
        );
        assert_eq!(
            create_with(&pool, actor(), ID, &cash).await.unwrap(),
            (ID.to_string(), false)
        );

        assert_eq!(balance(&pool, &cash).await, decimal("-50000"), "moved once");
        assert_eq!(rows(&pool, ID).await, 1);
        assert_eq!(audit_actions(&pool, ID).await, vec!["transaction.created"]);
    }

    /// MOB-6: no id behaves as before, a fresh generated id each time.
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_create_twice_without_a_client_id(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;

        let mut ids = Vec::new();
        for _ in 0..2 {
            let (row, created) =
                service::create_with_id(&pool, actor(), None, expense(&cash, "50000"), &[])
                    .await
                    .unwrap();
            assert!(created);
            ids.push(row.id);
        }
        assert_ne!(ids[0], ids[1]);
        assert_eq!(balance(&pool, &cash).await, decimal("-100000"));
    }

    /// MOB-6: a replay cannot resurrect a row deleted in between, and a
    /// replay still answers after the body's wallet would no longer validate.
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_answer_a_deleted_row_without_resurrecting_it(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;
        create_with(&pool, actor(), ID, &cash).await.unwrap();
        service::delete(&pool, actor(), ID).await.unwrap();

        let (row, created) =
            service::create_with_id(&pool, actor(), Some(ID), expense("w_gone", "1"), &[])
                .await
                .unwrap();

        assert!(!created);
        assert_eq!((row.id.as_str(), row.amount), (ID, decimal("50000")));
        assert_eq!(balance(&pool, &cash).await, Decimal::ZERO);
        assert!(matches!(
            service::find(&pool, WORKSPACE, ID).await,
            Err(AppError::TransactionNotFound)
        ));
        assert_eq!(
            audit_actions(&pool, ID).await,
            vec!["transaction.created", "transaction.deleted"]
        );
    }

    /// MOB-6: an id held by another workspace, or by another kind of row,
    /// is a conflict and never the row.
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_refuse_an_id_held_elsewhere(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;
        other_workspace(&pool).await;
        sqlx::query(
            "INSERT INTO wallets (id, workspace_id, name, currency_code)
             VALUES ('w_theirs', 'ws_other', 'Theirs', 'IDR')",
        )
        .execute(&pool)
        .await
        .unwrap();
        let theirs = Actor::web("ws_other", USER);
        create_with(&pool, theirs, ID, "w_theirs").await.unwrap();

        let error = create_with(&pool, actor(), ID, &cash).await.unwrap_err();
        assert!(matches!(error, AppError::IdTaken), "{error:?}");

        let category_id = category(&pool, "kz4a98xxat96iws9zmbrgj3a", "expense").await;
        let error = create_with(&pool, actor(), &category_id, &cash)
            .await
            .unwrap_err();
        assert!(matches!(error, AppError::IdTaken), "{error:?}");

        assert_eq!(balance(&pool, &cash).await, Decimal::ZERO);
        assert!(audit_actions(&pool, ID).await.is_empty());
    }

    /// MOB-6
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_refuse_a_client_id_that_is_not_a_cuid2(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;

        let error = create_with(&pool, actor(), "not an id", &cash)
            .await
            .unwrap_err();
        assert!(matches!(&error, AppError::Validation(fields) if fields.contains_key("id")));
        assert_eq!(balance(&pool, &cash).await, Decimal::ZERO);
    }

    /// MOB-6: a queued line item replayed under its client id is added once,
    /// also after a race, and the replay answers the item the first call made.
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_add_an_item_once_under_a_client_id(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;
        let row = service::create(&pool, actor(), expense(&cash, "50000"))
            .await
            .unwrap();
        let item = || service::ItemInput {
            name: "Teh botol",
            brand: None,
            quantity: None,
            unit: None,
            unit_price: None,
            amount: decimal("5000"),
            category_id: None,
            notes: None,
        };

        let mut handles = Vec::new();
        for _ in 0..4 {
            let pool = pool.clone();
            let transaction_id = row.id.clone();
            handles.push(tokio::spawn(async move {
                service::add_item_with_id(&pool, actor(), Some(ID), &transaction_id, item())
                    .await
                    .unwrap()
            }));
        }
        let mut created = 0;
        for handle in handles {
            let (again, made) = handle.await.unwrap();
            assert_eq!(again.id, ID);
            created += usize::from(made);
        }
        assert_eq!(created, 1, "one call made it, the others answered it");

        let (again, made) = service::add_item_with_id(&pool, actor(), Some(ID), &row.id, item())
            .await
            .unwrap();
        assert_eq!((again.id.as_str(), made), (ID, false));

        let count: i64 =
            sqlx::query_scalar("SELECT count(*) FROM transaction_items WHERE transaction_id = $1")
                .bind(&row.id)
                .fetch_one(&pool)
                .await
                .unwrap();
        assert_eq!(count, 1);
        assert_eq!(
            audit_actions(&pool, ID).await,
            vec!["transaction_item.created"]
        );

        // An id another kind of row holds is refused, never answered.
        let error = service::add_item_with_id(&pool, actor(), Some(&row.id), &row.id, item())
            .await
            .unwrap_err();
        assert!(matches!(error, AppError::IdTaken));
    }

    /// MOB-6: the primary key settles a race, so eight concurrent replays of
    /// one create make one row and move the balance once.
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_make_one_row_when_creates_with_one_id_race(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;

        let mut handles = Vec::new();
        for _ in 0..8 {
            let pool = pool.clone();
            let cash = cash.clone();
            handles.push(tokio::spawn(async move {
                create_with(&pool, actor(), ID, &cash).await.unwrap().1
            }));
        }
        let mut made = 0;
        for handle in handles {
            made += usize::from(handle.await.unwrap());
        }

        assert_eq!(made, 1);
        assert_eq!(rows(&pool, ID).await, 1);
        assert_eq!(balance(&pool, &cash).await, decimal("-50000"));
        assert_eq!(audit_actions(&pool, ID).await, vec!["transaction.created"]);
    }

    /// MOB-7: the version the client read lets the edit through, and the
    /// edit moves the version.
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_update_when_if_match_names_the_current_version(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;
        let row = service::create(&pool, actor(), expense(&cash, "50000"))
            .await
            .unwrap();

        let after = service::update(
            &pool,
            actor(),
            &row.id,
            expense(&cash, "75000"),
            Some(row.updated_at),
        )
        .await
        .unwrap();

        assert!(after.updated_at > row.updated_at);
        assert_eq!(balance(&pool, &cash).await, decimal("-75000"));
    }

    /// MOB-7: an edit made elsewhere since the client read the row refuses
    /// the queued one, and nothing changes.
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_refuse_a_stale_if_match_and_change_nothing(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;
        let row = service::create(&pool, actor(), expense(&cash, "50000"))
            .await
            .unwrap();
        service::update(&pool, actor(), &row.id, expense(&cash, "60000"), None)
            .await
            .unwrap();

        let error = service::update(
            &pool,
            actor(),
            &row.id,
            expense(&cash, "99000"),
            Some(row.updated_at),
        )
        .await
        .unwrap_err();

        assert!(matches!(error, AppError::Stale(None)), "{error:?}");
        assert_eq!(balance(&pool, &cash).await, decimal("-60000"));
        assert_eq!(
            audit_actions(&pool, &row.id).await,
            vec!["transaction.created", "transaction.updated"]
        );
    }

    /// MOB-7: a deleted row is stale for a client that sent `If-Match`, and
    /// stays a plain 404 for one that did not.
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_answer_stale_for_a_deleted_row(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;
        let row = service::create(&pool, actor(), expense(&cash, "50000"))
            .await
            .unwrap();
        service::delete(&pool, actor(), &row.id).await.unwrap();

        let stale = service::update(
            &pool,
            actor(),
            &row.id,
            expense(&cash, "1"),
            Some(row.updated_at),
        )
        .await;
        assert!(matches!(stale, Err(AppError::Stale(None))), "{stale:?}");

        let plain = service::update(&pool, actor(), &row.id, expense(&cash, "1"), None).await;
        assert!(
            matches!(plain, Err(AppError::TransactionNotFound)),
            "{plain:?}"
        );

        let unknown = service::update(
            &pool,
            actor(),
            ID,
            expense(&cash, "1"),
            Some(row.updated_at),
        )
        .await;
        assert!(
            matches!(unknown, Err(AppError::TransactionNotFound)),
            "{unknown:?}"
        );
        assert_eq!(balance(&pool, &cash).await, Decimal::ZERO);
    }

    fn owner() -> AuthWrite {
        AuthWrite {
            user_id: USER.into(),
            workspace_id: WORKSPACE.into(),
            role: Role::Owner,
            source: "web",
        }
    }

    fn body(value: serde_json::Value) -> Json<TransactionBody> {
        Json(serde_json::from_value(value).unwrap())
    }

    /// MOB-6, MOB-7 through the handlers: 201 then 200 on a repeat, and a
    /// stale edit carries the row as it is now in `details.current`.
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_answer_the_documented_statuses_over_http(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;
        let state = test_support::state(pool.clone(), test_support::NOWHERE);
        let create = serde_json::json!({
            "id": ID, "type": "expense", "wallet_id": cash, "amount": "50000",
            "date": "2026-11-02T09:00:00Z", "name": "Lunch"
        });

        let (status, Json(first)) = handler::create(
            State(state.clone()),
            owner(),
            RequestId("r1".into()),
            body(create.clone()),
        )
        .await
        .unwrap_or_else(|_| panic!("create failed"));
        assert_eq!(status, StatusCode::CREATED);
        let (status, Json(again)) = handler::create(
            State(state.clone()),
            owner(),
            RequestId("r2".into()),
            body(create.clone()),
        )
        .await
        .unwrap_or_else(|_| panic!("repeat failed"));
        assert_eq!(status, StatusCode::OK);

        let seen = first.data.unwrap().updated_at;
        assert_eq!(again.data.unwrap().updated_at, seen);
        let if_match = IfMatch(Some(
            DateTime::parse_from_rfc3339(&seen)
                .unwrap()
                .with_timezone(&Utc),
        ));

        let mut edit = create.clone();
        edit["amount"] = "60000".into();
        let Ok(Json(edited)) = handler::update(
            State(state.clone()),
            owner(),
            Path(ID.into()),
            RequestId("r3".into()),
            if_match,
            body(edit.clone()),
        )
        .await
        else {
            panic!("matching edit failed");
        };
        assert_ne!(edited.data.unwrap().updated_at, seen);

        edit["amount"] = "70000".into();
        let Err(refused) = handler::update(
            State(state.clone()),
            owner(),
            Path(ID.into()),
            RequestId("r4".into()),
            if_match,
            body(edit),
        )
        .await
        else {
            panic!("a stale edit is refused");
        };
        assert_eq!(refused.error.status(), 409);
        let details = refused.error.to_body("r4").details.unwrap();
        assert_eq!(details["current"]["id"], ID);
        assert_eq!(details["current"]["amount"], "60000.0000");
        assert_eq!(balance(&pool, &cash).await, decimal("-60000"));
    }
}

/// Category shares (D123, TXN-24): an item with its own category counts under it.
mod category_shares {
    use std::collections::BTreeMap;

    use super::*;
    use crate::{
        budgets,
        transactions::service::{ItemInput, TransactionFilters},
    };

    fn item<'a>(name: &'a str, amount: &str, category_id: Option<&'a str>) -> ItemInput<'a> {
        ItemInput {
            name,
            brand: None,
            quantity: None,
            unit: None,
            unit_price: None,
            amount: decimal(amount),
            category_id,
            notes: None,
        }
    }

    /// Expense totals by category id; `-` is the uncategorised group.
    async fn by_category(
        pool: &PgPool,
        filters: &TransactionFilters<'_>,
    ) -> BTreeMap<String, Decimal> {
        let (_, rows) = service::summary(pool, WORKSPACE, filters).await.unwrap();
        rows.into_iter()
            .map(|row| (row.category_id.unwrap_or_else(|| "-".into()), row.total))
            .collect()
    }

    fn totals(pairs: &[(&str, &str)]) -> BTreeMap<String, Decimal> {
        pairs
            .iter()
            .map(|(id, total)| ((*id).to_string(), decimal(total)))
            .collect()
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_count_an_item_under_its_own_category(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;
        let groceries = category(&pool, "c_groceries", "expense").await;
        let cigarettes = category(&pool, "c_cigarettes", "expense").await;
        let health = category(&pool, "c_health", "expense").await;

        let row = service::create_with_items(
            &pool,
            actor(),
            TransactionInput {
                category_id: Some(&groceries),
                ..expense(&cash, "500000")
            },
            &[
                item("Sampoerna Mild", "40000", Some(&cigarettes)),
                item("Vitamin C", "30000", Some(&health)),
                item("Plaster", "20000", Some(&health)),
                // Its own category and no category both stay with the row.
                item("Beras", "150000", Some(&groceries)),
                item("Telur", "60000", None),
                // A discount line is in no share.
                item("Diskon", "-10000", Some(&cigarettes)),
            ],
        )
        .await
        .unwrap();

        assert_eq!(
            by_category(&pool, &Default::default()).await,
            totals(&[
                ("c_groceries", "410000"),
                ("c_cigarettes", "40000"),
                ("c_health", "50000"),
            ]),
        );

        // The row still reads as one transaction, with a count of the others.
        let detail = service::find(&pool, WORKSPACE, &row.id).await.unwrap();
        assert_eq!(detail.other_category_count, 2);
        assert_eq!(detail.amount, decimal("500000"));

        // The filter matches through the item; the totals count the portion.
        let ids = [cigarettes.clone()];
        let filters = TransactionFilters {
            category_ids: Some(&ids),
            ..Default::default()
        };
        let (rows, total) = service::list(
            &pool,
            WORKSPACE,
            &filters,
            Default::default(),
            Default::default(),
            Page::new(None, None),
        )
        .await
        .unwrap();
        assert_eq!(total, 1);
        assert_eq!(rows[0].amount, decimal("500000"));
        assert_eq!(rows[0].matched_amount, Some(decimal("40000")));

        let (by_type, _) = service::summary(&pool, WORKSPACE, &filters).await.unwrap();
        assert_eq!(by_type[0].total, decimal("40000"));
        assert_eq!(
            by_category(&pool, &filters).await,
            totals(&[("c_cigarettes", "40000")]),
            "the other shares of a matched row are not what was asked for"
        );

        // Budgets read the same shares (BUD-6).
        for id in [&groceries, &cigarettes] {
            budgets::service::create(&pool, actor(), id, decimal("1000000"))
                .await
                .unwrap();
        }
        let status = budgets::service::status(
            &pool,
            WORKSPACE,
            oewang_domain::budget::Month::parse("2026-11").unwrap(),
            None,
            budgets::service::Sort::default(),
        )
        .await
        .unwrap();
        let spent: BTreeMap<_, _> = status
            .budgets
            .iter()
            .map(|line| (line.category_id.clone(), line.spent))
            .collect();
        assert_eq!(
            spent,
            totals(&[("c_groceries", "410000"), ("c_cigarettes", "40000")])
        );
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_floor_the_remainder_at_zero_and_keep_the_items_as_written(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;
        let groceries = category(&pool, "c_groceries", "expense").await;
        let cigarettes = category(&pool, "c_cigarettes", "expense").await;

        service::create_with_items(
            &pool,
            actor(),
            TransactionInput {
                category_id: Some(&groceries),
                ..expense(&cash, "500000")
            },
            &[item("Rokok", "520000", Some(&cigarettes))],
        )
        .await
        .unwrap();

        // Nothing is prorated, and the emptied own share is not listed.
        assert_eq!(
            by_category(&pool, &Default::default()).await,
            totals(&[("c_cigarettes", "520000")]),
        );
        // The by-type total stays the wallet movement.
        assert_eq!(total_expense(&pool).await, decimal("500000"));
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_convert_a_share_at_the_transactions_own_ratio(pool: PgPool) {
        fixture(&pool, "IDR").await;
        cache_rate(&pool, "USD", "IDR", "2026-11-02", "16000").await;
        let usd = wallet(&pool, "w_usd", "USD").await;
        let cigarettes = category(&pool, "c_cigarettes", "expense").await;

        let row = service::create_with_items(
            &pool,
            actor(),
            expense(&usd, "10"),
            &[item("Rokok", "3.33", Some(&cigarettes))],
        )
        .await
        .unwrap();
        assert_eq!(row.base_amount, decimal("160000"));

        let shares = by_category(&pool, &Default::default()).await;
        assert_eq!(shares["c_cigarettes"], decimal("53280"));
        assert_eq!(
            shares.values().sum::<Decimal>(),
            row.base_amount,
            "the shares add up to the stored base amount"
        );
    }
}

/// A category for every item (TXN-27, TXN-29): history first, then the
/// model, for the receipt draft and for one transaction's items.
mod item_categories {
    use std::sync::Mutex;

    use axum::extract::{Path, State};
    use oewang_domain::Role;
    use serde_json::{json, Value};

    use super::*;
    use crate::{
        auth::extractor::AuthWrite, response::RequestId, test_support, transactions::handler,
        transactions::service::ItemInput, usage::Meter,
    };

    fn item<'a>(name: &'a str, amount: &str, category_id: Option<&'a str>) -> ItemInput<'a> {
        ItemInput {
            name,
            brand: None,
            quantity: None,
            unit: None,
            unit_price: None,
            amount: decimal(amount),
            category_id,
            notes: None,
        }
    }

    /// Every item list the stub was asked to categorise, by request id, so
    /// tests running side by side read only their own.
    static ASKED: Mutex<Vec<(String, Value)>> = Mutex::new(Vec::new());

    fn asked(request_id: &str) -> Vec<Value> {
        ASKED
            .lock()
            .unwrap()
            .iter()
            .filter(|(id, _)| id == request_id)
            .map(|(_, items)| items.clone())
            .collect()
    }

    /// The AI service. It reads a two-line receipt, knows that vitamin C is
    /// health, invents a category for "Mystery" and is unsure of the rest.
    /// The category helper names a category by its id.
    fn model(path: &str, body: &Value) -> Value {
        if path == "/receipt/parse" {
            return json!({
                "draft": {
                    "merchant": "Superindo",
                    "date": "2026-11-20",
                    "currency": "IDR",
                    "total": "70000",
                    "line_items": [
                        { "name": "SAMPOERNA MILD", "amount": "40000" },
                        { "name": "Vitamin C", "amount": "30000" },
                    ],
                },
                "quality": { "score": 95 },
            });
        }

        assert_eq!(body["per_item"], true);
        ASKED.lock().unwrap().push((
            body["request_id"].as_str().unwrap_or_default().to_string(),
            body["items"].clone(),
        ));
        let answers: Vec<Value> = body["items"]
            .as_array()
            .unwrap()
            .iter()
            .map(|name| match name.as_str() {
                Some("Vitamin C") => json!("c_health"),
                Some("Mystery") => json!("Not a category"),
                _ => Value::Null,
            })
            .collect();
        json!({ "category": null, "items": answers, "usage": { "input": 40, "output": 8 } })
    }

    /// A workspace that bought Sampoerna Mild once, filed under cigarettes.
    async fn history(pool: &PgPool) -> (String, crate::state::AppState) {
        fixture(pool, "IDR").await;
        let cash = wallet(pool, "w_cash", "IDR").await;
        for id in ["c_groceries", "c_cigarettes", "c_health", "c_treats"] {
            category(pool, id, "expense").await;
        }
        service::create_with_items(
            pool,
            actor(),
            expense(&cash, "50000"),
            &[item("Sampoerna Mild", "40000", Some("c_cigarettes"))],
        )
        .await
        .unwrap();

        let ai = test_support::ai_service(pool.clone(), model).await;
        (cash, test_support::state(pool.clone(), &ai))
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_take_the_category_last_given_to_the_same_item_without_asking_the_model(
        pool: PgPool,
    ) {
        let (cash, state) = history(&pool).await;
        // A later purchase of the same item, recategorised: the newest wins.
        let newer = service::create_with_items(
            &pool,
            actor(),
            TransactionInput {
                date: day(5),
                ..expense(&cash, "45000")
            },
            &[item(" sampoerna mild", "45000", Some("c_treats"))],
        )
        .await
        .unwrap();
        let meter = Meter::new(&pool, WORKSPACE, Some(USER));

        let chosen = service::suggest_item_categories(
            &state.ai,
            meter,
            "req_history",
            "expense",
            Some("Superindo"),
            &["SAMPOERNA MILD ", "Vitamin C", "Mystery"],
            false,
        )
        .await
        .unwrap();

        assert_eq!(
            chosen,
            [Some("c_treats".to_string()), Some("c_health".into()), None],
            "history, then the model's pick from the list, and an invented name is nothing"
        );
        assert_eq!(
            asked("req_history"),
            [json!(["Vitamin C", "Mystery"])],
            "the item history answered is not sent to the model"
        );

        // Live rows only: with the newer purchase deleted, the older answers,
        // and nothing is left to ask.
        service::delete(&pool, actor(), &newer.id).await.unwrap();
        let chosen = service::suggest_item_categories(
            &state.ai,
            meter,
            "req_history_deleted",
            "expense",
            None,
            &["Sampoerna Mild"],
            false,
        )
        .await
        .unwrap();
        assert_eq!(chosen, [Some("c_cigarettes".to_string())]);
        assert!(asked("req_history_deleted").is_empty());
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_hand_the_app_a_receipt_draft_with_a_category_on_every_item(pool: PgPool) {
        let (_, state) = history(&pool).await;
        let store = crate::vault::tests::MemoryStore::default();
        let file_id = uploaded_file(&pool, &store).await;

        let outcome = crate::ai::service::parse_receipt(
            &pool,
            &store,
            &state.ai,
            "req_receipt",
            WORKSPACE,
            Some(USER),
            &file_id,
        )
        .await
        .unwrap();

        // The wire shape the confirmation sheet reads.
        let items = serde_json::to_value(&outcome.draft.line_items).unwrap();
        assert_eq!(items[0]["name"], "SAMPOERNA MILD");
        assert_eq!(items[0]["category_id"], "c_cigarettes", "from history");
        assert_eq!(items[1]["category_id"], "c_health", "from the model");
        assert!(items[0]["amount"].is_string(), "money stays a string (D12)");
        assert_eq!(asked("req_receipt"), [json!(["Vitamin C"])]);
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_categorise_the_uncategorised_items_of_one_transaction(pool: PgPool) {
        let (cash, state) = history(&pool).await;
        let row = service::create_with_items(
            &pool,
            actor(),
            TransactionInput {
                category_id: Some("c_groceries"),
                // Before the history purchase, so that one is the newest.
                date: day(1),
                ..expense(&cash, "500000")
            },
            &[
                item("Sampoerna Mild", "40000", None),
                item("Vitamin C", "30000", None),
                item("Mystery", "5000", None),
                // Already categorised, and not as history would: left alone.
                item("sampoerna mild", "41000", Some("c_treats")),
            ],
        )
        .await
        .unwrap();

        let auth = AuthWrite {
            user_id: USER.into(),
            workspace_id: WORKSPACE.into(),
            role: Role::Admin,
            source: "web",
        };
        let Ok(axum::Json(envelope)) = handler::categorize_items(
            State(state.clone()),
            auth,
            Path(row.id.clone()),
            RequestId("req_route".into()),
        )
        .await
        else {
            panic!("categorize failed");
        };

        let items = serde_json::to_value(&envelope.data).unwrap();
        let listed = serde_json::to_value(
            service::list_items(&pool, WORKSPACE, &row.id)
                .await
                .unwrap()
                .into_iter()
                .map(handler::ItemView::from)
                .collect::<Vec<_>>(),
        )
        .unwrap();
        assert_eq!(
            items, listed,
            "the same shape and rows the item list answers"
        );

        let by_name = |name: &str| {
            items
                .as_array()
                .unwrap()
                .iter()
                .find(|item| item["name"] == name)
                .unwrap()
                .clone()
        };
        assert_eq!(by_name("Sampoerna Mild")["category_id"], "c_cigarettes");
        assert_eq!(by_name("Vitamin C")["category_id"], "c_health");
        assert_eq!(by_name("Mystery")["category_id"], Value::Null);
        assert_eq!(by_name("sampoerna mild")["category_id"], "c_treats");
        assert_eq!(by_name("Sampoerna Mild")["amount"], "40000.0000");
        assert_eq!(asked("req_route"), [json!(["Vitamin C", "Mystery"])]);

        // One audit row per item that changed, none for the others.
        let created = vec!["transaction_item.created".to_string()];
        let updated = [
            created.clone(),
            vec!["transaction_item.updated".to_string()],
        ]
        .concat();
        for (name, expected) in [
            ("Sampoerna Mild", &updated),
            ("Vitamin C", &updated),
            ("Mystery", &created),
            ("sampoerna mild", &created),
        ] {
            let id = by_name(name)["id"].as_str().unwrap().to_string();
            assert_eq!(&audit_actions(&pool, &id).await, expected, "{name}");
        }

        // The cigarettes left the groceries share (D123).
        let (_, shares) = service::summary(&pool, WORKSPACE, &Default::default())
            .await
            .unwrap();
        let cigarettes = shares
            .iter()
            .find(|share| share.category_id.as_deref() == Some("c_cigarettes"))
            .unwrap();
        // 40,000 from the history purchase and 40,000 from this one.
        assert_eq!(cigarettes.total, decimal("80000"));
    }
}

// -------------------------------------------------------------- tidy names

/// D129: the assistant's and the receipt reader's names are tidied and
/// reused; a form's are stored as typed.
mod tidy_names {
    use axum::{body::Body, http::Request, routing::get, Router};
    use oewang_domain::Role;
    use tower::ServiceExt;

    use super::*;
    use crate::{
        audit::{SOURCE_CHAT, SOURCE_RECEIPT},
        auth::token,
        test_support,
        transactions::{
            handler,
            names::{self, NameKind, TidyRequest},
            service::ItemInput,
        },
    };

    fn item(name: &str) -> ItemInput<'_> {
        ItemInput {
            name,
            brand: None,
            quantity: None,
            unit: None,
            unit_price: None,
            amount: decimal("10000"),
            category_id: None,
            notes: None,
        }
    }

    fn named<'a>(wallet_id: &'a str, name: &'a str) -> TransactionInput<'a> {
        TransactionInput {
            name: Some(name),
            ..expense(wallet_id, "10000")
        }
    }

    async fn item_names(pool: &PgPool, transaction_id: &str) -> Vec<String> {
        service::list_items(pool, WORKSPACE, transaction_id)
            .await
            .unwrap()
            .into_iter()
            .map(|item| item.name)
            .collect()
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_store_a_chat_create_tidied(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;

        let chat = actor().with_source(SOURCE_CHAT);
        let row = service::create_with_items(
            &pool,
            chat,
            named(&cash, "  es teh   poci "),
            &[item("MINERAL WATER (Bottle)"), item("aqua 1L")],
        )
        .await
        .unwrap();

        assert_eq!(row.name.as_deref(), Some("Es Teh Poci"));
        assert_eq!(
            item_names(&pool, &row.id).await,
            ["Mineral Water (Bottle)", "Aqua 1L"]
        );
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_store_a_receipt_save_with_the_newest_existing_spelling(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;

        // Typed by a person, and kept exactly as typed.
        let typed = service::create_with_items(
            &pool,
            actor(),
            named(&cash, "ACK Pering DriveThru"),
            &[item("es TEH manis")],
        )
        .await
        .unwrap();
        assert_eq!(typed.name.as_deref(), Some("ACK Pering DriveThru"));
        assert_eq!(item_names(&pool, &typed.id).await, ["es TEH manis"]);

        // The receipt confirm `POST /v1/transactions` runs with `source: receipt`.
        let receipt = actor().with_source(SOURCE_RECEIPT);
        let (row, _) = service::create_with_id(
            &pool,
            receipt,
            None,
            named(&cash, "ACK PERING DRIVETHRU"),
            &[item("ES TEH MANIS"), item("NASI GORENG")],
        )
        .await
        .unwrap();

        assert_eq!(row.name.as_deref(), Some("ACK Pering DriveThru"));
        assert_eq!(
            item_names(&pool, &row.id).await,
            ["es TEH manis", "Nasi Goreng"]
        );
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_keep_a_form_name_as_typed(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;

        let row = service::create(&pool, actor(), named(&cash, "es teh poci"))
            .await
            .unwrap();
        assert_eq!(row.name.as_deref(), Some("es teh poci"));

        let item = service::add_item(&pool, actor(), &row.id, item("MIXUE cone"))
            .await
            .unwrap();
        assert_eq!(item.name, "MIXUE cone");
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_tidy_only_the_name_a_chat_update_changes(pool: PgPool) {
        fixture(&pool, "IDR").await;
        let cash = wallet(&pool, "w_cash", "IDR").await;
        let chat = actor().with_source(SOURCE_CHAT);

        let row = service::create(&pool, actor(), named(&cash, "MIXUE"))
            .await
            .unwrap();

        // The patch resends the old name: left alone.
        let same = service::update(&pool, chat, &row.id, named(&cash, "MIXUE"), None)
            .await
            .unwrap();
        assert_eq!(same.name.as_deref(), Some("MIXUE"));

        // A rename to the same key in other case is not answered with the
        // row's own old spelling.
        let renamed = service::update(&pool, chat, &row.id, named(&cash, "mixue"), None)
            .await
            .unwrap();
        assert_eq!(renamed.name.as_deref(), Some("Mixue"));
    }

    // ------------------------------------------------------- preview, apply

    async fn untidy_ledger(pool: &PgPool) -> (String, String) {
        fixture(pool, "IDR").await;
        let cash = wallet(pool, "w_cash", "IDR").await;
        service::create(pool, actor(), named(&cash, "Paborito Coffee"))
            .await
            .unwrap();
        let row = service::create_with_items(
            pool,
            actor(),
            named(&cash, "PABORITO COFFEE"),
            &[item("es teh"), item("Croissant")],
        )
        .await
        .unwrap();
        let es_teh = service::list_items(pool, WORKSPACE, &row.id)
            .await
            .unwrap()
            .into_iter()
            .find(|item| item.name == "es teh")
            .unwrap()
            .id;
        (row.id, es_teh)
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_preview_only_the_names_that_change(pool: PgPool) {
        let (transaction_id, item_id) = untidy_ledger(&pool).await;

        let changes = names::preview(&pool, WORKSPACE).await.unwrap();
        let shape: Vec<_> = changes
            .iter()
            .map(|c| (c.kind, c.id.as_str(), c.from.as_str(), c.to.as_str()))
            .collect();
        assert_eq!(
            shape,
            [
                (
                    "transaction",
                    transaction_id.as_str(),
                    "PABORITO COFFEE",
                    "Paborito Coffee"
                ),
                ("item", item_id.as_str(), "es teh", "Es Teh"),
            ]
        );
        assert_eq!(changes[1].transaction_id, transaction_id);
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_apply_with_an_audit_row_each_and_skip_a_stale_one(pool: PgPool) {
        let (transaction_id, item_id) = untidy_ledger(&pool).await;

        // Another edit lands on the item between preview and apply.
        sqlx::query("UPDATE transaction_items SET name = 'es teh manis' WHERE id = $1")
            .bind(&item_id)
            .execute(&pool)
            .await
            .unwrap();

        let outcome = names::apply(
            &pool,
            actor(),
            &[
                TidyRequest {
                    kind: NameKind::Transaction,
                    id: transaction_id.clone(),
                    from: "PABORITO COFFEE".into(),
                },
                TidyRequest {
                    kind: NameKind::Item,
                    id: item_id.clone(),
                    from: "es teh".into(),
                },
            ],
        )
        .await
        .unwrap();

        assert_eq!((outcome.applied, outcome.skipped), (1, 1));
        let row = service::find(&pool, WORKSPACE, &transaction_id)
            .await
            .unwrap();
        assert_eq!(row.name.as_deref(), Some("Paborito Coffee"));
        assert_eq!(
            audit_actions(&pool, &transaction_id).await,
            ["transaction.created", "transaction.updated"]
        );
        assert_eq!(
            item_names(&pool, &transaction_id).await,
            ["es teh manis", "Croissant"]
        );
        assert_eq!(
            audit_actions(&pool, &item_id).await,
            ["transaction_item.created"]
        );
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_refuse_a_member(pool: PgPool) {
        fixture(&pool, "IDR").await;
        sqlx::query(
            "INSERT INTO users (id, email, password_hash)
             VALUES ('usr_member', 'm@example.com', 'x')",
        )
        .execute(&pool)
        .await
        .unwrap();
        sqlx::query(
            "INSERT INTO user_workspaces (id, workspace_id, user_id, role)
             VALUES ('m_member', $1, 'usr_member', 'member')",
        )
        .bind(WORKSPACE)
        .execute(&pool)
        .await
        .unwrap();

        let state = test_support::state(pool.clone(), test_support::NOWHERE);
        let bearer = |user: &str, role: Role| {
            let scope = Some((WORKSPACE, role));
            let ttl = std::time::Duration::from_secs(60);
            let token = token::issue_access_token(&state.config.jwt_secret, user, scope, ttl);
            format!("Bearer {}", token.unwrap().token)
        };
        let app = Router::new()
            .route(
                "/v1/transactions/tidy-names",
                get(handler::tidy_names_preview).post(handler::tidy_names_apply),
            )
            .with_state(state.clone());
        let call = |method: &str, authorization: String| {
            let body = if method == "POST" {
                r#"{"changes":[]}"#
            } else {
                ""
            };
            Request::builder()
                .method(method)
                .uri("/v1/transactions/tidy-names")
                .header("authorization", authorization)
                .header("content-type", "application/json")
                .body(Body::from(body))
                .unwrap()
        };

        for method in ["GET", "POST"] {
            let response = app
                .clone()
                .oneshot(call(method, bearer("usr_member", Role::Member)))
                .await
                .unwrap();
            assert_eq!(response.status(), 403, "{method} as a member");
        }
        let response = app
            .clone()
            .oneshot(call("GET", bearer(USER, Role::Owner)))
            .await
            .unwrap();
        assert_eq!(response.status(), 200);
    }
}
