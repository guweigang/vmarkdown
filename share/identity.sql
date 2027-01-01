CREATE TABLE IF NOT EXISTS profiles (
 account TEXT PRIMARY KEY REFERENCES accounts(id),
 username TEXT NOT NULL UNIQUE, nickname TEXT NOT NULL, avatar TEXT NOT NULL DEFAULT ''
);
CREATE TABLE IF NOT EXISTS recovery (
 account TEXT PRIMARY KEY REFERENCES accounts(id),
 digest TEXT NOT NULL UNIQUE, expires BIGINT NOT NULL
);
CREATE TABLE IF NOT EXISTS key_labels (
 id TEXT PRIMARY KEY REFERENCES passkeys(id) ON DELETE CASCADE,
 label TEXT NOT NULL
);
INSERT INTO profiles(account,username,nickname) VALUES('original','guweigang','愚者')
ON CONFLICT(account) DO NOTHING;
