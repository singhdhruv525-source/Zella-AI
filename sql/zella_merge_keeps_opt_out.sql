-- Zella Voice: a customer merge never undoes an opt-out (owner decision D-247, 6 Dec 2026; NN-8, PRV-6).
-- WHY: zella_merge_customers moves the dropped customer's contact_consents rows to the kept customer with their original
--   recorded_at, and consent lookups (zella_can_contact, the claim checks) take the latest row. So if the dropped record
--   opted in after the kept record opted out (or the other way round), the merged customer became contactable again,
--   and an opt-in and an opt-out at the same moment left it to chance. Do-not-contact flags were already kept (the merge
--   joins them with OR).
-- WHAT (one exact edit of zella_merge_customers): before the rows meet, each record's latest state per channel and
--   purpose is read (an opt-out wins a tie on its record); after the move, for every channel and purpose where either
--   record's latest state is an opt-out and the kept record's latest row is not plainly that opt-out, one opt-out row
--   is added for the kept customer ('system', evidence carried_by_merge and the record it came from), dated after every
--   row the kept customer has for it (now, or a millisecond after a future-dated row). Nothing else changes.
-- VERSION GUARD (DB-3; main's versions only, conduct 20): zella_merge_customers production's (08ab5747), edited by exact
--   text and checked against its result; anything else VERSION_MISMATCH, nothing changes. Original archived.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the zella_schema_change lock. Safe to run twice (DB-2).
-- WHO CAN DO WHAT AFTER: unchanged (owners, admins and managers merge).
-- VERIFY: tests/merge_keeps_opt_out/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_merge_keeps_opt_out_rollback.sql (exact; carried opt-out rows made meanwhile stay: they
--   are the business's consent records).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  s constant text := 'public.zella_merge_customers(uuid,uuid,uuid)';
  v_from constant text := '08ab5747bb24046eb2e7af03bd623a72';
  v_to constant text := '03a3a50e8740876eeaa4c2b1d39c57d3';
  o1 constant text := $o$declare k public.customers; d public.customers; t record; v_moved integer := 0; v_skipped text[] := '{}'; v_n integer;$o$;
  n1 constant text := $n$declare k public.customers; d public.customers; t record; v_moved integer := 0; v_skipped text[] := '{}'; v_n integer; v_outs jsonb;$n$;
  o2 constant text := $o$  update public.contact_consents set customer_id = p_keep, evidence = coalesce(evidence, '{}'::jsonb) || jsonb_build_object('merged_from', p_drop)
   where business_id = p_business_id and customer_id = p_drop;$o$;
  n2 constant text := $n$  -- zella_merge_keeps_opt_out (D-247, NN-8): each record's latest state per channel and purpose, before they meet (an
  -- opt-out wins a tie on its record)
  select coalesce(jsonb_agg(jsonb_build_object('channel', x.channel, 'purpose', x.purpose, 'from', x.customer_id)), '[]'::jsonb) into v_outs
    from (select distinct on (c.customer_id, c.channel, c.purpose) c.customer_id, c.channel, c.purpose, c.status
            from public.contact_consents c where c.business_id = p_business_id and c.customer_id in (p_keep, p_drop)
           order by c.customer_id, c.channel, c.purpose, c.recorded_at desc, (c.status = 'opted_out') desc) x
   where x.status = 'opted_out';
  update public.contact_consents set customer_id = p_keep, evidence = coalesce(evidence, '{}'::jsonb) || jsonb_build_object('merged_from', p_drop)
   where business_id = p_business_id and customer_id = p_drop;
  -- an opt-out on either stays the kept record's latest state: unless its latest row is plainly an opt-out (no other row
  -- at the same moment), one opt-out row dated after every row it has for that channel and purpose
  insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, evidence, recorded_by, recorded_at)
  select p_business_id, p_keep, o.channel, o.purpose, 'opted_out', 'system',
         jsonb_build_object('carried_by_merge', true, 'from', o.src), auth.uid(),
         greatest(clock_timestamp(), (select max(c.recorded_at) + interval '1 millisecond' from public.contact_consents c
                                       where c.business_id = p_business_id and c.customer_id = p_keep and c.channel = o.channel and c.purpose = o.purpose))
    from (select distinct on (e ->> 'channel', e ->> 'purpose') e ->> 'channel' as channel, e ->> 'purpose' as purpose, e ->> 'from' as src
            from jsonb_array_elements(v_outs) e order by e ->> 'channel', e ->> 'purpose', (e ->> 'from' = p_drop::text) desc) o
   where not exists (
     select 1 from (select c.status, c.recorded_at, max(c.recorded_at) over () as top from public.contact_consents c
                     where c.business_id = p_business_id and c.customer_id = p_keep and c.channel = o.channel and c.purpose = o.purpose) y
      where y.recorded_at = y.top group by y.top having bool_and(y.status = 'opted_out'));$n$;
  d text; v_new text;
begin
  if to_regprocedure(s) is null or to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  d := pg_get_functiondef(s::regprocedure);
  if md5(d) = v_to then
    if not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_merge_keeps_opt_out' and a.signature = s
                     and md5(a.definition) = a.definition_md5 and a.definition_md5 = v_from) then
      raise exception 'VERSION_MISMATCH: % is this file''s version but its original is not archived', s;
    end if;
    return;   -- already applied
  end if;
  if md5(d) <> v_from then raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', s, md5(d); end if;
  if (length(d) - length(replace(d, o1, ''))) / length(o1) <> 1 or (length(d) - length(replace(d, o2, ''))) / length(o2) <> 1 then
    raise exception 'VERSION_MISMATCH: % does not hold the text this file edits exactly once', s;
  end if;
  v_new := replace(replace(d, o1, n1), o2, n2);
  if md5(v_new) <> v_to then raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (%)', s, md5(v_new); end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_merge_keeps_opt_out', s, d, md5(d)) on conflict (migration, signature) do nothing;
  execute v_new;
end $$;
commit;
