//! Deleting your own account (AUTH-15, D140).
//!
//! At once and in one transaction: there is no grace period, because a
//! grace period needs something to finish the job later and the product has
//! no background worker by design. The row is anonymised rather than
//! removed, since audit rows, transactions and files still point at it.
//!
//! What happens to each workspace:
//! - one the user does not own: they leave it;
//! - one they own alone: it is soft-deleted with the account;
//! - one they own that others use: the request says, per workspace, delete
//!   it or hand it to one of those members. A missing answer refuses the
//!   whole request, so nobody's shared books disappear by default.

use std::collections::HashSet;

use oewang_clients::storage::Storage;
use oewang_db::{
    repositories::{
        accounts::{self, MemberRow, WorkspaceMembershipRow},
        mcp, passkeys, push, tokens,
    },
    PgPool,
};
use oewang_domain::{AppError, Result};
use serde::{Deserialize, Serialize};
use serde_json::json;
use sqlx::{PgConnection, Postgres, Transaction};

use crate::{
    audit::{log, Actor},
    auth::account::avatar_key,
};

/// The word the request must carry, exactly. The owner chose it over the
/// password: a passkey-only account has no password to give (D140).
pub const CONFIRMATION: &str = "DELETE";

/// What other members see where the person's name was.
pub const DELETED_NAME: &str = "Deleted user";

/// Not a PHC string, so no password ever verifies against it.
const UNUSABLE_HASH: &str = "!deleted";

/// A workspace the caller owns that somebody else still uses.
#[derive(Debug, Serialize)]
pub struct SharedWorkspace {
    pub id: String,
    pub name: String,
    /// Everyone but the caller: the people a transfer may name.
    pub members: Vec<Member>,
}

#[derive(Debug, Serialize)]
pub struct Member {
    pub user_id: String,
    pub name: Option<String>,
    pub email: String,
    pub role: String,
}

/// What to do with one shared workspace: `delete`, or `transfer` to
/// `to_user_id`.
#[derive(Debug, Deserialize)]
pub struct Decision {
    pub id: String,
    pub action: String,
    pub to_user_id: Option<String>,
}

/// The workspaces that need a decision before the account can go.
pub async fn shared_workspaces(pool: &PgPool, user_id: &str) -> Result<Vec<SharedWorkspace>> {
    let mut conn = pool.acquire().await.map_err(internal)?;
    Ok(memberships(&mut conn, user_id)
        .await?
        .into_iter()
        .filter(|(workspace, others)| workspace.role == "owner" && !others.is_empty())
        .map(|(workspace, others)| SharedWorkspace {
            id: workspace.id,
            name: workspace.name,
            members: others
                .into_iter()
                .map(|member| Member {
                    user_id: member.user_id,
                    name: member.name,
                    email: member.email,
                    role: member.role,
                })
                .collect(),
        })
        .collect())
}

/// Delete the account. Nothing changes unless everything does.
pub async fn delete_account(
    pool: &PgPool,
    store: &impl Storage,
    user_id: &str,
    confirm: &str,
    decisions: &[Decision],
) -> Result<()> {
    if confirm != CONFIRMATION {
        return Err(AppError::DeleteConfirmationRequired);
    }

    let mut tx = pool.begin().await.map_err(internal)?;
    let user = accounts::find_user_by_id(&mut *tx, user_id)
        .await
        .map_err(internal)?
        .ok_or(AppError::Unauthenticated)?;
    // First, so the row lock makes a second request wait and then find no
    // live row, rather than run the whole thing twice.
    let placeholder = format!("deleted-{user_id}@deleted.invalid");
    if !accounts::anonymize_user(&mut *tx, user_id, &placeholder, DELETED_NAME, UNUSABLE_HASH)
        .await
        .map_err(internal)?
    {
        return Err(AppError::Unauthenticated);
    }

    let memberships = memberships(&mut tx, user_id).await?;
    check_decisions(&memberships, decisions)?;

    let mut undecided = Vec::new();
    for (workspace, others) in &memberships {
        let actor = Actor::web(&workspace.id, user_id);
        let decision = decisions.iter().find(|d| d.id == workspace.id);

        if workspace.role != "owner" {
            log(
                &mut tx,
                actor,
                "member.left",
                "member",
                user_id,
                Some(json!({ "role": workspace.role })),
                Some(json!({ "reason": "account_deleted" })),
            )
            .await?;
        } else {
            match decision {
                Some(d) if d.action == "transfer" => {
                    let to = d
                        .to_user_id
                        .as_deref()
                        .filter(|to| others.iter().any(|m| m.user_id == *to))
                        .ok_or(AppError::InvalidTransferTarget)?;
                    transfer(&mut tx, actor, to).await?;
                }
                Some(_) => delete_workspace(&mut tx, actor).await?,
                None if others.is_empty() => delete_workspace(&mut tx, actor).await?,
                None => undecided.push(workspace.id.clone()),
            }
        }

        accounts::soft_delete_membership(&mut *tx, &workspace.id, user_id)
            .await
            .map_err(internal)?;
    }
    if !undecided.is_empty() {
        // Dropping `tx` rolls back everything above.
        return Err(AppError::WorkspaceDecisionRequired(undecided));
    }

    // Every way back in ends now, not when a token expires.
    tokens::revoke_all_for_user(&mut *tx, user_id)
        .await
        .map_err(internal)?;
    crate::telegram::link::revoke_all_for_user(&mut *tx, user_id).await?;
    mcp::revoke_all_for_user(&mut *tx, user_id)
        .await
        .map_err(internal)?;
    passkeys::soft_delete_all_for_user(&mut *tx, user_id)
        .await
        .map_err(internal)?;
    push::soft_delete_all_for_user(&mut *tx, user_id)
        .await
        .map_err(internal)?;

    tx.commit().await.map_err(internal)?;

    // After the commit, as removing a photo does: a failed delete leaves an
    // unreferenced object, never a row pointing at nothing.
    if user.profile_picture.is_some() {
        if let Err(error) = store.delete(&avatar_key(user_id)).await {
            tracing::warn!(%error, "profile photo left behind after account deletion");
        }
    }
    Ok(())
}

/// Each decision names a workspace the caller owns, once, with a known
/// action. One for a workspace they do not own reads as missing, as another
/// workspace's row does (404, not 403).
fn check_decisions(
    memberships: &[(WorkspaceMembershipRow, Vec<MemberRow>)],
    decisions: &[Decision],
) -> Result<()> {
    let mut seen = HashSet::new();
    for decision in decisions {
        let owned = memberships
            .iter()
            .any(|(w, _)| w.id == decision.id && w.role == "owner");
        if !owned {
            return Err(AppError::NotFound);
        }
        if !matches!(decision.action.as_str(), "delete" | "transfer") {
            return Err(AppError::validation([(
                "workspaces",
                "Use delete or transfer.",
            )]));
        }
        if !seen.insert(decision.id.as_str()) {
            return Err(AppError::validation([(
                "workspaces",
                "Name each workspace once.",
            )]));
        }
    }
    Ok(())
}

/// Every live membership, with the other live members of each workspace the
/// user owns (none listed for the rest: they only leave those).
async fn memberships(
    conn: &mut PgConnection,
    user_id: &str,
) -> Result<Vec<(WorkspaceMembershipRow, Vec<MemberRow>)>> {
    let rows = accounts::list_workspaces_for_user(&mut *conn, user_id)
        .await
        .map_err(internal)?;
    let mut out = Vec::with_capacity(rows.len());
    for row in rows {
        // shortcut: one query per owned workspace, fine while an owner holds a
        // handful (WS-6 caps creating them at 10); batch it if that grows.
        let others = if row.role == "owner" {
            accounts::list_members(&mut *conn, &row.id)
                .await
                .map_err(internal)?
                .into_iter()
                .filter(|member| member.user_id != user_id)
                .collect()
        } else {
            Vec::new()
        };
        out.push((row, others));
    }
    Ok(out)
}

async fn delete_workspace(tx: &mut Transaction<'_, Postgres>, actor: Actor<'_>) -> Result<()> {
    accounts::soft_delete_workspace(&mut **tx, actor.workspace_id)
        .await
        .map_err(internal)?;
    log(
        tx,
        actor,
        "workspace.deleted",
        "workspace",
        actor.workspace_id,
        None,
        Some(json!({ "reason": "account_deleted" })),
    )
    .await
}

async fn transfer(tx: &mut Transaction<'_, Postgres>, actor: Actor<'_>, to: &str) -> Result<()> {
    accounts::update_membership_role(&mut **tx, actor.workspace_id, to, "owner")
        .await
        .map_err(internal)?;
    log(
        tx,
        actor,
        "workspace.ownership_transferred",
        "workspace",
        actor.workspace_id,
        Some(json!({ "owner": actor.user_id })),
        Some(json!({ "owner": to, "reason": "account_deleted" })),
    )
    .await
}

fn internal(error: sqlx::Error) -> AppError {
    AppError::Internal(anyhow::anyhow!(error))
}
