-- Link queued web receipts to the chat session they came from, so the
-- queue posts the saved card directly into the conversation (OEW-142).

ALTER TABLE receipt_jobs
    ADD COLUMN session_id text REFERENCES ai_sessions (id) ON DELETE SET NULL;
