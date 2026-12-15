-- A member reports an AI answer from the chat (FB-2, D140): one more
-- feedback type. The message carries the reason and the session and
-- message ids; nothing else changes.
ALTER TABLE feedback
    DROP CONSTRAINT feedback_type_check,
    ADD CONSTRAINT feedback_type_check
        CHECK (type IN ('bug', 'feature', 'other', 'report'));
