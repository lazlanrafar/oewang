//! What one chat turn has already spent, and what it has been challenged on.
//!
//! Two pieces of short-lived state that exist for the same reason: a cap
//! only bounds anything if something remembers what has happened so far
//! (D25, docs/security/ai-safety.md#layer-2-blast-radius).
//!
//! A third rides along for the same lifetime: the canvas artifacts the
//! analysis tools built, held between the tool call that made them and the
//! stream event that carries them to the caller (D88).
//!
//! In process memory, like the crypto sessions. Both are measured in
//! minutes, both are worthless after a restart in a way that fails closed
//! (an unknown turn is refused, an unknown challenge is re-issued), and a
//! shared store is only needed when the API runs on more than one instance,
//! which is a later change with its own decision record.

use std::{
    collections::HashMap,
    sync::{Arc, RwLock},
};

use serde_json::Value;

use super::tools::ToolOutcome;

use oewang_domain::{
    tools::{
        Tool, CONFIRMATION_TTL_SECS, MAX_CREATED_TRANSACTIONS_PER_TURN, MAX_DELETES_PER_TURN,
        MAX_WRITES_PER_TURN,
    },
    AppError, Result,
};

/// How long a turn may keep spending its budget.
///
/// Longer than any turn should take and shorter than a conversation, so a
/// turn id cannot be kept alive and drawn against later.
pub const TURN_TTL_SECS: i64 = 10 * 60;

#[derive(Debug, Default)]
struct Counters {
    opened_at: i64,
    writes: u32,
    deletes: u32,
    created: u32,
    /// Keyed by the model's tool call id. Taken, not read, so one artifact
    /// reaches the stream once.
    artifacts: HashMap<String, Artifact>,
    /// Write calls by the model's call id: `None` while it runs, then its
    /// outcome, so a transport retry of the same call is not a second write.
    writes_seen: HashMap<String, Option<ToolOutcome>>,
}

/// One canvas artifact, built by the API from the database (D88).
///
/// `kind` is one of a fixed set the web app renders. The payload never
/// passed through the AI service and was never written by the model.
#[derive(Debug, Clone, PartialEq)]
pub struct Artifact {
    pub kind: &'static str,
    pub payload: Value,
}

/// How many artifacts one turn may hold. Matches `MAX_CREATED_TRANSACTIONS_PER_TURN`
/// (D130) so a multi-transaction chat list shows every saved card (OEW-143).
pub const MAX_ARTIFACTS_PER_TURN: usize = 20;

#[derive(Default)]
struct Inner {
    turns: HashMap<String, Counters>,
    /// Keyed by session and transaction together, so a confirmation cannot
    /// be carried from one row to another (CHAT-6). Holds when it was issued
    /// and by which turn, because only a later turn can answer it.
    challenges: HashMap<(String, String), (i64, String)>,
}

#[derive(Clone, Default)]
pub struct TurnStore {
    inner: Arc<RwLock<Inner>>,
}

impl TurnStore {
    pub fn new() -> Self {
        Self::default()
    }

    /// Open a turn's budget. Called by the API when it mints the turn id,
    /// which is the only way one comes into existence.
    pub fn open(&self, turn_id: &str, now: i64) {
        let mut guard = self.inner.write().expect("turn store poisoned");
        guard.turns.insert(
            turn_id.to_string(),
            Counters {
                opened_at: now,
                ..Counters::default()
            },
        );
    }

    /// Count one tool call against the turn, refusing it if a cap is
    /// reached.
    ///
    /// Counted on the attempt rather than on success. A write that fails
    /// still asked for one, and the budget is a bound on what a turn may
    /// try, not on what it happened to achieve.
    ///
    /// A turn id the API did not mint, or one that has expired, is refused
    /// outright: it is the only way a caller could reset a counter.
    pub fn reserve(&self, turn_id: &str, tool: Tool, now: i64) -> Result<()> {
        if !tool.is_write() {
            return Ok(());
        }

        let mut guard = self.inner.write().expect("turn store poisoned");

        let Some(counters) = guard.turns.get_mut(turn_id) else {
            return Err(AppError::ToolForbidden);
        };

        if now - counters.opened_at > TURN_TTL_SECS {
            guard.turns.remove(turn_id);
            return Err(AppError::ToolForbidden);
        }

        let would_delete = counters.deletes + u32::from(tool.is_delete());
        let would_create = counters.created + u32::from(tool.creates_transaction());

        if counters.writes + 1 > MAX_WRITES_PER_TURN
            || would_delete > MAX_DELETES_PER_TURN
            || would_create > MAX_CREATED_TRANSACTIONS_PER_TURN
        {
            return Err(AppError::ToolCapExceeded);
        }

        counters.writes += 1;
        counters.deletes = would_delete;
        counters.created = would_create;

        Ok(())
    }

    /// Claim a write call id for this turn. A repeat of a finished call gets
    /// its first outcome; a repeat while the first still runs is refused,
    /// because its outcome is not known yet. An unknown turn claims nothing
    /// and is refused by `reserve`.
    pub fn begin_write(&self, turn_id: &str, call_id: &str) -> Result<Option<ToolOutcome>> {
        let mut guard = self.inner.write().expect("turn store poisoned");
        let Some(counters) = guard.turns.get_mut(turn_id) else {
            return Ok(None);
        };
        match counters.writes_seen.get(call_id) {
            Some(Some(done)) => Ok(Some(done.clone())),
            Some(None) => Err(AppError::ToolCallInProgress),
            None => {
                counters.writes_seen.insert(call_id.to_string(), None);
                Ok(None)
            }
        }
    }

    /// Settle a claimed write: keep a success for a repeat to read, forget a
    /// failure so the call can be tried again.
    pub fn finish_write(&self, turn_id: &str, call_id: &str, outcome: Option<&ToolOutcome>) {
        let mut guard = self.inner.write().expect("turn store poisoned");
        if let Some(counters) = guard.turns.get_mut(turn_id) {
            match outcome {
                Some(done) => {
                    counters
                        .writes_seen
                        .insert(call_id.to_string(), Some(done.clone()));
                }
                None => {
                    counters.writes_seen.remove(call_id);
                }
            }
        }
    }

    /// Hold an artifact until the stream picks it up.
    ///
    /// Dropped silently for a turn this process did not open or that has
    /// expired, and past the per-turn bound: an artifact is a convenience
    /// beside an answer the model already has, never a reason to fail it.
    pub fn put_artifact(&self, turn_id: &str, call_id: &str, artifact: Artifact) {
        let mut guard = self.inner.write().expect("turn store poisoned");

        if let Some(counters) = guard.turns.get_mut(turn_id) {
            if counters.artifacts.len() < MAX_ARTIFACTS_PER_TURN {
                counters.artifacts.insert(call_id.to_string(), artifact);
            }
        }
    }

    /// Hand over the artifact a tool call left, once.
    pub fn take_artifact(&self, turn_id: &str, call_id: &str) -> Option<Artifact> {
        let mut guard = self.inner.write().expect("turn store poisoned");
        guard
            .turns
            .get_mut(turn_id)
            .and_then(|counters| counters.artifacts.remove(call_id))
    }

    /// Record that this exact row has been put to the user, by this turn.
    pub fn challenge(&self, session_id: &str, transaction_id: &str, turn_id: &str, now: i64) {
        let mut guard = self.inner.write().expect("turn store poisoned");
        guard.challenges.insert(
            (session_id.to_string(), transaction_id.to_string()),
            (now, turn_id.to_string()),
        );
    }

    /// Has this exact row been challenged recently enough to be confirmed,
    /// by a turn other than this one? The user answers between turns, so a
    /// confirmation in the turn that asked came from the model, not from
    /// them (docs/security/ai-safety.md).
    pub fn challenged(
        &self,
        session_id: &str,
        transaction_id: &str,
        turn_id: &str,
        now: i64,
    ) -> bool {
        let guard = self.inner.read().expect("turn store poisoned");

        guard
            .challenges
            .get(&(session_id.to_string(), transaction_id.to_string()))
            .is_some_and(|(issued_at, asked_by)| {
                now - issued_at <= CONFIRMATION_TTL_SECS && asked_by != turn_id
            })
    }

    /// Spend the challenge. One confirmation answers one delete; a second
    /// delete of anything is challenged again.
    pub fn clear_challenge(&self, session_id: &str, transaction_id: &str) {
        let mut guard = self.inner.write().expect("turn store poisoned");
        guard
            .challenges
            .remove(&(session_id.to_string(), transaction_id.to_string()));
    }

    /// Drop what has aged out, so memory tracks live turns rather than
    /// every turn ever taken.
    pub fn sweep(&self, now: i64) -> usize {
        let mut guard = self.inner.write().expect("turn store poisoned");
        let before = guard.turns.len() + guard.challenges.len();

        guard
            .turns
            .retain(|_, counters| now - counters.opened_at <= TURN_TTL_SECS);
        guard
            .challenges
            .retain(|_, (issued_at, _)| now - *issued_at <= CONFIRMATION_TTL_SECS);

        before - (guard.turns.len() + guard.challenges.len())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const TURN: &str = "turn_1";
    const SESSION: &str = "ses_1";

    fn store() -> TurnStore {
        let store = TurnStore::new();
        store.open(TURN, 0);
        store
    }

    fn artifact() -> Artifact {
        Artifact {
            kind: "spending",
            payload: serde_json::json!({ "total": "1" }),
        }
    }

    #[test]
    fn should_refuse_a_repeat_of_a_write_that_is_still_running() {
        let store = store();
        assert!(matches!(store.begin_write(TURN, "call_1"), Ok(None)));

        assert!(matches!(
            store.begin_write(TURN, "call_1"),
            Err(AppError::ToolCallInProgress)
        ));
        assert!(matches!(store.begin_write(TURN, "call_2"), Ok(None)));
    }

    #[test]
    fn should_hand_an_artifact_over_once() {
        let store = store();
        store.put_artifact(TURN, "call_1", artifact());

        assert_eq!(store.take_artifact(TURN, "call_1"), Some(artifact()));
        assert_eq!(store.take_artifact(TURN, "call_1"), None);
        assert_eq!(store.take_artifact(TURN, "call_2"), None);
    }

    #[test]
    fn should_drop_an_artifact_for_a_turn_it_never_opened() {
        let store = store();
        store.put_artifact("turn_unknown", "call_1", artifact());
        assert_eq!(store.take_artifact("turn_unknown", "call_1"), None);
    }

    #[test]
    fn should_bound_the_artifacts_one_turn_holds() {
        let store = store();
        for index in 0..MAX_ARTIFACTS_PER_TURN + 3 {
            store.put_artifact(TURN, &format!("call_{index}"), artifact());
        }
        let held = (0..MAX_ARTIFACTS_PER_TURN + 3)
            .filter(|index| {
                store
                    .take_artifact(TURN, &format!("call_{index}"))
                    .is_some()
            })
            .count();
        assert_eq!(held, MAX_ARTIFACTS_PER_TURN);
    }

    #[test]
    fn should_not_charge_a_read_against_the_budget() {
        let store = store();
        for _ in 0..20 {
            store.reserve(TURN, Tool::SearchTransactions, 0).unwrap();
        }
        // The writes are still all there.
        store.reserve(TURN, Tool::CreateWallet, 0).unwrap();
    }

    #[test]
    fn should_refuse_the_fourth_write_in_one_turn() {
        let store = store();
        for _ in 0..MAX_WRITES_PER_TURN {
            store.reserve(TURN, Tool::CreateWallet, 0).unwrap();
        }
        let error = store.reserve(TURN, Tool::CreateWallet, 0).unwrap_err();
        assert_eq!(error.code(), "TOOL_CAP_EXCEEDED");
    }

    #[test]
    fn should_refuse_a_second_delete_in_one_turn() {
        let store = store();
        store.reserve(TURN, Tool::DeleteTransaction, 0).unwrap();
        let error = store.reserve(TURN, Tool::DeleteTransaction, 0).unwrap_err();
        assert_eq!(error.code(), "TOOL_CAP_EXCEEDED");
    }

    #[test]
    fn should_refuse_the_fourth_created_transaction() {
        let store = store();
        for _ in 0..MAX_CREATED_TRANSACTIONS_PER_TURN {
            store.reserve(TURN, Tool::CreateTransaction, 0).unwrap();
        }
        let error = store.reserve(TURN, Tool::CreateTransaction, 0).unwrap_err();
        assert_eq!(error.code(), "TOOL_CAP_EXCEEDED");
    }

    #[test]
    fn should_not_let_a_refused_call_consume_the_budget_twice() {
        let store = store();
        for _ in 0..MAX_WRITES_PER_TURN {
            store.reserve(TURN, Tool::CreateWallet, 0).unwrap();
        }
        assert!(store.reserve(TURN, Tool::CreateWallet, 0).is_err());
        assert!(store.reserve(TURN, Tool::CreateWallet, 0).is_err());
    }

    #[test]
    fn should_refuse_a_turn_the_api_never_opened() {
        let store = TurnStore::new();
        let error = store
            .reserve("turn_invented", Tool::CreateTransaction, 0)
            .unwrap_err();
        assert_eq!(error.code(), "TOOL_FORBIDDEN");
    }

    #[test]
    fn should_refuse_an_expired_turn() {
        let store = store();
        let error = store
            .reserve(TURN, Tool::CreateTransaction, TURN_TTL_SECS + 1)
            .unwrap_err();
        assert_eq!(error.code(), "TOOL_FORBIDDEN");
    }

    #[test]
    fn should_give_each_turn_its_own_budget() {
        let store = store();
        store.open("turn_2", 0);

        for _ in 0..MAX_WRITES_PER_TURN {
            store.reserve(TURN, Tool::CreateWallet, 0).unwrap();
        }
        store.reserve("turn_2", Tool::CreateWallet, 0).unwrap();
    }

    /// SEC-25
    #[test]
    fn should_answer_a_challenge_only_for_the_row_it_was_issued_for() {
        let store = store();
        store.challenge(SESSION, "txn_a", TURN, 0);

        assert!(store.challenged(SESSION, "txn_a", "turn_2", 0));
        assert!(
            !store.challenged(SESSION, "txn_b", "turn_2", 0),
            "a confirmation does not transfer"
        );
        assert!(
            !store.challenged("ses_other", "txn_a", "turn_2", 0),
            "nor does it cross sessions"
        );
    }

    /// SEC-25: the user answers between turns, never inside the one that asked.
    #[test]
    fn should_refuse_a_confirmation_in_the_turn_that_asked() {
        let store = store();
        store.challenge(SESSION, "txn_a", TURN, 0);
        assert!(!store.challenged(SESSION, "txn_a", TURN, 0));
    }

    /// SEC-25
    #[test]
    fn should_expire_a_challenge() {
        let store = store();
        store.challenge(SESSION, "txn_a", TURN, 0);

        assert!(store.challenged(SESSION, "txn_a", "turn_2", CONFIRMATION_TTL_SECS));
        assert!(!store.challenged(SESSION, "txn_a", "turn_2", CONFIRMATION_TTL_SECS + 1));
    }

    #[test]
    fn should_spend_a_challenge_when_it_is_answered() {
        let store = store();
        store.challenge(SESSION, "txn_a", TURN, 0);
        store.clear_challenge(SESSION, "txn_a");
        assert!(!store.challenged(SESSION, "txn_a", "turn_2", 0));
    }

    #[test]
    fn should_sweep_only_what_has_aged_out() {
        let store = TurnStore::new();
        store.open("turn_old", 0);
        store.open("turn_new", 1_000);
        store.challenge(SESSION, "txn_a", "turn_old", 0);
        store.challenge(SESSION, "txn_b", "turn_new", 1_000);

        assert_eq!(store.sweep(1_000), 2);
        assert!(store.reserve("turn_new", Tool::CreateWallet, 1_000).is_ok());
        assert!(store.challenged(SESSION, "txn_b", "turn_next", 1_000));
    }
}
