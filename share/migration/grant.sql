BEGIN;
SET LOCAL search_path=mdx_live,pg_catalog;
GRANT USAGE ON SCHEMA mdx_live TO mdx_share;
GRANT SELECT,INSERT ON accounts,discussion_messages TO mdx_share;
GRANT SELECT,INSERT,UPDATE ON passkeys,discussion_access,discussion_state TO mdx_share;
GRANT SELECT,INSERT,DELETE ON challenges,sessions,links TO mdx_share;
GRANT SELECT,INSERT,UPDATE,DELETE ON devices TO mdx_share;
GRANT USAGE ON SEQUENCE discussion_messages_seq_seq TO mdx_share;
COMMIT;
