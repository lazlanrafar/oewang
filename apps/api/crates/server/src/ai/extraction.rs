//! Reading a document the user uploaded, and asking the AI service what is
//! on it.
//!
//! Two callers share this: the receipt confirmation flow (AI-1) and the
//! statement import job (AI-4). Both hand the AI service a document and
//! take back structure; neither hands it a tool, because the bytes are
//! attacker-controlled and the component that reads them is given nothing
//! to call (D24, SEC-21). That control lives in the AI service, and the
//! test that proves it lives there too; what this module guarantees is that
//! nothing on this side ever asks for one.
//!
//! The bytes come out of the vault, never off the request. A 10 MB image
//! cannot fit in a 1 MB body (SEC-18), so the browser uploads it as chunks
//! first and names the file here (D23).
//!
//! Nothing here logs a byte, a field or an extracted value (OPS-3).

use base64::{engine::general_purpose::STANDARD, Engine};
use oewang_clients::{storage::Storage, Owe1Client, Owe1ClientError};
use oewang_db::PgPool;
use oewang_domain::{
    files::chunk_count,
    receipt::{Quality, RawDraft},
    AppError, Result,
};
use serde::{Deserialize, Serialize};

use crate::{
    usage::{Feature, Meter, Usage},
    vault::service as vault,
};

/// The AI service's own routes (docs/ai/service.md#endpoints).
const RECEIPT_PATH: &str = "/receipt/parse";
const EXTRACT_PATH: &str = "/import/extract";
const MAP_COLUMNS_PATH: &str = "/import/map-columns";
const CATEGORIZE_PATH: &str = "/receipt/categorize";

/// A document on its way to the model: the bytes, base64, and what they are.
#[derive(Debug, Serialize)]
pub struct Document {
    pub media_type: String,
    pub data: String,
}

#[derive(Debug, Serialize)]
struct ExtractionRequest<'a> {
    request_id: &'a str,
    workspace_id: &'a str,
    document: Document,
    workspace_currency: &'a str,
    today: String,
}

#[derive(Debug, Deserialize)]
pub struct ReceiptResponse {
    #[serde(default)]
    pub draft: RawDraft,
    #[serde(default)]
    pub quality: Quality,
    #[serde(default)]
    pub usage: Option<Usage>,
}

/// One row off a statement, as the model read it. Every figure is a string
/// and stays one until Rust parses it (D12, D28).
#[derive(Debug, Deserialize)]
pub struct StatementRow {
    #[serde(default)]
    pub date: Option<String>,
    #[serde(default)]
    pub description: Option<String>,
    #[serde(default)]
    pub amount: Option<String>,
    /// `expense` or `income`. Anything else is read as an expense, because
    /// a statement row with an unreadable direction is money going out far
    /// more often than not, and the review step shows every row anyway.
    #[serde(default)]
    pub direction: Option<String>,
}

#[derive(Debug, Deserialize)]
pub struct StatementResponse {
    #[serde(default)]
    pub rows: Vec<StatementRow>,
    #[serde(default)]
    pub quality: Quality,
    #[serde(default)]
    pub usage: Option<Usage>,
}

/// Fetch a ready file's bytes and label them for the model.
///
/// The file is read with a workspace filter like everything else, so a file
/// id from another workspace is a 404 and not a document (VLT-4).
pub async fn document(
    pool: &PgPool,
    store: &impl Storage,
    workspace_id: &str,
    file_id: &str,
) -> Result<Document> {
    let file = vault::find(pool, workspace_id, file_id).await?;

    if file.status != "ready" {
        // An upload that never completed is not a file yet, and saying so
        // more precisely would describe a row the caller may not own.
        return Err(AppError::FileNotFound);
    }

    let mut bytes = Vec::with_capacity(file.size as usize);
    for index in 0..chunk_count(file.size) {
        bytes.extend_from_slice(
            &vault::read_chunk(pool, store, workspace_id, file_id, index).await?,
        );
    }

    Ok(Document {
        media_type: file.r#type.clone(),
        data: STANDARD.encode(&bytes),
    })
}

/// Ask for a receipt draft (AI-1).
pub async fn parse_receipt(
    ai: &Owe1Client,
    meter: Meter<'_>,
    request_id: &str,
    workspace_currency: &str,
    document: Document,
) -> Result<ReceiptResponse> {
    meter.check().await?;
    let answer: ReceiptResponse = match call(
        ai,
        RECEIPT_PATH,
        request_id,
        meter.workspace_id,
        workspace_currency,
        document,
    )
    .await
    {
        Ok(answer) => answer,
        Err(error) => {
            record_failure(&meter, Feature::Receipt, &error).await;
            return Err(upstream(error));
        }
    };
    meter.record(Feature::Receipt, answer.usage.as_ref()).await;
    Ok(answer)
}

/// Ask for statement rows (AI-4).
pub async fn extract_statement(
    ai: &Owe1Client,
    meter: Meter<'_>,
    request_id: &str,
    workspace_currency: &str,
    document: Document,
) -> Result<StatementResponse> {
    meter.check().await?;
    let answer: StatementResponse = match call(
        ai,
        EXTRACT_PATH,
        request_id,
        meter.workspace_id,
        workspace_currency,
        document,
    )
    .await
    {
        Ok(answer) => answer,
        Err(error) => {
            record_failure(&meter, Feature::Import, &error).await;
            return Err(upstream(error));
        }
    };
    meter.record(Feature::Import, answer.usage.as_ref()).await;
    Ok(answer)
}

#[derive(Debug, Serialize)]
struct MapColumnsRequest<'a> {
    request_id: &'a str,
    workspace_id: &'a str,
    columns: &'a [String],
    sample_rows: &'a [std::collections::BTreeMap<String, String>],
}

/// Ask which column holds what (AI-9, D28).
///
/// The model sees column names and two sample rows, and returns a mapping.
/// It never sees the file, never sees an amount it will be asked about
/// again, and cannot move a decimal point: every row is transformed
/// afterwards by `csv_import::transform`.
pub async fn map_columns(
    ai: &Owe1Client,
    meter: Meter<'_>,
    request_id: &str,
    columns: &[String],
    sample_rows: &[std::collections::BTreeMap<String, String>],
) -> Result<oewang_domain::csv_import::ColumnMapping> {
    meter.check().await?;
    let answer: MapColumnsResponse = ai
        .post(
            MAP_COLUMNS_PATH,
            &MapColumnsRequest {
                request_id,
                workspace_id: meter.workspace_id,
                columns,
                sample_rows,
            },
        )
        .await
        .map_err(upstream)?;
    meter.record(Feature::Columns, answer.usage.as_ref()).await;
    Ok(answer.mapping)
}

/// The AI service answers `{mapping, model, usage}`. Read as that shape:
/// reading it as a bare mapping, as this once did, finds no field it knows
/// and returns an empty mapping without an error.
#[derive(Debug, Deserialize)]
struct MapColumnsResponse {
    #[serde(default)]
    mapping: oewang_domain::csv_import::ColumnMapping,
    #[serde(default)]
    usage: Option<Usage>,
}

#[derive(Debug, Serialize)]
struct CategorizeRequest<'a> {
    request_id: &'a str,
    workspace_id: &'a str,
    merchant: Option<&'a str>,
    items: Vec<&'a str>,
    categories: Vec<&'a str>,
    /// Ask for one category per item instead of one for the receipt.
    per_item: bool,
}

#[derive(Debug, Deserialize)]
struct CategorizeResponse {
    #[serde(default)]
    category: Option<String>,
    /// One per item sent, in order; null where the model was unsure.
    #[serde(default)]
    items: Vec<Option<String>>,
    #[serde(default)]
    usage: Option<Usage>,
}

/// Which of `categories` a saved receipt belongs to, by name (D86).
///
/// Strings only: what extraction already read, never the document. Any
/// failure is `None`, because an uncategorised transaction is a correct
/// outcome the user fixes with one tap, and a receipt must not fail to save
/// because this call did. The caller maps the name to an id by exact match.
pub async fn categorize(
    ai: &Owe1Client,
    meter: Meter<'_>,
    request_id: &str,
    merchant: Option<&str>,
    items: &[&str],
    categories: &[&str],
) -> Option<String> {
    // Past the plan's tokens is one more failure that means "no category".
    if categories.is_empty() || meter.check().await.is_err() {
        return None;
    }

    let body = CategorizeRequest {
        request_id,
        workspace_id: meter.workspace_id,
        merchant,
        items: items.to_vec(),
        categories: categories.to_vec(),
        per_item: false,
    };

    match ai
        .post::<_, CategorizeResponse>(CATEGORIZE_PATH, &body)
        .await
    {
        Ok(answer) => {
            meter
                .record(Feature::Categorize, answer.usage.as_ref())
                .await;
            answer.category
        }
        Err(error) => {
            tracing::warn!(code = error.code(), "the categorize call failed");
            None
        }
    }
}

/// Which of `categories` each of `items` belongs to, by name, in the order
/// the items were given (TXN-27).
///
/// The same call as [`categorize`] and the same reasoning: strings only, no
/// tools on the other side, and any failure is "no proposal", because an
/// item without a category is a correct outcome that stays in its
/// transaction's. The caller maps each name to an id by exact match.
pub async fn categorize_items(
    ai: &Owe1Client,
    meter: Meter<'_>,
    request_id: &str,
    merchant: Option<&str>,
    items: &[&str],
    categories: &[&str],
) -> Vec<Option<String>> {
    let mut chosen = vec![None; items.len()];
    if items.is_empty() || categories.is_empty() || meter.check().await.is_err() {
        return chosen;
    }

    let body = CategorizeRequest {
        request_id,
        workspace_id: meter.workspace_id,
        merchant,
        items: items.to_vec(),
        categories: categories.to_vec(),
        per_item: true,
    };

    match ai
        .post::<_, CategorizeResponse>(CATEGORIZE_PATH, &body)
        .await
    {
        Ok(answer) => {
            meter
                .record(Feature::Categorize, answer.usage.as_ref())
                .await;
            for (slot, name) in chosen.iter_mut().zip(answer.items) {
                *slot = name;
            }
        }
        Err(error) => {
            tracing::warn!(code = error.code(), "the categorize call failed");
        }
    }

    chosen
}

async fn call<T: serde::de::DeserializeOwned>(
    ai: &Owe1Client,
    path: &str,
    request_id: &str,
    workspace_id: &str,
    workspace_currency: &str,
    document: Document,
) -> std::result::Result<T, Owe1ClientError> {
    let body = ExtractionRequest {
        request_id,
        workspace_id,
        document,
        workspace_currency,
        // The data model carries no workspace timezone, so today is UTC
        // (docs/ai/service.md#post-chatstream-request).
        today: chrono::Utc::now().date_naive().to_string(),
    };

    ai.post(path, &body).await
}

/// A failed extraction may still have run the model, and the AI service
/// says what it spent in `meta.usage`; the plan limit counts it (D128).
async fn record_failure(meter: &Meter<'_>, feature: Feature, error: &Owe1ClientError) {
    if let Owe1ClientError::Api {
        usage: Some(usage), ..
    } = error
    {
        let usage = serde_json::from_value::<Usage>(usage.clone()).ok();
        meter.record(feature, usage.as_ref()).await;
    }
}

/// Translate the AI service's refusal into ours.
///
/// Only the code travels. An upstream message can quote the request back,
/// and the request is a receipt (OPS-3).
fn upstream(error: Owe1ClientError) -> AppError {
    let code = error.code().to_string();
    tracing::warn!(%code, "the extraction call failed");

    match code.as_str() {
        "RECEIPT_UNREADABLE" => AppError::ReceiptUnreadable,
        "STATEMENT_UNREADABLE" => AppError::StatementUnreadable,
        // Nothing read the document: every pass timed out or answered out
        // of shape. Kept apart from unreadable so nobody is told to retake
        // a photo that was fine.
        "EXTRACTION_NO_ANSWER" => AppError::ExtractionNoAnswer,
        _ => AppError::AiUnavailable,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn should_read_the_mapping_out_of_the_ai_services_answer() {
        let answer: MapColumnsResponse = serde_json::from_value(serde_json::json!({
            "mapping": { "date": "Tanggal", "amount": "Jumlah" },
            "model": "claude-sonnet-5-5",
            "usage": { "input": 120, "output": 30, "model": "claude-sonnet-5-5" },
        }))
        .unwrap();

        assert_eq!(answer.mapping.date.as_deref(), Some("Tanggal"));
        assert_eq!(answer.mapping.amount.as_deref(), Some("Jumlah"));
        assert_eq!(answer.usage.map(|usage| usage.input), Some(120));
    }

    #[test]
    fn should_map_an_unreadable_receipt_to_its_own_code() {
        let error = Owe1ClientError::Api {
            code: "RECEIPT_UNREADABLE".into(),
            message: "unreadable".into(),
            usage: None,
        };

        assert_eq!(upstream(error).code(), "RECEIPT_UNREADABLE");
    }

    #[test]
    fn should_keep_a_pass_with_no_answer_apart_from_an_unreadable_receipt() {
        let error = Owe1ClientError::Api {
            code: "EXTRACTION_NO_ANSWER".into(),
            message: "no answer".into(),
            usage: None,
        };

        assert_eq!(upstream(error).code(), "EXTRACTION_NO_ANSWER");
    }

    #[test]
    fn should_map_anything_else_to_unavailable() {
        let error = Owe1ClientError::Transport("connection refused".into());

        assert_eq!(upstream(error).code(), "AI_UNAVAILABLE");
    }

    /// D128: a refused receipt that still ran the model counts its tokens.
    #[sqlx::test(migrations = "../../migrations")]
    async fn should_record_the_tokens_of_a_failed_extraction(pool: PgPool) {
        sqlx::query("INSERT INTO workspaces (id, name, slug) VALUES ('ws_x', 'X', 'x')")
            .execute(&pool)
            .await
            .unwrap();
        let error = Owe1ClientError::Api {
            code: "RECEIPT_UNREADABLE".into(),
            message: "unreadable".into(),
            usage: Some(serde_json::json!({ "input": 900, "output": 12 })),
        };

        record_failure(&Meter::new(&pool, "ws_x", None), Feature::Receipt, &error).await;

        let tokens: i64 =
            sqlx::query_scalar("SELECT (input_tokens + output_tokens)::bigint FROM ai_usage")
                .fetch_one(&pool)
                .await
                .unwrap();
        assert_eq!(tokens, 912);
    }

    #[test]
    fn should_not_leak_an_upstream_message() {
        let error = Owe1ClientError::Api {
            code: "SOMETHING_ELSE".into(),
            message: "the receipt said Warung Tekko".into(),
            usage: None,
        };
        let mapped = upstream(error);

        assert!(!format!("{mapped}").contains("Warung Tekko"));
    }
}
