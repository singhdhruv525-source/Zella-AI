-- Fixture (release rehearsal): NOT safe to run twice on purpose (no "if not exists").
begin;
create table public.zrrfx_once (id int primary key);
commit;
