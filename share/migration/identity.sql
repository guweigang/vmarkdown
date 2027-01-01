BEGIN;
SET LOCAL search_path=mdx_live,pg_catalog;
SET LOCAL lock_timeout='2s';
\ir ../identity.sql
GRANT SELECT,INSERT ON profiles TO mdx_share;
GRANT UPDATE(nickname,avatar) ON profiles TO mdx_share;
GRANT SELECT,INSERT,UPDATE,DELETE ON recovery TO mdx_share;
GRANT SELECT,INSERT ON key_labels TO mdx_share;
GRANT DELETE ON passkeys TO mdx_share;
SELECT username,nickname FROM profiles WHERE account='original';
COMMIT;
