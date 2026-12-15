-- Zella Voice: opening hours with breaks (Create Business step 5, D-304; owner, 14 Dec 2026: "yes build step 5").
--   zella_replace_business_hours (replaced): a day has at most 3 opening ranges (HOURS_TOO_MANY) and its ranges never
--   overlap (HOURS_OVERLAP); a range that ends as the next begins is fine. The rule was on the screen and in the edge
--   function only (ARC-2, NN-6); every writer of business hours (Create Business and the business's own settings) uses
--   this function. A refusal saves nothing and keeps the hours saved before. Saved hours all pass (production, read only,
--   15 Dec 2026: no day over 3 ranges, no overlapping pair). Grants unchanged.
-- The replaced function must be exactly the version this file was written against, or already this file's; otherwise
-- VERSION_MISMATCH. It is archived first (zella_function_archive). Safe to run twice. Read committed, under the
-- zella_schema_change lock. Needs the owner's approval (NN-4). No data is changed. Verify: tests/hours_ranges/run.sh.
-- Rollback: sql/rollback/zella_hours_ranges_rollback.sql (exact; ROLLBACK_DRIFT if the function changed after this file).
begin;
set local client_min_messages = warning;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '3s';

do $$ begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  if to_regprocedure('public.zella_replace_business_hours(uuid, jsonb)') is null
     or md5(pg_get_functiondef('public.zella_replace_business_hours(uuid, jsonb)'::regprocedure)) not in ('4cb329dd5a346c89f3c4fbc9a188c265', '466239d5ea2708ba31966adff57d2c3d') then
    raise exception 'VERSION_MISMATCH: zella_replace_business_hours is missing or not the version this file was written against';
  end if;
end $$;

-- archive the replaced function (first run only: the archive keeps the original)
insert into public.zella_function_archive (migration, signature, definition, definition_md5)
select 'zella_hours_ranges', s, pg_get_functiondef(to_regprocedure(s)), md5(pg_get_functiondef(to_regprocedure(s)))
  from unnest(array['public.zella_replace_business_hours(uuid, jsonb)']) s
 where md5(pg_get_functiondef(to_regprocedure(s))) = '4cb329dd5a346c89f3c4fbc9a188c265'
on conflict (migration, signature) do nothing;

CREATE OR REPLACE FUNCTION public.zella_replace_business_hours(p_business_id uuid, p_hours jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if p_hours is null or jsonb_typeof(p_hours) <> 'array' then
    raise exception 'Invalid hours';
  end if;
  -- a day has at most 3 opening ranges (one break or two), and its ranges never overlap; one that ends as the next begins
  -- is fine (D-304; Create Business step 5 and the business's settings both save here)
  if exists (select 1 from jsonb_to_recordset(p_hours) as h(weekday smallint, opens time, closes time) group by h.weekday having count(*) > 3) then
    raise exception 'HOURS_TOO_MANY';
  end if;
  if exists (select 1 from jsonb_array_elements(p_hours) with ordinality as a(e, n)
               join jsonb_array_elements(p_hours) with ordinality as b(e, n)
                 on (a.e ->> 'weekday')::smallint = (b.e ->> 'weekday')::smallint and a.n < b.n
                and (a.e ->> 'opens')::time < (b.e ->> 'closes')::time and (b.e ->> 'opens')::time < (a.e ->> 'closes')::time) then
    raise exception 'HOURS_OVERLAP';
  end if;
  -- Serialize replacements for the same business. Any insert failure rolls back the delete.
  perform 1 from public.businesses where id = p_business_id for update;
  if not found then raise exception 'Business not found'; end if;
  delete from public.business_hours where business_id = p_business_id;
  insert into public.business_hours (business_id, weekday, opens, closes)
    select p_business_id, h.weekday, h.opens, h.closes
    from jsonb_to_recordset(p_hours) as h(weekday smallint, opens time, closes time);
end;
$function$;

-- the function is now exactly this file's (grants are unchanged: CREATE OR REPLACE keeps them)
do $$ begin
  if md5(pg_get_functiondef('public.zella_replace_business_hours(uuid, jsonb)'::regprocedure)) <> '466239d5ea2708ba31966adff57d2c3d' then
    raise exception 'VERSION_MISMATCH: zella_replace_business_hours is not this file''s version after applying it';
  end if;
end $$;
commit;
