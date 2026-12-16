-- The kinds of push a person switched off on one device (PUSH-6, D143).
-- On the device rather than the user: it is that phone's setting, and the
-- app sends it with every registration. Empty means every kind is sent.
ALTER TABLE device_tokens
    ADD COLUMN muted text[] NOT NULL DEFAULT '{}',
    ADD CONSTRAINT device_tokens_muted_check
        CHECK (muted <@ ARRAY['receipts', 'budgets', 'invitations']);
