-- Fixture (release rehearsal): a table and a function, safe to run twice.
begin;
create table if not exists public.zrrfx_notes (id int primary key, body text not null);
create or replace function public.zrrfx_note_count() returns bigint language sql as $$ select count(*) from public.zrrfx_notes $$;
commit;
