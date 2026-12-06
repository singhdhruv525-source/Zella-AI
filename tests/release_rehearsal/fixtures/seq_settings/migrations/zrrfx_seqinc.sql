-- Fixture (release rehearsal): changes the sequence's increment and cache.
begin;
alter sequence public.zrrfx_seq increment by 5 cache 10;
commit;
