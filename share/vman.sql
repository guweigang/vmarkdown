-- Additive migration. No changes to historical owners or sessions.
CREATE TABLE IF NOT EXISTS vman_links (
  account TEXT PRIMARY KEY REFERENCES accounts(id),
  subject_hash TEXT NOT NULL UNIQUE,
  created BIGINT NOT NULL
);
CREATE TABLE IF NOT EXISTS vman_events (
  seq BIGSERIAL PRIMARY KEY, account TEXT NOT NULL REFERENCES accounts(id),
  action TEXT NOT NULL CHECK (action IN ('bind','login')), created BIGINT NOT NULL
);
