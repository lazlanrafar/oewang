//! Receipts waiting for the reader, and the loop that keeps asking (D95).
//!
//! In-process, like the rate refresher and the statement import (D10): a
//! tokio task on a fixed tick, its state in `receipt_jobs`, so a restart
//! loses nothing and two replicas never take the same row. Not a worker
//! service, which stays a non-goal.
//!
//! The schedule backs off, 1, 2, 5, 10 and 30 minutes and then hourly, and
//! gives up a day after the receipt arrived (AI-12). A refusal that a retry
//! cannot fix (no total, no account, the wrong currency) ends the job at
//! once.

use std::time::Duration;

use chrono::{DateTime, Duration as ChronoDuration, Utc};
use oewang_db::repositories::receipts::{self as jobs, ReceiptJobRow};
use oewang_domain::{AppError, Result};

use crate::{
    audit::{Actor, SOURCE_RECEIPT, SOURCE_TELEGRAM},
    receipts::service::{read_and_save, Read},
    state::AppState,
    telegram::{render, reply},
};

pub const CHANNEL_WEB: &str = "web";
pub const CHANNEL_TELEGRAM: &str = "telegram";

/// How often the loop looks for due jobs.
const TICK: Duration = Duration::from_secs(30);

/// How many receipts one tick reads. The reader is the bottleneck, and a
/// reader that has just come back should not be handed a day's backlog at
/// once.
const BATCH: i64 = 3;

/// A job stuck in `processing` this long belonged to a process that died.
const STALE_AFTER_MINUTES: i64 = 10;

/// How long a receipt is retried before it is given up on.
pub const GIVE_UP_AFTER_HOURS: i64 = 24;

/// The wait before the next attempt, by attempts already made.
pub fn backoff(attempts: i32) -> ChronoDuration {
    let minutes = match attempts {
        ..=1 => 1,
        2 => 2,
        3 => 5,
        4 => 10,
        5 => 30,
        _ => 60,
    };
    ChronoDuration::minutes(minutes)
}

/// What to do with a job after one attempt.
#[derive(Debug, PartialEq, Eq)]
pub enum Next {
    Done(String),
    Retry(DateTime<Utc>, &'static str),
    Fail(String),
}

/// The decision, apart from the database, so the schedule is testable.
pub fn decide(read: &Read, attempts: i32, created_at: DateTime<Utc>, now: DateTime<Utc>) -> Next {
    match read {
        Read::Saved { transaction_id, .. } => Next::Done(transaction_id.clone()),
        Read::Busy(code) => {
            let next = now + backoff(attempts);
            if next > created_at + ChronoDuration::hours(GIVE_UP_AFTER_HOURS) {
                Next::Fail((*code).to_string())
            } else {
                Next::Retry(next, code)
            }
        }
        Read::Unreadable => Next::Fail(AppError::ReceiptUnreadable.code().to_string()),
        Read::NoAccount => Next::Fail("NO_ACCOUNT".into()),
        Read::CurrencyMismatch(_) => Next::Fail("CURRENCY_MISMATCH".into()),
    }
}

/// Queue a receipt the reader could not answer for. The first retry is a
/// minute away: the reader just failed, and asking again at once would
/// only fail again.
pub async fn enqueue(
    state: &AppState,
    workspace_id: &str,
    user_id: &str,
    vault_file_id: &str,
    channel: &str,
    chat_id: Option<i64>,
    session_id: Option<&str>,
) -> Result<ReceiptJobRow> {
    jobs::enqueue(
        &state.db,
        jobs::NewReceiptJob {
            id: &cuid2::create_id(),
            workspace_id,
            user_id,
            vault_file_id,
            channel,
            chat_id,
            session_id,
            first_attempt_at: Utc::now() + backoff(1),
        },
    )
    .await
    .map_err(internal)
}

/// Queue a web receipt for immediate auto-save and wake the worker loop so
/// it starts reading without waiting for the next tick (OEW-142).
pub async fn enqueue_now(
    state: &AppState,
    workspace_id: &str,
    user_id: &str,
    vault_file_id: &str,
    session_id: Option<&str>,
) -> Result<ReceiptJobRow> {
    let job = jobs::enqueue(
        &state.db,
        jobs::NewReceiptJob {
            id: &cuid2::create_id(),
            workspace_id,
            user_id,
            vault_file_id,
            channel: CHANNEL_WEB,
            chat_id: None,
            session_id,
            first_attempt_at: Utc::now(),
        },
    )
    .await
    .map_err(internal)?;
    state.receipt_wake.notify_one();
    Ok(job)
}

pub fn spawn(state: AppState) {
    tokio::spawn(async move {
        let mut ticker = tokio::time::interval(TICK);
        loop {
            tokio::select! {
                _ = ticker.tick() => {}
                _ = state.receipt_wake.notified() => {}
            }
            loop {
                match tick(&state).await {
                    Ok(0) => break,
                    Ok(_) => {}
                    Err(error) => {
                        tracing::warn!(%error, "receipt queue tick failed");
                        break;
                    }
                }
            }
        }
    });
}

/// One pass: free what a dead process held, then read what is due.
pub async fn tick(state: &AppState) -> Result<usize> {
    let stale = Utc::now() - ChronoDuration::minutes(STALE_AFTER_MINUTES);
    jobs::release_stale(&state.db, stale)
        .await
        .map_err(internal)?;

    let due = jobs::claim_due(&state.db, BATCH).await.map_err(internal)?;
    let count = due.len();
    for job in due {
        if let Err(error) = run(state, &job).await {
            // Logged by id and code only; never the receipt (OPS-3). The
            // job goes back to pending so the next tick can try again.
            tracing::warn!(job = %job.id, code = error.code(), "receipt job attempt failed");
            jobs::reschedule(
                &state.db,
                &job.id,
                Utc::now() + backoff(job.attempts),
                error.code(),
            )
            .await
            .map_err(internal)?;
        }
    }
    Ok(count)
}

async fn run(state: &AppState, job: &ReceiptJobRow) -> Result<()> {
    let actor = Actor {
        workspace_id: &job.workspace_id,
        user_id: &job.user_id,
        source: if job.channel == CHANNEL_TELEGRAM {
            SOURCE_TELEGRAM
        } else {
            SOURCE_RECEIPT
        },
    };

    // Queued before a suspension, read after it: wait, with the usual
    // backoff, rather than save into a workspace that is shut (CSL-5).
    // Removed or demoted since queueing is final: retrying cannot help, and
    // the job must not write in their name.
    match crate::auth::service::require_writer(&state.db, &job.workspace_id, &job.user_id).await {
        Err(error @ (AppError::NotAMember | AppError::InsufficientRole)) => {
            jobs::mark_failed(&state.db, &job.id, error.code())
                .await
                .map_err(internal)?;
            tracing::info!(job = %job.id, code = error.code(), "queued receipt given up");
            return Ok(());
        }
        other => other?,
    }
    let read = read_and_save(state, actor, &job.vault_file_id).await?;
    let next = decide(&read, job.attempts, job.created_at, Utc::now());

    match &next {
        Next::Done(transaction_id) => {
            let marked = jobs::mark_done(&state.db, &job.id, transaction_id)
                .await
                .map_err(internal)?;
            if !marked {
                // Closed by another save while the reader was running (OEW-142).
                return Ok(());
            }
            tracing::info!(job = %job.id, attempts = job.attempts, "queued receipt saved");
        }
        Next::Retry(at, code) => {
            jobs::reschedule(&state.db, &job.id, *at, code)
                .await
                .map_err(internal)?;
            return Ok(());
        }
        Next::Fail(code) => {
            jobs::mark_failed(&state.db, &job.id, code)
                .await
                .map_err(internal)?;
            tracing::info!(job = %job.id, %code, "queued receipt given up");
        }
    }

    let saved = match &next {
        Next::Done(transaction_id) => Some(transaction_id.as_str()),
        _ => None,
    };
    crate::push::service::receipt_finished(&state.db, job, saved).await;
    tell(state, job, &read).await;
    Ok(())
}

/// Tell the person how it ended, where they sent it. A web chat receipt
/// posts the saved card directly into its conversation (OEW-142); a message
/// that does not arrive does not undo the save.
async fn tell(state: &AppState, job: &ReceiptJobRow, read: &Read) {
    if job.channel == CHANNEL_WEB {
        if let (Some(session_id), Read::Saved { transaction_id, .. }) =
            (job.session_id.as_deref(), read)
        {
            if let Err(error) = crate::ai::service::post_card(
                &state.db,
                &job.workspace_id,
                session_id,
                transaction_id,
            )
            .await
            {
                tracing::warn!(
                    job = %job.id,
                    code = error.code(),
                    "saved receipt chat card failed"
                );
            }
        }
        return;
    }
    if job.channel != CHANNEL_TELEGRAM {
        return;
    }
    let (Some(bot), Some(chat_id)) = (&state.telegram, job.chat_id) else {
        return;
    };

    let sent = match read {
        Read::Saved {
            transaction_id,
            check,
            ..
        } => match reply::saved(&state.db, &job.workspace_id, transaction_id, check).await {
            Ok(message) => bot
                .client
                .send_message(chat_id, &message.text, Some(&message.keyboard))
                .await
                .map(|_| ()),
            Err(error) => {
                tracing::warn!(job = %job.id, code = error.code(), "saved receipt reply failed");
                return;
            }
        },
        Read::Busy(_) => bot
            .client
            .send_message(chat_id, render::QUEUE_GAVE_UP, None)
            .await
            .map(|_| ()),
        Read::Unreadable => bot
            .client
            .send_message(chat_id, render::RECEIPT_UNREADABLE, None)
            .await
            .map(|_| ()),
        Read::NoAccount => bot
            .client
            .send_message(chat_id, render::NO_ACCOUNT, None)
            .await
            .map(|_| ()),
        Read::CurrencyMismatch(currency) => bot
            .client
            .send_message(chat_id, &render::currency_mismatch(currency), None)
            .await
            .map(|_| ()),
    };

    if let Err(error) = sent {
        tracing::warn!(job = %job.id, %error, "receipt queue reply not delivered");
    }
}

fn internal(error: sqlx::Error) -> AppError {
    AppError::Internal(anyhow::anyhow!(error))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(hours: i64) -> DateTime<Utc> {
        Utc.with_ymd_and_hms(2026, 11, 5, 12, 0, 0).unwrap() + ChronoDuration::hours(hours)
    }

    use chrono::TimeZone;

    #[test]
    fn should_back_off_then_settle_at_an_hour() {
        let minutes: Vec<i64> = (1..=8).map(|n| backoff(n).num_minutes()).collect();
        assert_eq!(minutes, vec![1, 2, 5, 10, 30, 60, 60, 60]);
    }

    #[test]
    fn should_retry_a_busy_reader_within_the_day() {
        let next = decide(&Read::Busy("EXTRACTION_NO_ANSWER"), 2, at(0), at(1));
        assert_eq!(
            next,
            Next::Retry(at(1) + ChronoDuration::minutes(2), "EXTRACTION_NO_ANSWER")
        );
    }

    #[test]
    fn should_give_up_a_day_after_the_receipt_arrived() {
        let next = decide(&Read::Busy("AI_UNAVAILABLE"), 30, at(0), at(24));
        assert_eq!(next, Next::Fail("AI_UNAVAILABLE".into()));
    }

    #[test]
    fn should_end_at_once_on_what_a_retry_cannot_fix() {
        assert_eq!(
            decide(&Read::Unreadable, 1, at(0), at(0)),
            Next::Fail("RECEIPT_UNREADABLE".into())
        );
        assert_eq!(
            decide(&Read::CurrencyMismatch("USD".into()), 1, at(0), at(0)),
            Next::Fail("CURRENCY_MISMATCH".into())
        );
    }

    #[test]
    fn should_finish_with_the_saved_transaction() {
        let read = Read::Saved {
            transaction_id: "t1".into(),
            check: vec![],
            created: true,
        };
        assert_eq!(decide(&read, 3, at(0), at(2)), Next::Done("t1".into()));
    }
}

#[cfg(test)]
mod db_tests {
    use chrono::{Duration as ChronoDuration, Utc};
    use oewang_db::repositories::receipts as jobs;
    use oewang_domain::ledger::TransactionType;
    use sqlx::PgPool;

    use crate::{
        audit::{Actor, SOURCE_RECEIPT},
        transactions::service::{self as transactions, ReaderSave, TransactionInput},
    };

    const WORKSPACE: &str = "ws_rq";
    const USER: &str = "usr_rq";

    async fn fixture(pool: &PgPool) {
        for sql in [
            "INSERT INTO users (id, email, password_hash) VALUES ('usr_rq', 'rq@example.com', 'x')",
            "INSERT INTO workspaces (id, name, slug, currency_code) VALUES ('ws_rq', 'R', 'r', 'IDR')",
            "INSERT INTO vault_files (id, workspace_id, name, key, size, type, status)
             VALUES ('f1', 'ws_rq', 'a.jpg', 'wsp/ws_rq/f1', 10, 'image/jpeg', 'ready'),
                    ('f2', 'ws_rq', 'b.jpg', 'wsp/ws_rq/f2', 10, 'image/jpeg', 'ready')",
            "INSERT INTO user_workspaces (id, workspace_id, user_id, role)
             VALUES ('m_rq', 'ws_rq', 'usr_rq', 'owner')",
            "INSERT INTO wallets (id, workspace_id, name, currency_code)
             VALUES ('w_rq', 'ws_rq', 'Cash', 'IDR')",
        ] {
            sqlx::query(sql).execute(pool).await.unwrap();
        }
    }

    fn job<'a>(id: &'a str, file: &'a str, at: chrono::DateTime<Utc>) -> jobs::NewReceiptJob<'a> {
        jobs::NewReceiptJob {
            id,
            workspace_id: WORKSPACE,
            user_id: USER,
            vault_file_id: file,
            channel: "web",
            chat_id: None,
            session_id: None,
            first_attempt_at: at,
        }
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_keep_one_job_per_file(pool: PgPool) {
        fixture(&pool).await;
        let first = jobs::enqueue(&pool, job("j1", "f1", Utc::now()))
            .await
            .unwrap();
        let again = jobs::enqueue(&pool, job("j2", "f1", Utc::now()))
            .await
            .unwrap();
        assert_eq!(
            first.id, again.id,
            "queuing the same receipt twice is one request"
        );
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_claim_only_what_is_due_and_count_the_attempt(pool: PgPool) {
        fixture(&pool).await;
        jobs::enqueue(
            &pool,
            job("due", "f1", Utc::now() - ChronoDuration::minutes(1)),
        )
        .await
        .unwrap();
        jobs::enqueue(
            &pool,
            job("later", "f2", Utc::now() + ChronoDuration::hours(1)),
        )
        .await
        .unwrap();

        let claimed = jobs::claim_due(&pool, 10).await.unwrap();
        assert_eq!(claimed.len(), 1);
        assert_eq!(claimed[0].id, "due");
        assert_eq!(claimed[0].status, "processing");
        assert_eq!(claimed[0].attempts, 1);

        assert!(
            jobs::claim_due(&pool, 10).await.unwrap().is_empty(),
            "a claimed job is not claimed twice"
        );
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_release_a_job_a_dead_process_held(pool: PgPool) {
        fixture(&pool).await;
        jobs::enqueue(
            &pool,
            job("j1", "f1", Utc::now() - ChronoDuration::minutes(1)),
        )
        .await
        .unwrap();
        jobs::claim_due(&pool, 10).await.unwrap();

        let released = jobs::release_stale(&pool, Utc::now() + ChronoDuration::minutes(1))
            .await
            .unwrap();
        assert_eq!(released, 1);
        assert_eq!(jobs::claim_due(&pool, 10).await.unwrap().len(), 1);
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_tell_the_web_once(pool: PgPool) {
        fixture(&pool).await;
        jobs::enqueue(&pool, job("j1", "f1", Utc::now()))
            .await
            .unwrap();
        jobs::mark_failed(&pool, "j1", "AI_UNAVAILABLE")
            .await
            .unwrap();

        let notices = jobs::unseen_notices(&pool, WORKSPACE, USER).await.unwrap();
        assert_eq!(notices.len(), 1);
        assert_eq!(notices[0].last_error.as_deref(), Some("AI_UNAVAILABLE"));

        jobs::mark_seen(&pool, WORKSPACE, USER, &["j1".to_string()])
            .await
            .unwrap();
        assert!(jobs::unseen_notices(&pool, WORKSPACE, USER)
            .await
            .unwrap()
            .is_empty());

        let other = jobs::unseen_notices(&pool, "ws_other", USER).await.unwrap();
        assert!(other.is_empty(), "scoped by workspace");
    }

    /// Removed or demoted after queueing: the job ends at once instead of
    /// retrying for a day and writing a transaction in their name.
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_fail_a_job_whose_sender_can_no_longer_write(pool: PgPool) {
        fixture(&pool).await;
        let due = Utc::now() - ChronoDuration::minutes(1);
        jobs::enqueue(&pool, job("demoted", "f1", due))
            .await
            .unwrap();
        sqlx::query("UPDATE user_workspaces SET role = 'member' WHERE id = 'm_rq'")
            .execute(&pool)
            .await
            .unwrap();

        let state = crate::test_support::state(pool.clone(), crate::test_support::NOWHERE);
        super::tick(&state).await.unwrap();

        let (status, error): (String, Option<String>) =
            sqlx::query_as("SELECT status, last_error FROM receipt_jobs WHERE id = 'demoted'")
                .fetch_one(&pool)
                .await
                .unwrap();
        assert_eq!(status, "failed");
        assert_eq!(error.as_deref(), Some("INSUFFICIENT_ROLE"));

        sqlx::query("UPDATE user_workspaces SET deleted_at = now() WHERE id = 'm_rq'")
            .execute(&pool)
            .await
            .unwrap();
        jobs::enqueue(&pool, job("removed", "f2", due))
            .await
            .unwrap();
        super::tick(&state).await.unwrap();

        let error: Option<String> =
            sqlx::query_scalar("SELECT last_error FROM receipt_jobs WHERE id = 'removed'")
                .fetch_one(&pool)
                .await
                .unwrap();
        assert_eq!(error.as_deref(), Some("NOT_A_MEMBER"));
    }

    // ------------------------------------------- a queued receipt saved once

    fn receipt(files: &[String]) -> TransactionInput<'_> {
        TransactionInput {
            kind: TransactionType::Expense,
            wallet_id: "w_rq",
            to_wallet_id: None,
            category_id: None,
            amount: "87500".parse().unwrap(),
            to_amount: None,
            original_amount: None,
            original_currency_code: None,
            exchange_rate: None,
            requested_base_rate: None,
            date: Utc::now(),
            name: Some("Warung"),
            description: None,
            attachment_ids: Some(files),
        }
    }

    fn reader() -> Actor<'static> {
        Actor {
            workspace_id: WORKSPACE,
            user_id: USER,
            source: SOURCE_RECEIPT,
        }
    }

    async fn saved_with_file(pool: &PgPool, file: &str) -> i64 {
        sqlx::query_scalar(
            "SELECT count(*) FROM transaction_attachments a
             JOIN transactions t ON t.id = a.transaction_id
             WHERE a.vault_file_id = $1 AND a.deleted_at IS NULL AND t.deleted_at IS NULL",
        )
        .bind(file)
        .fetch_one(pool)
        .await
        .unwrap()
    }

    async fn audited(pool: &PgPool, action: &str) -> Vec<String> {
        sqlx::query_scalar("SELECT entity_id FROM audit_logs WHERE action = $1")
            .bind(action)
            .fetch_all(pool)
            .await
            .unwrap()
    }

    async fn job_row(pool: &PgPool) -> (String, Option<String>, bool) {
        sqlx::query_as(
            "SELECT status, transaction_id, seen_at IS NOT NULL FROM receipt_jobs WHERE id = 'j1'",
        )
        .fetch_one(pool)
        .await
        .unwrap()
    }

    fn files() -> Vec<String> {
        vec!["f1".to_string()]
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_end_the_queued_job_when_the_user_confirms_the_receipt(pool: PgPool) {
        fixture(&pool).await;
        jobs::enqueue(
            &pool,
            job("j1", "f1", Utc::now() - ChronoDuration::minutes(1)),
        )
        .await
        .unwrap();

        let files = files();
        let confirmed = transactions::create(&pool, Actor::web(WORKSPACE, USER), receipt(&files))
            .await
            .unwrap();

        assert_eq!(
            job_row(&pool).await,
            ("done".into(), Some(confirmed.id.clone()), true),
            "ended with the user's transaction, and nothing left to tell"
        );
        assert_eq!(
            audited(&pool, "receipt_job.closed").await,
            vec!["j1".to_string()]
        );
        assert!(
            jobs::claim_due(&pool, 10).await.unwrap().is_empty(),
            "the queue has nothing left to save"
        );
        assert_eq!(saved_with_file(&pool, "f1").await, 1);
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_not_save_a_receipt_the_user_confirmed_while_the_reader_read_it(pool: PgPool) {
        fixture(&pool).await;
        jobs::enqueue(
            &pool,
            job("j1", "f1", Utc::now() - ChronoDuration::minutes(1)),
        )
        .await
        .unwrap();
        // The queue took the job and is reading the photo...
        assert_eq!(jobs::claim_due(&pool, 10).await.unwrap().len(), 1);

        // ...when the user confirms the same file from the panel.
        let files = files();
        let confirmed = transactions::create(&pool, Actor::web(WORKSPACE, USER), receipt(&files))
            .await
            .unwrap();

        let save = transactions::create_read_receipt(&pool, reader(), receipt(&files), &[])
            .await
            .unwrap();
        match save {
            ReaderSave::Already(id) => assert_eq!(id, confirmed.id),
            ReaderSave::Created(_) => panic!("the reader saved the receipt a second time"),
        }
        assert_eq!(saved_with_file(&pool, "f1").await, 1);
        assert_eq!(
            audited(&pool, "transaction.created").await,
            vec![confirmed.id]
        );
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_leave_the_readers_own_job_for_the_queue_to_finish(pool: PgPool) {
        fixture(&pool).await;
        jobs::enqueue(
            &pool,
            job("j1", "f1", Utc::now() - ChronoDuration::minutes(1)),
        )
        .await
        .unwrap();
        jobs::claim_due(&pool, 10).await.unwrap();

        let files = files();
        let save = transactions::create_read_receipt(&pool, reader(), receipt(&files), &[])
            .await
            .unwrap();
        assert!(matches!(save, ReaderSave::Created(_)));
        assert_eq!(
            job_row(&pool).await,
            ("processing".into(), None, false),
            "the queue marks it done and tells the person, not the save"
        );
        assert!(audited(&pool, "receipt_job.closed").await.is_empty());
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_not_duplicate_when_panel_confirms_after_the_queue_saved(pool: PgPool) {
        fixture(&pool).await;
        jobs::enqueue(
            &pool,
            job("j1", "f1", Utc::now() - ChronoDuration::minutes(1)),
        )
        .await
        .unwrap();
        jobs::claim_due(&pool, 10).await.unwrap();

        let files = files();
        let queued = match transactions::create_read_receipt(&pool, reader(), receipt(&files), &[])
            .await
            .unwrap()
        {
            ReaderSave::Created(id) => id,
            ReaderSave::Already(_) => panic!("expected first save to create"),
        };
        assert!(jobs::mark_done(&pool, "j1", &queued).await.unwrap());

        // Panel confirms afterwards with source = receipt (or even web on a queued file).
        let (again, created) =
            transactions::create_with_id(&pool, reader(), None, receipt(&files), &[])
                .await
                .unwrap();
        assert!(
            !created,
            "a late confirm must not write a second transaction"
        );
        assert_eq!(again.id, queued);
        assert_eq!(saved_with_file(&pool, "f1").await, 1);
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_not_duplicate_two_receipt_confirms_without_a_queue_row(pool: PgPool) {
        fixture(&pool).await;
        let files = files();

        let (first, created_first) =
            transactions::create_with_id(&pool, reader(), None, receipt(&files), &[])
                .await
                .unwrap();
        let (second, created_second) =
            transactions::create_with_id(&pool, reader(), None, receipt(&files), &[])
                .await
                .unwrap();

        assert!(created_first);
        assert!(!created_second);
        assert_eq!(first.id, second.id);
        assert_eq!(saved_with_file(&pool, "f1").await, 1);
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_not_let_late_mark_done_overwrite_a_closed_job(pool: PgPool) {
        fixture(&pool).await;
        jobs::enqueue(
            &pool,
            job("j1", "f1", Utc::now() - ChronoDuration::minutes(1)),
        )
        .await
        .unwrap();
        jobs::claim_due(&pool, 10).await.unwrap();

        let files = files();
        let confirmed = transactions::create(&pool, Actor::web(WORKSPACE, USER), receipt(&files))
            .await
            .unwrap();
        // Job is already closed to `confirmed.id` by `create`.
        assert!(
            !jobs::mark_done(&pool, "j1", &confirmed.id).await.unwrap(),
            "mark_done only transitions processing rows"
        );
        assert_eq!(
            job_row(&pool).await,
            ("done".into(), Some(confirmed.id), true)
        );
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_reset_a_failed_job_on_retry_and_keep_session_id(pool: PgPool) {
        fixture(&pool).await;
        sqlx::query(
            "INSERT INTO ai_sessions (id, workspace_id, title)
             VALUES ('s1', 'ws_rq', 'Receipt')",
        )
        .execute(&pool)
        .await
        .unwrap();

        let mut initial = job("j1", "f1", Utc::now());
        initial.session_id = Some("s1");
        let created = jobs::enqueue(&pool, initial).await.unwrap();
        assert_eq!(created.session_id.as_deref(), Some("s1"));

        jobs::mark_failed(&pool, "j1", "AI_UNAVAILABLE")
            .await
            .unwrap();
        let retried = jobs::enqueue(&pool, job("j2", "f1", Utc::now()))
            .await
            .unwrap();
        assert_eq!(retried.id, "j1");
        assert_eq!(retried.status, "pending");
        assert_eq!(retried.attempts, 0);
        assert_eq!(retried.last_error, None);
        assert_eq!(retried.session_id.as_deref(), Some("s1"));
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_post_saved_card_into_the_chat_session_when_web_job_finishes(pool: PgPool) {
        fixture(&pool).await;
        sqlx::query(
            "INSERT INTO ai_sessions (id, workspace_id, title)
             VALUES ('s1', 'ws_rq', 'Receipt')",
        )
        .execute(&pool)
        .await
        .unwrap();

        let files = files();
        let tx = transactions::create(&pool, reader(), receipt(&files))
            .await
            .unwrap();

        let mut j = job("j1", "f1", Utc::now());
        j.session_id = Some("s1");
        let row = jobs::enqueue(&pool, j).await.unwrap();

        let state = crate::test_support::state(pool.clone(), "http://127.0.0.1:1");
        super::tell(
            &state,
            &row,
            &super::Read::Saved {
                transaction_id: tx.id.clone(),
                check: vec![],
                created: true,
            },
        )
        .await;

        let conversation = crate::ai::service::get(&pool, WORKSPACE, "s1")
            .await
            .unwrap();
        assert_eq!(conversation.session.title, "Warung");
        assert_eq!(conversation.messages.len(), 1);
        let card_tx = conversation.messages[0]
            .attachments
            .as_ref()
            .and_then(|v| v["tool_calls"][0]["artifact"]["payload"]["transaction_id"].as_str());
        assert_eq!(card_tx, Some(tx.id.as_str()));
    }
}
