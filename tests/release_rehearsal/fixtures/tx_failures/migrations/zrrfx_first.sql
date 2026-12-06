-- Fixture (release rehearsal): one transaction, applies cleanly.
begin;
create table if not exists public.zrrfx_first (id int primary key);
commit;
