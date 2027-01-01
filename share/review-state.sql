CREATE TABLE IF NOT EXISTS discussion_state (
  root TEXT PRIMARY KEY REFERENCES discussion_messages(id),
  version INTEGER NOT NULL,
  resolved TEXT NOT NULL
);
CREATE INDEX IF NOT EXISTS discussion_parent ON discussion_messages(parent);
