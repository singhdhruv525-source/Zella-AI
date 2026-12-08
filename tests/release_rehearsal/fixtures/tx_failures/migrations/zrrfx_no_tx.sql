-- Fixture (release rehearsal): NOT one transaction on purpose (no begin/commit): its first statement would commit on
-- its own before the error.
create table if not exists public.zrrfx_no_tx (id int);
select 1 / 0;
