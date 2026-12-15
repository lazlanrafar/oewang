//! Deleting an account against a real database (AUTH-15, D140): all or
//! nothing, each workspace handled as the request says, and no way back in.

use std::time::Duration;

use oewang_clients::storage::{LocalStorage, Storage, StorageError};
use oewang_domain::{AppError, Secret};
use sqlx::PgPool;

use crate::auth::{
    account::avatar_key,
    deletion::{self, Decision},
    service::{self, SessionContext},
};

const LEAVER: &str = "usr_leaver";
const MEMBER: &str = "usr_member";
const OTHER: &str = "usr_other";
const SOLO: &str = "ws_solo";
const SHARED: &str = "ws_shared";
const FOREIGN: &str = "ws_foreign";

async fn fixture(pool: &PgPool) {
    for (id, email) in [
        (LEAVER, "leaver@example.com"),
        (MEMBER, "member@example.com"),
        (OTHER, "other@example.com"),
    ] {
        sqlx::query("INSERT INTO users (id, email, password_hash) VALUES ($1, $2, 'x')")
            .bind(id)
            .bind(email)
            .execute(pool)
            .await
            .unwrap();
    }
    for workspace in [SOLO, SHARED, FOREIGN] {
        sqlx::query(
            "INSERT INTO workspaces (id, name, slug, currency_code) VALUES ($1, $1, $1, 'IDR')",
        )
        .bind(workspace)
        .execute(pool)
        .await
        .unwrap();
    }
    for (workspace, user, role) in [
        (SOLO, LEAVER, "owner"),
        (SHARED, LEAVER, "owner"),
        (SHARED, MEMBER, "member"),
        (FOREIGN, OTHER, "owner"),
        (FOREIGN, LEAVER, "member"),
    ] {
        sqlx::query(
            "INSERT INTO user_workspaces (id, workspace_id, user_id, role)
             VALUES ($1 || $2, $1, $2, $3)",
        )
        .bind(workspace)
        .bind(user)
        .bind(role)
        .execute(pool)
        .await
        .unwrap();
    }
}

fn store() -> LocalStorage {
    LocalStorage::new(std::env::temp_dir().join(format!("oewang-test-{}", cuid2::create_id())))
}

fn decide(id: &str, action: &str, to: Option<&str>) -> Decision {
    Decision {
        id: id.into(),
        action: action.into(),
        to_user_id: to.map(Into::into),
    }
}

async fn role_of(pool: &PgPool, workspace: &str, user: &str) -> Option<String> {
    sqlx::query_scalar(
        "SELECT role FROM user_workspaces
         WHERE workspace_id = $1 AND user_id = $2 AND deleted_at IS NULL",
    )
    .bind(workspace)
    .bind(user)
    .fetch_optional(pool)
    .await
    .unwrap()
}

async fn workspace_live(pool: &PgPool, workspace: &str) -> bool {
    sqlx::query_scalar("SELECT deleted_at IS NULL FROM workspaces WHERE id = $1")
        .bind(workspace)
        .fetch_one(pool)
        .await
        .unwrap()
}

async fn audit(pool: &PgPool) -> Vec<(String, String)> {
    sqlx::query_as("SELECT workspace_id, action FROM audit_logs ORDER BY workspace_id, action")
        .fetch_all(pool)
        .await
        .unwrap()
}

async fn email_of(pool: &PgPool, user: &str) -> String {
    sqlx::query_scalar("SELECT email FROM users WHERE id = $1")
        .bind(user)
        .fetch_one(pool)
        .await
        .unwrap()
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_a_wrong_confirmation(pool: PgPool) {
    fixture(&pool).await;

    for confirm in ["", "delete", "DELETE "] {
        let error = deletion::delete_account(&pool, &store(), LEAVER, confirm, &[])
            .await
            .unwrap_err();
        assert!(matches!(error, AppError::DeleteConfirmationRequired));
    }
    assert_eq!(email_of(&pool, LEAVER).await, "leaver@example.com");
}

/// AUTH-15: a shared workspace with no decision refuses the whole request.
#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_without_a_decision_and_change_nothing(pool: PgPool) {
    fixture(&pool).await;

    // Only the shared one needs a decision, and it lists everyone else.
    let plan = deletion::shared_workspaces(&pool, LEAVER).await.unwrap();
    assert_eq!(plan.len(), 1);
    assert_eq!(plan[0].id, SHARED);
    assert_eq!(plan[0].members.len(), 1);
    assert_eq!(plan[0].members[0].user_id, MEMBER);
    assert_eq!(plan[0].members[0].email, "member@example.com");

    let error = deletion::delete_account(&pool, &store(), LEAVER, "DELETE", &[])
        .await
        .unwrap_err();
    match error {
        AppError::WorkspaceDecisionRequired(ids) => assert_eq!(ids, [SHARED]),
        other => panic!("expected WORKSPACE_DECISION_REQUIRED, got {other:?}"),
    }

    assert_eq!(email_of(&pool, LEAVER).await, "leaver@example.com");
    assert!(workspace_live(&pool, SOLO).await);
    assert_eq!(
        role_of(&pool, FOREIGN, LEAVER).await.as_deref(),
        Some("member")
    );
    assert!(audit(&pool).await.is_empty());
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_delete_owned_workspaces_and_leave_the_rest(pool: PgPool) {
    fixture(&pool).await;
    let files = store();
    files.put(&avatar_key(LEAVER), b"photo").await.unwrap();
    sqlx::query("UPDATE users SET profile_picture = 'v1', name = 'Leaver' WHERE id = $1")
        .bind(LEAVER)
        .execute(&pool)
        .await
        .unwrap();

    deletion::delete_account(
        &pool,
        &files,
        LEAVER,
        "DELETE",
        &[decide(SHARED, "delete", None)],
    )
    .await
    .unwrap();

    // The sole-member workspace went with the account, the shared one as asked.
    assert!(!workspace_live(&pool, SOLO).await);
    assert!(!workspace_live(&pool, SHARED).await);
    // The workspace they did not own stays, without them.
    assert!(workspace_live(&pool, FOREIGN).await);
    assert_eq!(role_of(&pool, FOREIGN, LEAVER).await, None);
    assert_eq!(
        role_of(&pool, FOREIGN, OTHER).await.as_deref(),
        Some("owner")
    );

    let (email, name, picture, deleted): (String, Option<String>, Option<String>, bool) =
        sqlx::query_as(
            "SELECT email, name, profile_picture, deleted_at IS NOT NULL FROM users WHERE id = $1",
        )
        .bind(LEAVER)
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(email, format!("deleted-{LEAVER}@deleted.invalid"));
    assert_eq!(name.as_deref(), Some(deletion::DELETED_NAME));
    assert_eq!(picture, None);
    assert!(deleted);
    assert!(matches!(
        files.get(&avatar_key(LEAVER)).await,
        Err(StorageError::NotFound)
    ));

    assert_eq!(
        audit(&pool).await,
        [
            (FOREIGN.to_string(), "member.left".to_string()),
            (SHARED.to_string(), "workspace.deleted".to_string()),
            (SOLO.to_string(), "workspace.deleted".to_string()),
        ]
    );
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_transfer_a_shared_workspace_to_a_member(pool: PgPool) {
    fixture(&pool).await;

    // Not a member there, the caller themselves, a workspace they do not own.
    for (decision, expected) in [
        (
            decide(SHARED, "transfer", Some(OTHER)),
            "INVALID_TRANSFER_TARGET",
        ),
        (
            decide(SHARED, "transfer", Some(LEAVER)),
            "INVALID_TRANSFER_TARGET",
        ),
        (decide(SHARED, "transfer", None), "INVALID_TRANSFER_TARGET"),
        (decide(FOREIGN, "delete", None), "NOT_FOUND"),
    ] {
        let error = deletion::delete_account(&pool, &store(), LEAVER, "DELETE", &[decision])
            .await
            .unwrap_err();
        assert_eq!(error.code(), expected);
    }
    assert_eq!(email_of(&pool, LEAVER).await, "leaver@example.com");

    deletion::delete_account(
        &pool,
        &store(),
        LEAVER,
        "DELETE",
        &[decide(SHARED, "transfer", Some(MEMBER))],
    )
    .await
    .unwrap();

    assert!(workspace_live(&pool, SHARED).await);
    assert_eq!(
        role_of(&pool, SHARED, MEMBER).await.as_deref(),
        Some("owner")
    );
    assert_eq!(role_of(&pool, SHARED, LEAVER).await, None);
    assert!(audit(&pool)
        .await
        .contains(&(SHARED.into(), "workspace.ownership_transferred".into())));
}

/// AUTH-15: the address is free again, and no old session survives.
#[sqlx::test(migrations = "../../migrations")]
async fn should_free_the_email_and_end_every_session(pool: PgPool) {
    let secret = Secret::new("test-jwt-secret-that-is-long-enough-0123");
    let session = || SessionContext {
        jwt_secret: &secret,
        access_ttl: Duration::from_secs(900),
        refresh_ttl: Duration::from_secs(3600),
        user_agent: None,
        ip: None,
    };

    let issued = service::register(
        &pool,
        "again@example.com",
        "a long passphrase",
        None,
        session(),
    )
    .await
    .unwrap();
    deletion::delete_account(&pool, &store(), &issued.user_id, "DELETE", &[])
        .await
        .unwrap();

    let refreshed = service::refresh(&pool, &issued.refresh_token, session()).await;
    assert!(matches!(refreshed, Err(AppError::Unauthenticated)));
    // A still-valid access token is refused at the extractor's check.
    let access = service::check_access(&pool, &issued.user_id, None).await;
    assert!(matches!(access, Err(AppError::Unauthenticated)));
    let login = service::login(&pool, "again@example.com", "a long passphrase", session()).await;
    assert!(matches!(login, Err(AppError::InvalidCredentials)));
    // A second attempt finds nothing left to delete.
    let twice = deletion::delete_account(&pool, &store(), &issued.user_id, "DELETE", &[]).await;
    assert!(matches!(twice, Err(AppError::Unauthenticated)));

    let fresh = service::register(
        &pool,
        "again@example.com",
        "a long passphrase",
        None,
        session(),
    )
    .await
    .unwrap();
    assert_ne!(fresh.user_id, issued.user_id);
}
