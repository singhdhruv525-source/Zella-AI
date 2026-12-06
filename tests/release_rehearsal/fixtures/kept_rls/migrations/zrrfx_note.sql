-- Fixture
begin;
alter table public.zrrfx_notes add column if not exists body text;
commit;
