-- A person who deleted their own account (AUTH-15, D140). The row stays,
-- because audit rows, transactions and files point at it; what made it
-- theirs is overwritten in the same transaction that sets this: the email
-- becomes a non-deliverable placeholder (so the address can sign up again),
-- the name a label, the photo and the password hash gone. A set timestamp
-- refuses every session, as `disabled_at` does.
ALTER TABLE users ADD COLUMN deleted_at timestamptz;
