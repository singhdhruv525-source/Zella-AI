-- Apply after zella_reviews.sql. Pause and drain Google review jobs before applying,
-- revoking or changing bindings; already dispatched provider calls cannot be recalled.
-- Audit historical Google reviews and queued replies before verifying a legacy source.
begin;
do $$
declare obj text;
begin
  foreach obj in array array['public.google_review_bindings', 'public.verified_review_sources'] loop
    if to_regclass(obj) is not null and obj_description(to_regclass(obj), 'pg_class') is distinct from
        'Zella Voice: Google review profile verification v1' then
      raise exception 'VERSION_MISMATCH: unexpected object %', obj;
    end if;
  end loop;
end $$;
-- Only the database operator provisions a binding after independently verifying that
-- this business controls the profile. Never seed from tenant-supplied review_sources.
create table if not exists public.google_review_bindings (
  business_id uuid primary key references public.businesses(id) on delete cascade,
  account_id text not null check (account_id ~ '^[0-9]{1,30}$'),
  location_id text not null check (location_id ~ '^[0-9]{1,30}$')
);
comment on table public.google_review_bindings is 'Zella Voice: Google review profile verification v1';
alter table public.google_review_bindings enable row level security;
revoke all on public.google_review_bindings from public, anon, authenticated, service_role;

create or replace view public.verified_review_sources as
  select s.* from public.review_sources s where exists (
    select 1 from public.google_review_bindings b where (b.business_id, b.account_id, b.location_id)
      = (s.business_id, s.account_id, s.location_id));
comment on view public.verified_review_sources is 'Zella Voice: Google review profile verification v1';
revoke all on public.verified_review_sources from public, anon, authenticated, service_role;
do $migration$
declare f record; d text;
begin
  for f in select * from (values
    ('public.zella_review_source_save(uuid,text,text,boolean)', '66f5340d37049e59141bd049b417f0c9', 'bbfda5433f3c758fdfc028abd4d8c0e3'),
    ('public.zella_review_claim_fetch(integer)', 'dacc5e7c8b016b864e17ebbb33099704', '5cc6f8801d42bfb226946ef882877ca8'),
    ('public.zella_review_claim_posts(integer)', '80818e861c1ade88bfd03d448946d2bd', '16f9666895305af19753b6d77cd1474a'),
    ('public.zella_review_work_waiting()', '2324e46734388b42d264c2b15b7d6478', 'e310c906f0dd49b1c61f5c3f70c887e1'),
    ('public.zella_reviews_list(uuid,text)', 'e2786339cb0558569995b908ed0984e8', 'ef8841e6d88979df94c7372d5868a4d2'),
    ('public.zella_review_decide(uuid,text,text)', '3abc7388988bc67c6cec125d4bee4d86', '61c889ea10830d26bd0b39e80b557914'),
    ('public.zella_review_ingest(uuid,integer,jsonb)', '6a30e27a2bca2377eb3964298ae91109', '2399d7d331dc767c9842731c63e159d3')
  ) as t(sig, original, secured) loop
    d := pg_get_functiondef(f.sig::regprocedure);
    if md5(d) = f.secured then continue; end if;
    if md5(d) <> f.original then raise exception 'VERSION_MISMATCH: %', f.sig; end if;
    if f.sig like '%source_save(%' then
      d := replace(d, '  insert into public.review_sources', $guard$  if not exists (select 1 from public.google_review_bindings b where b.business_id = p_business_id
                 and b.account_id = trim(p_account_id) and b.location_id = trim(p_location_id)) then
    raise exception 'GOOGLE_PROFILE_NOT_VERIFIED';
  end if;
  insert into public.review_sources$guard$);
    else
      -- Filter reads only; claims and result updates still write the underlying source.
      d := replace(replace(d, 'from public.review_sources', 'from public.verified_review_sources'),
                              'join public.review_sources', 'join public.verified_review_sources');
    end if;
    if md5(d) <> f.secured then raise exception 'VERSION_MISMATCH: %', f.sig; end if;
    execute d;
  end loop;
end $migration$;
commit;
