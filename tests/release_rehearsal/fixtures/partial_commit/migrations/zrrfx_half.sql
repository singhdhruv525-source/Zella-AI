-- Fixture (release rehearsal): one transaction as written (begin first, commit last), but its first change is made
-- through a second connection (dblink), which commits on its own; then it fails. No reading of the file can see that:
-- the half before the error stays, and the rehearsal finds it by what it left.
begin;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
create extension if not exists dblink;
select dblink_exec(format('dbname=%s host=%s port=%s', current_database(), split_part(current_setting('unix_socket_directories'), ',', 1), current_setting('port')),
                   'create table if not exists public.zrrfx_half (id int)');
select 1 / 0;
commit;
