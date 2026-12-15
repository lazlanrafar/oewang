//! Service tests for passkeys and for sessions without a workspace.
//!
//! A real authenticator's signature cannot be produced here, so these cover
//! everything around it: who may claim a ceremony, what an unknown or
//! replayed one answers, whose passkey may be removed, and the session a
//! sign-in opens for someone with and without a workspace.

use std::time::Duration;

use oewang_db::repositories::passkeys;
use oewang_domain::{AppError, Role, Secret};
use sqlx::PgPool;
use webauthn_rs::prelude::Webauthn;

use crate::{
    audit::Actor,
    auth::service::{self as auth, SessionContext},
    passkeys::service,
};

const USER: &str = "usr_passkey";
const OTHER: &str = "usr_other";
const WORKSPACE: &str = "ws_passkey";

fn webauthn() -> Webauthn {
    service::relying_party("http://localhost:3000", &[]).unwrap()
}

fn secret() -> Secret {
    Secret::new("a-test-signing-secret-at-least-32-characters-long")
}

fn context(secret: &Secret) -> SessionContext<'_> {
    SessionContext {
        jwt_secret: secret,
        access_ttl: Duration::from_secs(900),
        refresh_ttl: Duration::from_secs(3600),
        user_agent: None,
        ip: None,
    }
}

async fn user(pool: &PgPool, id: &str) {
    sqlx::query(
        "INSERT INTO users (id, email, password_hash) VALUES ($1, $1 || '@example.com', 'x')",
    )
    .bind(id)
    .execute(pool)
    .await
    .unwrap();
}

async fn workspace_for(pool: &PgPool, user_id: &str) {
    sqlx::query("INSERT INTO workspaces (id, name, slug) VALUES ($1, 'Home', 'home')")
        .bind(WORKSPACE)
        .execute(pool)
        .await
        .unwrap();
    sqlx::query(
        "INSERT INTO user_workspaces (id, workspace_id, user_id, role) VALUES ('m1', $1, $2, 'owner')",
    )
    .bind(WORKSPACE)
    .bind(user_id)
    .execute(pool)
    .await
    .unwrap();
}

/// A passkey row written straight to the table. Its credential is never
/// read by the tests that use it.
async fn passkey_row(pool: &PgPool, id: &str, user_id: &str) {
    passkeys::insert(
        pool,
        id,
        user_id,
        &format!("cred-{id}"),
        &serde_json::json!({}),
        "Laptop",
    )
    .await
    .unwrap();
}

// ------------------------------------------------------------ the handle

#[test]
fn should_derive_a_stable_handle_per_user() {
    assert_eq!(service::user_handle("a"), service::user_handle("a"));
    assert_ne!(service::user_handle("a"), service::user_handle("b"));
}

#[test]
fn should_take_the_relying_party_from_the_app_url() {
    assert!(service::relying_party("https://app.oewang.com", &[]).is_ok());
    assert!(service::relying_party("not a url", &[]).is_err());
}

/// D119: the Android app's origin is opaque, so it must survive parsing
/// unchanged; webauthn-rs compares it to the client's as a whole URL.
#[test]
fn should_admit_the_android_apps_origin() {
    let android = oewang_domain::passkeys::android_origins(
        "14:6D:E9:83:C5:73:06:50:D8:EE:B9:95:2F:34:FC:64:16:A0:83:42:E6:1D:BE:A8:8A:04:96:B2:3F:CF:44:E5",
    )
    .unwrap();
    assert_eq!(
        webauthn_rs::prelude::Url::parse(&android[0])
            .unwrap()
            .as_str(),
        android[0]
    );
    assert!(service::relying_party("https://app.oewang.com", &android).is_ok());
}

// ----------------------------------------------------------- registration

/// AUTH-14
#[sqlx::test(migrations = "../../migrations")]
async fn should_ask_for_a_discoverable_credential(pool: PgPool) {
    user(&pool, USER).await;

    let started = service::start_registration(&pool, &webauthn(), USER)
        .await
        .unwrap();

    let selection = &started.options["authenticatorSelection"];
    assert_eq!(selection["residentKey"], "required");
    assert_eq!(selection["requireResidentKey"], true);
    assert_eq!(started.options["rp"]["id"], "localhost");
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_let_only_the_user_who_started_a_registration_claim_it(pool: PgPool) {
    user(&pool, USER).await;
    user(&pool, OTHER).await;
    let started = service::start_registration(&pool, &webauthn(), USER)
        .await
        .unwrap();

    let by_other = passkeys::claim_ceremony(&pool, &started.ceremony_id, "register", Some(OTHER))
        .await
        .unwrap();
    assert!(by_other.is_none());

    let as_sign_in = passkeys::claim_ceremony(&pool, &started.ceremony_id, "authenticate", None)
        .await
        .unwrap();
    assert!(as_sign_in.is_none());

    let by_owner = passkeys::claim_ceremony(&pool, &started.ceremony_id, "register", Some(USER))
        .await
        .unwrap();
    assert!(by_owner.is_some());

    let again = passkeys::claim_ceremony(&pool, &started.ceremony_id, "register", Some(USER))
        .await
        .unwrap();
    assert!(again.is_none(), "a ceremony is claimed once");
}

#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_an_expired_ceremony(pool: PgPool) {
    user(&pool, USER).await;
    let started = service::start_registration(&pool, &webauthn(), USER)
        .await
        .unwrap();
    sqlx::query("UPDATE passkey_ceremonies SET expires_at = now() - interval '1 second'")
        .execute(&pool)
        .await
        .unwrap();

    let claimed = passkeys::claim_ceremony(&pool, &started.ceremony_id, "register", Some(USER))
        .await
        .unwrap();
    assert!(claimed.is_none());
}

/// An access token alone (a stolen session) must not add a passkey, which
/// would outlive the session as a permanent login.
#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_to_add_a_passkey_without_the_current_password(pool: PgPool) {
    user(&pool, USER).await;
    let hash = crate::auth::password::hash("the current password".into())
        .await
        .unwrap();
    sqlx::query("UPDATE users SET password_hash = $1 WHERE id = $2")
        .bind(hash)
        .bind(USER)
        .execute(&pool)
        .await
        .unwrap();
    // Never verified: the password is checked before the authenticator's answer.
    let credential = serde_json::from_value(serde_json::json!({
        "id": "AAAA", "rawId": "AAAA", "type": "public-key",
        "response": { "attestationObject": "AAAA", "clientDataJSON": "AAAA" },
    }))
    .unwrap();
    let field_refused = |password: &'static str| {
        let (pool, credential) = (pool.clone(), &credential);
        async move {
            let started = service::start_registration(&pool, &webauthn(), USER)
                .await
                .unwrap();
            let error = service::finish_registration(
                &pool,
                &webauthn(),
                Actor::web(WORKSPACE, USER),
                &started.ceremony_id,
                None,
                credential,
                password,
            )
            .await
            .unwrap_err();
            error.fields().unwrap().keys().next().unwrap().clone()
        }
    };

    assert_eq!(field_refused("").await, "current_password");
    assert_eq!(field_refused("a guess").await, "current_password");
    // The right password gets as far as the authenticator's answer.
    assert_eq!(field_refused("the current password").await, "passkey");
}

/// A password is reset because someone else may hold the account: a
/// passkey they added must stop working with every session.
#[sqlx::test(migrations = "../../migrations")]
async fn should_remove_every_passkey_on_a_password_reset(pool: PgPool) {
    user(&pool, USER).await;
    passkey_row(&pool, "pk_mine", USER).await;

    let (_, raw) = auth::begin_password_reset(&pool, "usr_passkey@example.com")
        .await
        .unwrap()
        .unwrap();
    auth::complete_password_reset(&pool, &raw, "a brand new password")
        .await
        .unwrap();

    assert!(service::list(&pool, USER).await.unwrap().is_empty());
}

// ---------------------------------------------------------------- removal

/// AUTH-14
#[sqlx::test(migrations = "../../migrations")]
async fn should_remove_only_your_own_passkey_and_audit_it(pool: PgPool) {
    user(&pool, USER).await;
    user(&pool, OTHER).await;
    workspace_for(&pool, USER).await;
    passkey_row(&pool, "pk_mine", USER).await;
    passkey_row(&pool, "pk_theirs", OTHER).await;
    let actor = Actor::web(WORKSPACE, USER);

    let error = service::remove(&pool, actor, "pk_theirs")
        .await
        .unwrap_err();
    assert!(matches!(error, AppError::NotFound));

    service::remove(&pool, actor, "pk_mine").await.unwrap();
    assert!(service::list(&pool, USER).await.unwrap().is_empty());
    assert_eq!(service::list(&pool, OTHER).await.unwrap().len(), 1);

    let audited: i64 = sqlx::query_scalar(
        "SELECT count(*) FROM audit_logs WHERE action = 'passkey.removed' AND entity_id = 'pk_mine'",
    )
    .fetch_one(&pool)
    .await
    .unwrap();
    assert_eq!(audited, 1);

    let error = service::remove(&pool, actor, "pk_mine").await.unwrap_err();
    assert!(matches!(error, AppError::NotFound), "already removed");
}

// ---------------------------------------------------------------- sign in

/// AUTH-14
#[sqlx::test(migrations = "../../migrations")]
async fn should_refuse_a_sign_in_whose_ceremony_is_unknown_or_used(pool: PgPool) {
    let secret = secret();
    let started = service::start_sign_in(&pool, &webauthn()).await.unwrap();
    assert!(started.options["challenge"].is_string());

    // Used up by a first answer, whatever that answer was.
    passkeys::claim_ceremony(&pool, &started.ceremony_id, "authenticate", None)
        .await
        .unwrap()
        .unwrap();

    let credential = serde_json::from_value(serde_json::json!({
        "id": "AAAA",
        "rawId": "AAAA",
        "response": {
            "authenticatorData": "AAAA",
            "clientDataJSON": "AAAA",
            "signature": "AAAA",
            "userHandle": "AAAA"
        },
        "type": "public-key"
    }))
    .unwrap();

    for ceremony in [started.ceremony_id.as_str(), "unknown"] {
        let error =
            service::finish_sign_in(&pool, &webauthn(), ceremony, &credential, context(&secret))
                .await
                .err()
                .unwrap();
        assert!(matches!(error, AppError::InvalidCredentials), "{ceremony}");
    }
}

// ------------------------------------------------- sessions, no workspace

/// WS-5
#[sqlx::test(migrations = "../../migrations")]
async fn should_open_a_session_without_a_workspace_for_a_new_user(pool: PgPool) {
    let secret = secret();
    let issued = auth::register(
        &pool,
        "new@example.com",
        "a-long-enough-password",
        None,
        context(&secret),
    )
    .await
    .unwrap();

    assert_eq!(issued.workspace_id, None);
    assert_eq!(issued.role, None);

    let workspaces: i64 = sqlx::query_scalar("SELECT count(*) FROM workspaces")
        .fetch_one(&pool)
        .await
        .unwrap();
    assert_eq!(workspaces, 0, "signing up makes no workspace");

    // A refresh keeps it without one.
    let refreshed = auth::refresh(&pool, &issued.refresh_token, context(&secret))
        .await
        .unwrap();
    assert_eq!(refreshed.workspace_id, None);
}

/// WS-7
#[sqlx::test(migrations = "../../migrations")]
async fn should_scope_a_sign_in_to_the_first_workspace_when_there_is_one(pool: PgPool) {
    let secret = secret();
    user(&pool, USER).await;

    let without = auth::sign_in(&pool, USER, context(&secret)).await.unwrap();
    assert_eq!(without.workspace_id, None);

    workspace_for(&pool, USER).await;
    let with = auth::sign_in(&pool, USER, context(&secret)).await.unwrap();
    assert_eq!(with.workspace_id.as_deref(), Some(WORKSPACE));
    assert_eq!(with.role, Some(Role::Owner));
}
