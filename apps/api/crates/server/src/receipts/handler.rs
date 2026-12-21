//! Receipt queue routes (D95, AI-12, OEW-142).

use axum::{
    extract::{Query, State},
    http::StatusCode,
    Json,
};
use oewang_db::repositories::{ai as ai_repo, receipts as jobs};
use oewang_domain::{AppError, Envelope};
use serde::{Deserialize, Serialize};

use crate::{
    auth::extractor::{Auth, AuthWrite},
    receipts::queue::{self, CHANNEL_WEB},
    response::{ApiError, RequestId},
    state::AppState,
    usage::Meter,
    vault::service as vault,
};

#[derive(Debug, Deserialize)]
pub struct QueueRequest {
    pub vault_file_id: String,
    #[serde(default)]
    pub session_id: Option<String>,
    /// Start reading right away instead of waiting for the retry backoff.
    #[serde(default)]
    pub immediate: bool,
}

#[derive(Debug, Serialize)]
pub struct QueuedView {
    pub id: String,
    pub vault_file_id: String,
    pub status: String,
    pub code: Option<String>,
    pub transaction_id: Option<String>,
    pub next_attempt_at: String,
}

impl From<jobs::ReceiptJobRow> for QueuedView {
    fn from(job: jobs::ReceiptJobRow) -> Self {
        Self {
            id: job.id,
            vault_file_id: job.vault_file_id,
            status: job.status,
            code: job.last_error,
            transaction_id: job.transaction_id,
            next_attempt_at: job.next_attempt_at.to_rfc3339(),
        }
    }
}

#[derive(Debug, Deserialize)]
pub struct JobsQuery {
    #[serde(default)]
    pub files: String,
}

#[derive(Debug, Serialize)]
pub struct NoticeView {
    pub id: String,
    /// `done` or `failed`.
    pub status: String,
    pub code: Option<String>,
    pub file_name: String,
    pub transaction_id: Option<String>,
    pub transaction_name: Option<String>,
    /// A decimal string in the wallet's currency (D12).
    pub amount: Option<String>,
    pub currency_code: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct SeenRequest {
    pub ids: Vec<String>,
}

/// Queue a receipt the reader could not answer for, so nobody has to upload
/// it again. `AuthWrite`, because the job ends in a saved transaction.
pub async fn queue_receipt(
    State(state): State<AppState>,
    auth: AuthWrite,
    request_id: RequestId,
    Json(body): Json<QueueRequest>,
) -> std::result::Result<(StatusCode, Json<Envelope<QueuedView>>), ApiError> {
    let id = request_id.0;

    let result = async {
        crate::plans::require(
            &state.db,
            &auth.workspace_id,
            oewang_domain::Feature::ReceiptScan,
        )
        .await?;
        // Every queued job ends in a model read, so it is refused now rather
        // than left waiting for the month to turn (OEW-141).
        Meter::new(&state.db, &auth.workspace_id, Some(&auth.user_id))
            .check()
            .await?;
        let session_id = match body
            .session_id
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
        {
            Some(sid) => {
                ai_repo::find_session(&state.db, &auth.workspace_id, sid)
                    .await
                    .map_err(|error| AppError::Internal(anyhow::anyhow!(error)))?
                    .ok_or(AppError::SessionNotFound)?;
                Some(sid)
            }
            None => None,
        };
        // The workspace filter and the ready check are the vault's own.
        let file = vault::find(&state.db, &auth.workspace_id, &body.vault_file_id).await?;
        if file.status != "ready" {
            return Err(AppError::FileNotFound);
        }
        if body.immediate {
            queue::enqueue_now(
                &state,
                &auth.workspace_id,
                &auth.user_id,
                &file.id,
                session_id,
            )
            .await
        } else {
            queue::enqueue(
                &state,
                &auth.workspace_id,
                &auth.user_id,
                &file.id,
                CHANNEL_WEB,
                None,
                session_id,
            )
            .await
        }
    }
    .await;

    match result {
        Ok(job) => Ok((StatusCode::ACCEPTED, Json(Envelope::data(job.into(), id)))),
        Err(error) => Err(ApiError::new(error, id)),
    }
}

/// Current receipt jobs for a set of vault files in this workspace.
pub async fn list_jobs(
    State(state): State<AppState>,
    auth: Auth,
    request_id: RequestId,
    Query(query): Query<JobsQuery>,
) -> std::result::Result<Json<Envelope<Vec<QueuedView>>>, ApiError> {
    let mut ids: Vec<String> = query
        .files
        .split(',')
        .map(str::trim)
        .filter(|id| !id.is_empty())
        .map(str::to_string)
        .collect();
    ids.sort();
    ids.dedup();
    ids.truncate(50);

    if ids.is_empty() {
        return Ok(Json(Envelope::data(Vec::new(), request_id.0)));
    }

    match jobs::find_by_files(&state.db, &auth.workspace_id, &ids).await {
        Ok(rows) => Ok(Json(Envelope::data(
            rows.into_iter().map(QueuedView::from).collect(),
            request_id.0,
        ))),
        Err(error) => Err(ApiError::new(
            AppError::Internal(anyhow::anyhow!(error)),
            request_id.0,
        )),
    }
}

/// Queued web receipts that have ended and not been told yet.
pub async fn notices(
    State(state): State<AppState>,
    auth: Auth,
    request_id: RequestId,
) -> std::result::Result<Json<Envelope<Vec<NoticeView>>>, ApiError> {
    match jobs::unseen_notices(&state.db, &auth.workspace_id, &auth.user_id).await {
        Ok(rows) => Ok(Json(Envelope::data(
            rows.into_iter()
                .map(|row| NoticeView {
                    id: row.id,
                    status: row.status,
                    code: row.last_error,
                    file_name: row.file_name,
                    transaction_id: row.transaction_id,
                    transaction_name: row.transaction_name,
                    amount: row.amount.map(|amount| amount.to_string()),
                    currency_code: row.currency_code,
                })
                .collect(),
            request_id.0,
        ))),
        Err(error) => Err(ApiError::new(
            AppError::Internal(anyhow::anyhow!(error)),
            request_id.0,
        )),
    }
}

pub async fn mark_seen(
    State(state): State<AppState>,
    auth: Auth,
    request_id: RequestId,
    Json(body): Json<SeenRequest>,
) -> std::result::Result<StatusCode, ApiError> {
    jobs::mark_seen(&state.db, &auth.workspace_id, &auth.user_id, &body.ids)
        .await
        .map(|_| StatusCode::NO_CONTENT)
        .map_err(|error| ApiError::new(AppError::Internal(anyhow::anyhow!(error)), request_id.0))
}
