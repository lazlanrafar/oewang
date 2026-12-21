//! Service tests for chat sessions and for one turn.
//!
//! Against a real database, like the other services: the rules that matter
//! are the workspace scope, the soft delete taking the messages with it,
//! and the audit row landing in the same transaction.
//!
//! The turn tests drive the pump with a scripted stream. No model is reached
//! from here, and none should be: what is under test is which rows exist
//! afterwards, including after a caller hangs up (CHAT-9).

use oewang_clients::{Owe1ClientError, StreamEvent};
use oewang_domain::{AppError, Page, Role};
use serde_json::{json, Value};
use sqlx::PgPool;
use tokio::sync::mpsc;

use crate::{
    ai::{
        service,
        stream::{self, EventSource, Frame, NextEvent, Sealer, TurnArtifacts},
        turns::{Artifact, TurnStore},
    },
    audit::Actor,
};

/// Long enough that no test here is racing it: what these tests are
/// about is the events, not the deadline (SEC-19).
const STREAM_DEADLINE: std::time::Duration = std::time::Duration::from_secs(120);

const WORKSPACE: &str = "ws_test";
const OTHER_WORKSPACE: &str = "ws_other";
const USER: &str = "usr_test";

fn actor() -> Actor<'static> {
    Actor::web(WORKSPACE, USER)
}

async fn fixture(pool: &PgPool) {
    sqlx::query(
        "INSERT INTO users (id, email, password_hash) VALUES ($1, 'test@example.com', 'x')",
    )
    .bind(USER)
    .execute(pool)
    .await
    .unwrap();

    for (id, slug) in [(WORKSPACE, "test"), (OTHER_WORKSPACE, "other")] {
        sqlx::query(
            "INSERT INTO workspaces (id, name, slug, currency_code) VALUES ($1, 'Test', $2, 'IDR')",
        )
        .bind(id)
        .bind(slug)
        .execute(pool)
        .await
        .unwrap();
    }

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

/// A wallet and a category, so a turn has a workspace to describe.
async fn ledger_fixture(pool: &PgPool) {
    sqlx::query(
        "INSERT INTO wallets (id, workspace_id, name, currency_code, balance, is_default)
         VALUES ('wal_cash', $1, 'Cash', 'IDR', 250000.0000, true)",
    )
    .bind(WORKSPACE)
    .execute(pool)
    .await
    .unwrap();

    sqlx::query(
        "INSERT INTO categories (id, workspace_id, name, type)
         VALUES ('cat_food', $1, 'Food', 'expense')",
    )
    .bind(WORKSPACE)
    .execute(pool)
    .await
    .unwrap();
}

/// A scripted stream, standing in for the AI service.
struct Scripted(std::vec::IntoIter<Result<StreamEvent, Owe1ClientError>>);

impl Scripted {
    fn new(events: Vec<(&str, Value)>) -> Self {
        Self(
            events
                .into_iter()
                .map(|(name, payload)| {
                    Ok(StreamEvent {
                        name: name.to_string(),
                        data: serde_json::to_vec(&payload).unwrap(),
                    })
                })
                .collect::<Vec<_>>()
                .into_iter(),
        )
    }
}

impl EventSource for Scripted {
    async fn next(&mut self) -> NextEvent {
        self.0.next()
    }
}

async fn messages(pool: &PgPool, session_id: &str) -> Vec<(String, String)> {
    sqlx::query_as::<_, (String, String)>(
        "SELECT role, content FROM ai_messages
         WHERE session_id = $1 AND deleted_at IS NULL ORDER BY created_at, id",
    )
    .bind(session_id)
    .fetch_all(pool)
    .await
    .unwrap()
}

async fn audit_actions(pool: &PgPool, entity_id: &str) -> Vec<String> {
    sqlx::query_scalar::<_, String>(
        "SELECT action FROM audit_logs WHERE entity_id = $1 ORDER BY created_at, id",
    )
    .bind(entity_id)
    .fetch_all(pool)
    .await
    .unwrap()
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_create_a_session_with_a_default_title(pool: PgPool) {
    fixture(&pool).await;

    let session = service::create(&pool, actor(), None).await.unwrap();

    assert_eq!(session.title, service::DEFAULT_TITLE);
    assert_eq!(
        audit_actions(&pool, &session.id).await,
        ["ai_session.created"]
    );
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_a_blank_title(pool: PgPool) {
    fixture(&pool).await;

    let error = service::create(&pool, actor(), Some("   "))
        .await
        .unwrap_err();

    assert_eq!(error.code(), "VALIDATION_FAILED");
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_list_sessions_newest_activity_first(pool: PgPool) {
    fixture(&pool).await;

    let first = service::create(&pool, actor(), Some("First"))
        .await
        .unwrap();
    let second = service::create(&pool, actor(), Some("Second"))
        .await
        .unwrap();

    // A message in the older session moves it back to the top (CHAT-1).
    service::append_message(&pool, WORKSPACE, &first.id, "user", "hello", None)
        .await
        .unwrap();

    let (rows, total) = service::list(&pool, WORKSPACE, Page::new(None, None))
        .await
        .unwrap();

    assert_eq!(total, 2);
    assert_eq!(rows[0].id, first.id);
    assert_eq!(rows[0].message_count, 1);
    assert_eq!(rows[0].last_message.as_deref(), Some("hello"));
    assert_eq!(rows[1].id, second.id);
    assert_eq!(rows[1].message_count, 0);
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_not_list_another_workspaces_sessions(pool: PgPool) {
    fixture(&pool).await;
    service::create(&pool, actor(), Some("Mine")).await.unwrap();
    service::create(&pool, Actor::web(OTHER_WORKSPACE, USER), Some("Theirs"))
        .await
        .unwrap();

    let (rows, total) = service::list(&pool, WORKSPACE, Page::new(None, None))
        .await
        .unwrap();

    assert_eq!(total, 1);
    assert_eq!(rows[0].title, "Mine");
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_read_a_conversation_oldest_message_first(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();

    service::append_message(&pool, WORKSPACE, &session.id, "user", "first", None)
        .await
        .unwrap();
    service::append_message(&pool, WORKSPACE, &session.id, "assistant", "second", None)
        .await
        .unwrap();

    let conversation = service::get(&pool, WORKSPACE, &session.id).await.unwrap();

    let contents: Vec<&str> = conversation
        .messages
        .iter()
        .map(|m| m.content.as_str())
        .collect();
    assert_eq!(contents, ["first", "second"]);
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_a_session_from_another_workspace(pool: PgPool) {
    fixture(&pool).await;
    let theirs = service::create(&pool, Actor::web(OTHER_WORKSPACE, USER), None)
        .await
        .unwrap();

    let error = service::get(&pool, WORKSPACE, &theirs.id)
        .await
        .unwrap_err();

    assert!(matches!(error, AppError::SessionNotFound));
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_rename_a_session(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();

    let renamed = service::rename(&pool, actor(), &session.id, "Food last month")
        .await
        .unwrap();

    assert_eq!(renamed.title, "Food last month");
    assert_eq!(
        audit_actions(&pool, &session.id).await,
        ["ai_session.created", "ai_session.renamed"]
    );
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_to_rename_a_session_in_another_workspace(pool: PgPool) {
    fixture(&pool).await;
    let theirs = service::create(&pool, Actor::web(OTHER_WORKSPACE, USER), None)
        .await
        .unwrap();

    let error = service::rename(&pool, actor(), &theirs.id, "Mine now")
        .await
        .unwrap_err();

    assert!(matches!(error, AppError::SessionNotFound));
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_soft_delete_a_session_with_its_messages(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();
    service::append_message(&pool, WORKSPACE, &session.id, "user", "hello", None)
        .await
        .unwrap();

    service::delete(&pool, actor(), &session.id).await.unwrap();

    assert!(matches!(
        service::get(&pool, WORKSPACE, &session.id)
            .await
            .unwrap_err(),
        AppError::SessionNotFound
    ));

    // Soft delete only: the rows are still there, marked (OPS-2).
    let rows: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM ai_messages WHERE session_id = $1 AND deleted_at IS NOT NULL",
    )
    .bind(&session.id)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(rows, 1);

    assert_eq!(
        audit_actions(&pool, &session.id).await,
        ["ai_session.created", "ai_session.deleted"]
    );
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_to_delete_twice(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();
    service::delete(&pool, actor(), &session.id).await.unwrap();

    let error = service::delete(&pool, actor(), &session.id)
        .await
        .unwrap_err();

    assert!(matches!(error, AppError::SessionNotFound));
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_a_message_in_a_session_from_another_workspace(pool: PgPool) {
    fixture(&pool).await;
    let theirs = service::create(&pool, Actor::web(OTHER_WORKSPACE, USER), None)
        .await
        .unwrap();

    let error = service::append_message(&pool, WORKSPACE, &theirs.id, "user", "hello", None)
        .await
        .unwrap_err();

    assert!(matches!(error, AppError::SessionNotFound));
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_an_unknown_message_role(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();

    let error = service::append_message(&pool, WORKSPACE, &session.id, "tool", "x", None)
        .await
        .unwrap_err();

    assert_eq!(error.code(), "VALIDATION_FAILED");
}

// ------------------------------------------------------------- one turn

#[sqlx::test(migrations = "../../migrations")]
async fn should_store_the_user_message_when_a_turn_begins(pool: PgPool) {
    fixture(&pool).await;
    ledger_fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();

    let turn = service::begin_turn(
        &pool,
        WORKSPACE,
        USER,
        Role::Owner,
        &session.id,
        "  How much did I spend on food?  ",
        &[],
    )
    .await
    .unwrap();

    assert_eq!(
        messages(&pool, &session.id).await,
        [(
            "user".to_string(),
            "How much did I spend on food?".to_string()
        )]
    );
    // The user's own message is the turn, not part of its history.
    assert!(turn.history.is_empty());
    assert_eq!(turn.role, "owner");
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_describe_the_workspace_with_figures_it_did_not_compute(pool: PgPool) {
    fixture(&pool).await;
    ledger_fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();

    let turn = service::begin_turn(
        &pool,
        WORKSPACE,
        USER,
        Role::Member,
        &session.id,
        "hello",
        &[],
    )
    .await
    .unwrap();

    assert_eq!(turn.context.currency_code, "IDR");
    assert_eq!(turn.context.wallets.len(), 1);
    assert_eq!(turn.context.categories.len(), 1);

    // Money is a string on the wire, read from the balance column (D12, D27).
    let body: Value = serde_json::to_value(&turn).unwrap();
    assert_eq!(
        body["context"]["wallets"][0]["balance"],
        json!("250000.0000")
    );
    assert_eq!(body["settings"]["response_language"], json!("auto"));
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_carry_the_earlier_messages_as_history(pool: PgPool) {
    fixture(&pool).await;
    ledger_fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();
    service::append_message(&pool, WORKSPACE, &session.id, "user", "first", None)
        .await
        .unwrap();
    service::append_message(&pool, WORKSPACE, &session.id, "assistant", "answer", None)
        .await
        .unwrap();

    let turn = service::begin_turn(
        &pool,
        WORKSPACE,
        USER,
        Role::Owner,
        &session.id,
        "second",
        &[],
    )
    .await
    .unwrap();

    let history: Vec<&str> = turn.history.iter().map(|m| m.content.as_str()).collect();
    assert_eq!(history, ["first", "answer"]);
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_a_turn_in_a_session_from_another_workspace(pool: PgPool) {
    fixture(&pool).await;
    let theirs = service::create(&pool, Actor::web(OTHER_WORKSPACE, USER), None)
        .await
        .unwrap();

    let error = service::begin_turn(&pool, WORKSPACE, USER, Role::Owner, &theirs.id, "hi", &[])
        .await
        .unwrap_err();

    assert!(matches!(error, AppError::SessionNotFound));
    assert!(messages(&pool, &theirs.id).await.is_empty());
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_a_turn_with_an_empty_message(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();

    let error = service::begin_turn(&pool, WORKSPACE, USER, Role::Owner, &session.id, "  ", &[])
        .await
        .unwrap_err();

    assert_eq!(error.code(), "VALIDATION_FAILED");
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_an_attachment_this_workspace_does_not_have(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();

    let error = service::begin_turn(
        &pool,
        WORKSPACE,
        USER,
        Role::Owner,
        &session.id,
        "what is this",
        &["vf_nope".to_string()],
    )
    .await
    .unwrap_err();

    assert!(matches!(error, AppError::FileNotFound));
    assert!(messages(&pool, &session.id).await.is_empty());
}

/// PLN-4: a turn past the plan's monthly tokens is refused before the
/// user's message is written, for the web chat and Telegram alike. The turn
/// that crossed the limit was never interrupted: only the next one is.
#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_a_turn_once_the_plans_tokens_are_used_up(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();
    for sql in [
        "INSERT INTO plans (id, name, max_tokens_month) VALUES ('p_small', 'Small', 10)",
        "UPDATE workspaces SET plan_id = 'p_small' WHERE id = 'ws_test'",
    ] {
        sqlx::query(sql).execute(&pool).await.unwrap();
    }
    // The previous turn, recorded after it finished, took the workspace past.
    crate::usage::TurnMeter::for_channel(USER, "web")
        .record(&pool, WORKSPACE, Some(&json!({ "input": 8, "output": 4 })))
        .await;

    let error = service::begin_turn(&pool, WORKSPACE, USER, Role::Owner, &session.id, "hi", &[])
        .await
        .unwrap_err();

    assert!(matches!(error, AppError::QuotaTokensExceeded), "{error:?}");
    assert!(messages(&pool, &session.id).await.is_empty());
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_store_the_assistant_message_when_the_stream_ends(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();
    let (sender, mut receiver) = mpsc::channel::<Frame>(16);

    let events = Scripted::new(vec![
        ("token", json!({ "text": "You spent " })),
        ("token", json!({ "text": "50,000." })),
        (
            "done",
            json!({ "message_id": null, "usage": { "input": 12, "output": 4 } }),
        ),
    ]);

    stream::pump(
        events,
        sender,
        pool.clone(),
        WORKSPACE.to_string(),
        session.id.clone(),
        // No context: encryption off, so the frames are the plain payloads.
        Sealer::new(None),
        STREAM_DEADLINE,
        None,
        crate::usage::TurnMeter::for_channel("user", "web"),
    )
    .await;

    assert_eq!(
        messages(&pool, &session.id).await,
        [("assistant".to_string(), "You spent 50,000.".to_string())]
    );

    let mut frames = Vec::new();
    while let Some(frame) = receiver.recv().await {
        frames.push(frame);
    }
    let names: Vec<&str> = frames.iter().map(|f| f.name.as_str()).collect();
    assert_eq!(names, ["token", "token", "done"]);

    // `message_id` names the stored row, which the AI service cannot know.
    let done: Value = serde_json::from_str(&frames[2].data).unwrap();
    let stored: String = sqlx::query_scalar("SELECT id FROM ai_messages WHERE role = 'assistant'")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(done["message_id"], json!(stored));
    assert_eq!(done["usage"]["output"], json!(4));
}

/// D128: a turn that fails after the model ran still spent its tokens, and
/// the AI service sends them on the `error` event.
#[sqlx::test(migrations = "../../migrations")]
async fn should_record_the_tokens_of_a_turn_that_ends_in_an_error(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();
    let (sender, _receiver) = mpsc::channel::<Frame>(16);

    let events = Scripted::new(vec![
        ("token", json!({ "text": "Let me" })),
        (
            "error",
            json!({ "code": "AI_UNAVAILABLE", "usage": { "input": 30, "output": 2 } }),
        ),
    ]);

    stream::pump(
        events,
        sender,
        pool.clone(),
        WORKSPACE.to_string(),
        session.id.clone(),
        Sealer::new(None),
        STREAM_DEADLINE,
        None,
        crate::usage::TurnMeter::for_channel(USER, "web"),
    )
    .await;

    let tokens: i64 = sqlx::query_scalar(
        "SELECT (input_tokens + output_tokens)::bigint FROM ai_usage WHERE workspace_id = $1",
    )
    .bind(WORKSPACE)
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(tokens, 32);
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_store_the_words_either_side_of_a_tool_as_two_paragraphs(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();
    let (sender, mut receiver) = mpsc::channel::<Frame>(16);

    let events = Scripted::new(vec![
        ("token", json!({ "text": "Let me check." })),
        (
            "tool_call",
            json!({ "id": "t1", "name": "get_burn_rate", "args": {} }),
        ),
        (
            "tool_result",
            json!({ "id": "t1", "ok": true, "summary": "x" }),
        ),
        ("token", json!({ "text": "Your burn rate" })),
        ("done", json!({ "message_id": null, "usage": null })),
    ]);

    stream::pump(
        events,
        sender,
        pool.clone(),
        WORKSPACE.to_string(),
        session.id.clone(),
        Sealer::new(None),
        STREAM_DEADLINE,
        None,
        crate::usage::TurnMeter::for_channel("user", "web"),
    )
    .await;
    while receiver.recv().await.is_some() {}

    assert_eq!(
        messages(&pool, &session.id).await,
        [(
            "assistant".to_string(),
            "Let me check.\n\nYour burn rate".to_string()
        )]
    );
}

/// CHAT-18
#[sqlx::test(migrations = "../../migrations")]
async fn should_send_and_store_the_artifact_a_tool_left(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();
    let (sender, mut receiver) = mpsc::channel::<Frame>(16);

    let turns = TurnStore::new();
    turns.open("turn_a", crate::owe1::session::now_secs());
    turns.put_artifact(
        "turn_a",
        "t1",
        Artifact {
            kind: "spending",
            payload: json!({ "total": { "value": "50000" } }),
        },
    );

    let events = Scripted::new(vec![
        (
            "tool_call",
            json!({ "id": "t1", "name": "get_spending_analysis", "args": {} }),
        ),
        (
            "tool_result",
            json!({ "id": "t1", "ok": true, "summary": "Rp 50.000 spent." }),
        ),
        // Upstream cannot add an artifact of its own (D88).
        (
            "artifact",
            json!({ "id": "t1", "type": "spending", "payload": { "forged": true } }),
        ),
        ("token", json!({ "text": "Food led." })),
        ("done", json!({ "message_id": null, "usage": null })),
    ]);

    stream::pump(
        events,
        sender,
        pool.clone(),
        WORKSPACE.to_string(),
        session.id.clone(),
        Sealer::new(None),
        STREAM_DEADLINE,
        Some(TurnArtifacts {
            turns: turns.clone(),
            turn_id: "turn_a".to_string(),
        }),
        crate::usage::TurnMeter::for_channel("user", "web"),
    )
    .await;

    let mut frames = Vec::new();
    while let Some(frame) = receiver.recv().await {
        frames.push(frame);
    }
    let names: Vec<&str> = frames.iter().map(|f| f.name.as_str()).collect();
    assert_eq!(
        names,
        ["tool_call", "tool_result", "artifact", "token", "done"]
    );

    let artifact: Value = serde_json::from_str(&frames[2].data).unwrap();
    assert_eq!(artifact["id"], "t1");
    assert_eq!(artifact["type"], "spending");
    assert_eq!(artifact["payload"]["total"]["value"], "50000");
    assert!(artifact["payload"].get("forged").is_none());

    // Handed over once.
    assert!(turns.take_artifact("turn_a", "t1").is_none());

    let attachments: Value =
        sqlx::query_scalar("SELECT attachments FROM ai_messages WHERE role = 'assistant'")
            .fetch_one(&pool)
            .await
            .unwrap();
    assert_eq!(attachments["tool_calls"][0]["artifact"]["type"], "spending");
    assert_eq!(
        attachments["tool_calls"][0]["artifact"]["payload"]["total"]["value"],
        "50000"
    );
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_store_the_tool_calls_beside_the_reply(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();
    let (sender, mut receiver) = mpsc::channel::<Frame>(16);

    let events = Scripted::new(vec![
        (
            "tool_call",
            json!({ "id": "t1", "name": "create_transaction", "args": { "amount": "50000" } }),
        ),
        (
            "tool_result",
            json!({ "id": "t1", "ok": true, "summary": "Created expense of Rp 50.000 in Cash." }),
        ),
        ("token", json!({ "text": "Added." })),
        (
            "done",
            json!({ "message_id": null, "usage": { "input": 12, "output": 4 } }),
        ),
    ]);

    stream::pump(
        events,
        sender,
        pool.clone(),
        WORKSPACE.to_string(),
        session.id.clone(),
        Sealer::new(None),
        STREAM_DEADLINE,
        None,
        crate::usage::TurnMeter::for_channel("user", "web"),
    )
    .await;

    // Both events still travel on untouched: recording them is not
    // interpreting them.
    let mut names = Vec::new();
    while let Some(frame) = receiver.recv().await {
        names.push(frame.name);
    }
    assert_eq!(names, ["tool_call", "tool_result", "token", "done"]);

    let attachments: Value =
        sqlx::query_scalar("SELECT attachments FROM ai_messages WHERE role = 'assistant'")
            .fetch_one(&pool)
            .await
            .unwrap();

    assert_eq!(
        attachments["tool_calls"][0]["name"],
        json!("create_transaction")
    );
    assert_eq!(attachments["tool_calls"][0]["result"]["ok"], json!(true));
    assert_eq!(
        attachments["tool_calls"][0]["result"]["summary"],
        json!("Created expense of Rp 50.000 in Cash.")
    );
    assert_eq!(attachments["usage"]["output"], json!(4));
}

async fn create_in_turn(
    pool: &PgPool,
    turns: &TurnStore,
    session_id: &str,
    call_id: &str,
    args: Value,
) -> oewang_domain::Result<crate::ai::tools::ToolOutcome> {
    crate::ai::tools::execute(
        pool,
        turns,
        oewang_domain::tools::default_max_tool_amount(),
        crate::ai::tools::ToolRequest {
            workspace_id: WORKSPACE,
            user_id: USER,
            claimed_role: "owner",
            session_id,
            turn_id: "turn_a",
            call_id: Some(call_id),
            tool: "create_transaction",
            args: &args,
        },
    )
    .await
}

/// OEW-135: a create in a web turn answers with a saved card, built by the
/// API and stored with the reply; a call that failed leaves none. A reload
/// reads each card's row again, so an edit or a delete shows.
#[sqlx::test(migrations = "../../migrations")]
async fn should_answer_a_web_create_with_a_saved_card(pool: PgPool) {
    fixture(&pool).await;
    ledger_fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();
    let turns = TurnStore::new();
    turns.open("turn_a", crate::owe1::session::now_secs());

    let saved = create_in_turn(
        &pool,
        &turns,
        &session.id,
        "t1",
        json!({
            "type": "expense", "amount": "50000", "wallet_id": "wal_cash",
            "category_id": "cat_food", "date": "2026-11-03", "name": "Lunch",
            "items": [{ "name": "Noodles", "amount": "50000" }]
        }),
    )
    .await
    .unwrap();
    let transaction_id = saved.result["id"].as_str().unwrap().to_string();
    // A wallet that does not exist: the call fails and leaves no card.
    create_in_turn(
        &pool,
        &turns,
        &session.id,
        "t2",
        json!({ "type": "expense", "amount": "1000", "wallet_id": "wal_gone" }),
    )
    .await
    .unwrap_err();

    let events = Scripted::new(vec![
        (
            "tool_call",
            json!({ "id": "t1", "name": "create_transaction", "args": {} }),
        ),
        (
            "tool_result",
            json!({ "id": "t1", "ok": true, "summary": "Created." }),
        ),
        (
            "tool_call",
            json!({ "id": "t2", "name": "create_transaction", "args": {} }),
        ),
        (
            "tool_result",
            json!({ "id": "t2", "ok": false, "summary": "Refused." }),
        ),
        ("token", json!({ "text": "Saved." })),
        ("done", json!({ "message_id": null, "usage": null })),
    ]);
    let (sender, mut receiver) = mpsc::channel::<Frame>(16);
    stream::pump(
        events,
        sender,
        pool.clone(),
        WORKSPACE.to_string(),
        session.id.clone(),
        Sealer::new(None),
        STREAM_DEADLINE,
        Some(TurnArtifacts {
            turns: turns.clone(),
            turn_id: "turn_a".to_string(),
        }),
        crate::usage::TurnMeter::for_channel("user", "web"),
    )
    .await;

    let mut frames = Vec::new();
    while let Some(frame) = receiver.recv().await {
        frames.push(frame);
    }
    let names: Vec<&str> = frames.iter().map(|f| f.name.as_str()).collect();
    assert_eq!(
        names,
        [
            "tool_call",
            "tool_result",
            "artifact",
            "tool_call",
            "tool_result",
            "token",
            "done"
        ]
    );

    let card: Value = serde_json::from_str(&frames[2].data).unwrap();
    assert_eq!(card["id"], "t1");
    assert_eq!(card["type"], "transaction");
    let payload = &card["payload"];
    assert_eq!(payload["transaction_id"], json!(transaction_id));
    assert_eq!(payload["name"], "Lunch");
    assert_eq!(payload["amount_formatted"], "Rp 50.000");
    assert_eq!(payload["category_id"], "cat_food");
    assert_eq!(payload["category_name"], "Food");
    assert_eq!(payload["wallet_id"], "wal_cash");
    assert_eq!(payload["wallet_name"], "Cash");
    assert_eq!(payload["date"], "2026-11-03");
    assert_eq!(payload["items"][0]["amount_formatted"], "Rp 50.000");
    assert!(payload["month_total_formatted"]
        .as_str()
        .unwrap()
        .starts_with("Rp "));
    // The row's category gets its own month total, as on Telegram (OEW-137).
    assert_eq!(payload["month_category_name"], "Food");
    assert!(payload["month_category_total_formatted"]
        .as_str()
        .unwrap()
        .starts_with("Rp "));
    assert_eq!(payload["deleted"], false);

    // Stored with the reply, on the call that made it and no other.
    let conversation = service::get(&pool, WORKSPACE, &session.id).await.unwrap();
    let calls = &conversation.messages[0].attachments.as_ref().unwrap()["tool_calls"];
    assert_eq!(calls[0]["artifact"]["type"], "transaction");
    assert!(calls[1].get("artifact").is_none());

    // A reload reads the row as it is now.
    sqlx::query("UPDATE transactions SET name = 'Dinner' WHERE id = $1")
        .bind(&transaction_id)
        .execute(&pool)
        .await
        .unwrap();
    let conversation = service::get(&pool, WORKSPACE, &session.id).await.unwrap();
    let payload = &conversation.messages[0].attachments.as_ref().unwrap()["tool_calls"][0]
        ["artifact"]["payload"];
    assert_eq!(payload["name"], "Dinner");

    sqlx::query("UPDATE transactions SET deleted_at = now() WHERE id = $1")
        .bind(&transaction_id)
        .execute(&pool)
        .await
        .unwrap();
    let conversation = service::get(&pool, WORKSPACE, &session.id).await.unwrap();
    let payload = &conversation.messages[0].attachments.as_ref().unwrap()["tool_calls"][0]
        ["artifact"]["payload"];
    assert_eq!(payload["deleted"], true);
}

/// A turn cut off between the call and its answer stores the call without a
/// result, which is what the UI reads as "never answered" rather than as a
/// finished one.
#[sqlx::test(migrations = "../../migrations")]
async fn should_store_a_tool_call_that_never_answered(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();
    let (sender, receiver) = mpsc::channel::<Frame>(16);

    let events = Scripted::new(vec![(
        "tool_call",
        json!({ "id": "t1", "name": "get_spending_summary", "args": {} }),
    )]);

    stream::pump(
        events,
        sender,
        pool.clone(),
        WORKSPACE.to_string(),
        session.id.clone(),
        Sealer::new(None),
        STREAM_DEADLINE,
        None,
        crate::usage::TurnMeter::for_channel("user", "web"),
    )
    .await;
    drop(receiver);

    let attachments: Value =
        sqlx::query_scalar("SELECT attachments FROM ai_messages WHERE role = 'assistant'")
            .fetch_one(&pool)
            .await
            .unwrap();

    assert_eq!(
        attachments["tool_calls"][0]["name"],
        json!("get_spending_summary")
    );
    assert_eq!(attachments["tool_calls"][0]["result"], Value::Null);
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_store_the_partial_reply_when_the_caller_disconnects(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();

    // The caller hung up: nobody is reading the other end any more (CHAT-9).
    let (sender, receiver) = mpsc::channel::<Frame>(1);
    drop(receiver);

    let events = Scripted::new(vec![
        ("token", json!({ "text": "You spent " })),
        ("token", json!({ "text": "50,000." })),
        ("done", json!({ "message_id": null })),
    ]);

    stream::pump(
        events,
        sender,
        pool.clone(),
        WORKSPACE.to_string(),
        session.id.clone(),
        Sealer::new(None),
        STREAM_DEADLINE,
        None,
        crate::usage::TurnMeter::for_channel("user", "web"),
    )
    .await;

    assert_eq!(
        messages(&pool, &session.id).await,
        [("assistant".to_string(), "You spent ".to_string())],
        "what the caller was sent before it left is still its reply"
    );
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_end_on_an_error_when_the_other_side_stops_without_saying_done(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();
    let (sender, mut receiver) = mpsc::channel::<Frame>(16);

    let events = Scripted::new(vec![("token", json!({ "text": "You spent " }))]);

    stream::pump(
        events,
        sender,
        pool.clone(),
        WORKSPACE.to_string(),
        session.id.clone(),
        Sealer::new(None),
        STREAM_DEADLINE,
        None,
        crate::usage::TurnMeter::for_channel("user", "web"),
    )
    .await;

    // A stream never ends silently, and the half-reply is still stored.
    let mut frames = Vec::new();
    while let Some(frame) = receiver.recv().await {
        frames.push(frame);
    }
    assert_eq!(frames.last().unwrap().name, "error");
    assert_eq!(
        messages(&pool, &session.id).await,
        [("assistant".to_string(), "You spent ".to_string())]
    );
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_store_nothing_when_the_assistant_said_nothing(pool: PgPool) {
    fixture(&pool).await;
    let session = service::create(&pool, actor(), None).await.unwrap();
    let (sender, mut receiver) = mpsc::channel::<Frame>(16);

    let events = Scripted::new(vec![(
        "error",
        json!({ "code": "MODEL_FAILED", "message": "..." }),
    )]);

    stream::pump(
        events,
        sender,
        pool.clone(),
        WORKSPACE.to_string(),
        session.id.clone(),
        Sealer::new(None),
        STREAM_DEADLINE,
        None,
        crate::usage::TurnMeter::for_channel("user", "web"),
    )
    .await;

    assert!(messages(&pool, &session.id).await.is_empty());

    let frame = receiver.recv().await.unwrap();
    assert_eq!(frame.name, "error");
}

/// OEW-135: a message of files only, and the saved card for a receipt
/// confirmed beside the conversation, through their routes. The AI service
/// points nowhere: neither route may reach it.
mod saved_without_a_turn {
    use axum::{body::Body, http::Request, routing::post, Router};
    use tower::ServiceExt;

    use super::*;
    use crate::{ai::handler, auth::token, test_support};

    const MEMBER: &str = "usr_member";

    async fn setup(pool: &PgPool) -> (Router, String, String) {
        fixture(pool).await;
        ledger_fixture(pool).await;
        for sql in [
            "INSERT INTO users (id, email, password_hash) VALUES ('usr_member', 'm@example.com', 'x')",
            "INSERT INTO user_workspaces (id, workspace_id, user_id, role)
             VALUES ('m_member', 'ws_test', 'usr_member', 'member')",
            "INSERT INTO vault_files (id, workspace_id, name, key, size, type, status)
             VALUES ('f_ours', 'ws_test', 'receipt.jpg', 'wsp/ws_test/f_ours', 10, 'image/jpeg', 'ready'),
                    ('f_theirs', 'ws_other', 'x.jpg', 'wsp/ws_other/f_theirs', 10, 'image/jpeg', 'ready')",
        ] {
            sqlx::query(sql).execute(pool).await.unwrap();
        }

        let ours = service::create(pool, actor(), None).await.unwrap().id;
        let theirs = service::create(pool, Actor::web(OTHER_WORKSPACE, USER), None)
            .await
            .unwrap()
            .id;

        let app = Router::new()
            .route("/v1/ai/sessions/{id}/files", post(handler::post_files))
            .route("/v1/ai/sessions/{id}/cards", post(handler::post_card))
            .with_state(test_support::state(pool.clone(), test_support::NOWHERE));
        (app, ours, theirs)
    }

    async fn call(app: &Router, uri: String, user: &str, role: Role, body: Value) -> u16 {
        let secret = test_support::config().jwt_secret;
        let scope = Some((WORKSPACE, role));
        let ttl = std::time::Duration::from_secs(60);
        let bearer = token::issue_access_token(&secret, user, scope, ttl)
            .unwrap()
            .token;
        let response = app
            .clone()
            .oneshot(
                Request::post(uri)
                    .header("authorization", format!("Bearer {bearer}"))
                    .header("content-type", "application/json")
                    .body(Body::from(body.to_string()))
                    .unwrap(),
            )
            .await
            .unwrap();
        response.status().as_u16()
    }

    /// A member reads the workspace's chats; renaming or deleting one is a
    /// write, refused below admin like every other.
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_refuse_a_member_renaming_or_deleting_a_chat(pool: PgPool) {
        let (_, ours, _) = setup(&pool).await;
        let app = Router::new()
            .route(
                "/v1/ai/sessions/{id}",
                axum::routing::patch(handler::rename_session).delete(handler::delete_session),
            )
            .with_state(test_support::state(pool.clone(), test_support::NOWHERE));
        let send = |method: &str, user: &str, role: Role| {
            let secret = test_support::config().jwt_secret;
            let ttl = std::time::Duration::from_secs(60);
            let bearer = token::issue_access_token(&secret, user, Some((WORKSPACE, role)), ttl)
                .unwrap()
                .token;
            app.clone().oneshot(
                Request::builder()
                    .method(method)
                    .uri(format!("/v1/ai/sessions/{ours}"))
                    .header("authorization", format!("Bearer {bearer}"))
                    .header("content-type", "application/json")
                    .body(Body::from(json!({ "title": "Mine" }).to_string()))
                    .unwrap(),
            )
        };
        let status = |response: axum::response::Response| response.status().as_u16();

        assert_eq!(
            status(send("PATCH", MEMBER, Role::Member).await.unwrap()),
            403
        );
        assert_eq!(
            status(send("DELETE", MEMBER, Role::Member).await.unwrap()),
            403
        );
        assert_eq!(status(send("PATCH", USER, Role::Owner).await.unwrap()), 200);
        assert_eq!(
            status(send("DELETE", USER, Role::Owner).await.unwrap()),
            204
        );
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_store_files_without_a_turn(pool: PgPool) {
        let (app, ours, theirs) = setup(&pool).await;
        let files = |session: &str| format!("/v1/ai/sessions/{session}/files");

        let body = json!({ "attachment_ids": ["f_ours"] });
        assert_eq!(
            call(&app, files(&ours), MEMBER, Role::Member, body.clone()).await,
            201
        );
        assert_eq!(
            call(&app, files(&theirs), USER, Role::Owner, body).await,
            404
        );
        let theirs_file = json!({ "attachment_ids": ["f_theirs"] });
        assert_eq!(
            call(&app, files(&ours), USER, Role::Owner, theirs_file).await,
            404
        );
        let none = json!({ "attachment_ids": [] });
        assert_eq!(call(&app, files(&ours), USER, Role::Owner, none).await, 422);

        // One user message, no words, its file; and no answer, because no
        // model was asked.
        let conversation = service::get(&pool, WORKSPACE, &ours).await.unwrap();
        assert_eq!(conversation.messages.len(), 1);
        let message = &conversation.messages[0];
        assert_eq!(
            (message.role.as_str(), message.content.as_str()),
            ("user", "")
        );
        let attachments = message.attachments.as_ref().unwrap();
        assert_eq!(attachments["files"][0]["vault_file_id"], "f_ours");
        assert_eq!(attachments["files"][0]["name"], "receipt.jpg");
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_answer_a_confirmed_receipt_with_a_saved_card(pool: PgPool) {
        let (app, ours, theirs) = setup(&pool).await;
        let turns = TurnStore::new();
        turns.open("turn_a", crate::owe1::session::now_secs());
        let saved = create_in_turn(
            &pool,
            &turns,
            &ours,
            "t1",
            json!({
                "type": "expense", "amount": "87500", "wallet_id": "wal_cash",
                "category_id": "cat_food", "date": "2026-11-03", "name": "Warung Tekko",
                "items": [
                    { "name": "Iga bakar", "amount": "45000", "category_id": "cat_food" },
                    { "name": "Es teh", "amount": "42500" }
                ]
            }),
        )
        .await
        .unwrap();
        let transaction_id = saved.result["id"].as_str().unwrap().to_string();
        // The receipt the panel saved it from, attached as the panel does.
        sqlx::query(
            "INSERT INTO transaction_attachments (id, workspace_id, transaction_id, vault_file_id)
             VALUES ('att_ours', 'ws_test', $1, 'f_ours')",
        )
        .bind(&transaction_id)
        .execute(&pool)
        .await
        .unwrap();
        let cards = |session: &str| format!("/v1/ai/sessions/{session}/cards");
        let body = json!({ "transaction_id": transaction_id });

        assert_eq!(
            call(&app, cards(&ours), MEMBER, Role::Member, body.clone()).await,
            403
        );
        assert_eq!(
            call(&app, cards(&theirs), USER, Role::Owner, body.clone()).await,
            404
        );
        let gone = json!({ "transaction_id": "txn_not_ours" });
        assert_eq!(call(&app, cards(&ours), USER, Role::Owner, gone).await, 404);
        assert_eq!(call(&app, cards(&ours), USER, Role::Owner, body).await, 201);

        let conversation = service::get(&pool, WORKSPACE, &ours).await.unwrap();
        assert_eq!(
            conversation.messages.len(),
            1,
            "only the card, nothing refused"
        );
        let message = &conversation.messages[0];
        assert_eq!(
            (message.role.as_str(), message.content.as_str()),
            ("assistant", "")
        );
        let call = &message.attachments.as_ref().unwrap()["tool_calls"][0];
        assert_eq!(call["name"], "create_transaction");
        assert_eq!(call["result"]["ok"], true);
        assert_eq!(call["artifact"]["type"], "transaction");
        let payload = &call["artifact"]["payload"];
        assert_eq!(payload["transaction_id"], json!(transaction_id));
        assert_eq!(payload["name"], "Warung Tekko");
        assert_eq!(payload["items"][0]["name"], "Iga Bakar");
        // What the items table under the card needs: each item's own id and
        // category (TXN-24), and no quantity where none was given.
        assert!(payload["items"][0]["id"].as_str().is_some());
        assert_eq!(payload["items"][0]["category_id"], "cat_food");
        assert_eq!(payload["items"][0]["category_name"], "Food");
        assert_eq!(payload["items"][0]["quantity"], Value::Null);
        assert_eq!(payload["items"][0]["amount"], "45000.0000");
        assert_eq!(payload["items"][1]["category_id"], Value::Null);
        assert_eq!(payload["items"][1]["category_name"], Value::Null);
        // The receipt's file, so the chat knows this receipt is confirmed.
        assert_eq!(payload["attachment_ids"], json!(["f_ours"]));

        // An item's category changed elsewhere shows after a reload.
        sqlx::query("UPDATE transaction_items SET category_id = NULL WHERE transaction_id = $1")
            .bind(&transaction_id)
            .execute(&pool)
            .await
            .unwrap();
        // A file detached elsewhere leaves the card on a reload.
        sqlx::query("UPDATE transaction_attachments SET deleted_at = now() WHERE id = 'att_ours'")
            .execute(&pool)
            .await
            .unwrap();
        let conversation = service::get(&pool, WORKSPACE, &ours).await.unwrap();
        let payload = &conversation.messages[0].attachments.as_ref().unwrap()["tool_calls"][0]
            ["artifact"]["payload"];
        assert_eq!(payload["items"][0]["category_id"], Value::Null);
        assert_eq!(payload["attachment_ids"], json!([]));
        assert!(payload["month_total_formatted"]
            .as_str()
            .unwrap()
            .starts_with("Rp "));

        // Re-read like any card: a delete shows after a reload.
        sqlx::query("UPDATE transactions SET deleted_at = now() WHERE id = $1")
            .bind(&transaction_id)
            .execute(&pool)
            .await
            .unwrap();
        let conversation = service::get(&pool, WORKSPACE, &ours).await.unwrap();
        let payload = &conversation.messages[0].attachments.as_ref().unwrap()["tool_calls"][0]
            ["artifact"]["payload"];
        assert_eq!(payload["deleted"], true);
    }

    #[sqlx::test(migrations = "../../migrations")]
    async fn should_title_an_unnamed_session_from_the_receipt_only(pool: PgPool) {
        let (app, ours, _) = setup(&pool).await;
        let named = service::create(&pool, actor(), None).await.unwrap().id;
        service::rename(&pool, actor(), &named, "Groceries")
            .await
            .unwrap();
        let title = |session: String| {
            let pool = pool.clone();
            async move {
                service::get(&pool, WORKSPACE, &session)
                    .await
                    .unwrap()
                    .session
                    .title
            }
        };

        let files = json!({ "attachment_ids": ["f_ours"] });
        for session in [&ours, &named] {
            let uri = format!("/v1/ai/sessions/{session}/files");
            assert_eq!(call(&app, uri, USER, Role::Owner, files.clone()).await, 201);
        }
        assert_eq!(title(ours.clone()).await, service::RECEIPT_TITLE);
        assert_eq!(title(named.clone()).await, "Groceries");

        let turns = TurnStore::new();
        turns.open("turn_a", crate::owe1::session::now_secs());
        let saved = create_in_turn(
            &pool,
            &turns,
            &ours,
            "t1",
            json!({
                "type": "expense", "amount": "87500", "wallet_id": "wal_cash",
                "date": "2026-11-03", "name": "warung tekko"
            }),
        )
        .await
        .unwrap();
        let body = json!({ "transaction_id": saved.result["id"] });
        for session in [&ours, &named] {
            let uri = format!("/v1/ai/sessions/{session}/cards");
            assert_eq!(call(&app, uri, USER, Role::Owner, body.clone()).await, 201);
        }
        assert_eq!(
            title(ours.clone()).await,
            "Warung Tekko",
            "the saved name, tidied, replaces the placeholder"
        );
        assert_eq!(title(named).await, "Groceries", "a chosen title stays");

        // A second card does not rename what the first one named.
        let uri = format!("/v1/ai/sessions/{ours}/cards");
        let saved = create_in_turn(
            &pool,
            &turns,
            &ours,
            "t2",
            json!({
                "type": "expense", "amount": "1000", "wallet_id": "wal_cash",
                "date": "2026-11-03", "name": "Parkir"
            }),
        )
        .await
        .unwrap();
        let body = json!({ "transaction_id": saved.result["id"] });
        assert_eq!(call(&app, uri, USER, Role::Owner, body).await, 201);
        assert_eq!(title(ours).await, "Warung Tekko");
    }
}
