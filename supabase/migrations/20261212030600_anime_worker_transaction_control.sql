-- PostgreSQL forbids transaction control in procedures carrying a SET clause.
-- run_peer_worker pins search_path as its first body statement with pg_catalog.set_config instead.
alter procedure loxada_link.run_peer_worker() reset search_path;
comment on procedure loxada_link.run_peer_worker() is
'Cron-only worker. Pins search_path with pg_catalog.set_config as its first statement; a procedure SET clause is intentionally absent because transaction control (COMMIT between durable attempt and HTTPS) is required.';
