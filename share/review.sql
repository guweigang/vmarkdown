CREATE TABLE IF NOT EXISTS discussion_access(
 link TEXT PRIMARY KEY REFERENCES links(id), enabled INTEGER NOT NULL, revision INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS discussion_messages(
 id TEXT PRIMARY KEY, link TEXT NOT NULL REFERENCES links(id), parent TEXT,
 author TEXT NOT NULL, body TEXT NOT NULL, anchor TEXT, created INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS discussion_link ON discussion_messages(link,created);
