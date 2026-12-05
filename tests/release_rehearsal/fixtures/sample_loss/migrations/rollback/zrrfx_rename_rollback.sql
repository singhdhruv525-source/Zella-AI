-- Fixture rollback: drops its column, and also overwrites business A's customer name (the change to catch)
begin;
alter table public.customers drop column if exists nickname;
update public.customers set name = 'Changed' where id = '5a5a0000-0000-4000-8000-0000000000a1';
commit;
