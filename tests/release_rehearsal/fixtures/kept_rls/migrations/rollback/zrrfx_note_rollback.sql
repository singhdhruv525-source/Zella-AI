-- Fixture rollback: keeps the column and its rows, but also turns row security on (the change to catch)
begin;
alter table public.zrrfx_notes enable row level security;
commit;
