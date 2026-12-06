-- Zella Voice: a customer merge never undoes an opt-out (owner decision D-247, 6 Dec 2026; NN-8, PRV-6).
-- WHY: zella_merge_customers moves the dropped customer's contact_consents rows to the kept customer with their original
--   recorded_at, and consent lookups (zella_can_contact, the claim checks) take the latest row. So if the dropped record
--   opted in after the kept record opted out (or the other way round), the merged customer became contactable again,
--   and an opt-in and an opt-out at the same moment left it to chance. Do-not-contact flags were already kept (the merge
--   joins them with OR).
-- WHAT (one exact edit of zella_merge_customers): before the rows meet, each record's effective latest state per
--   channel and purpose is read exactly as zella_can_contact reads it, through zella_consent_latest (its own rows and
--   its number's and address's, so an opt-out recorded on a number or address alone counts; an opt-out wins a tie;
--   CodeAnt P1 on #728); after the move, for every channel and purpose where either record's state is an opt-out and
--   the kept record, with the number and address it has now, does not already read as opted out, one opt-out row is
--   added for the kept customer ('system', evidence carried_by_merge and the record it came from), dated after every row
--   that reading looks at (now, or a millisecond after a future-dated row). Nothing else changes.
-- NEEDS: sql/zella_consent_tie_opt_out.sql first (zella_consent_latest); before it, VERSION_MISMATCH naming it.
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
  v_to constant text := '999a576b84eae4f5f20cc8415cb98d16';
  o1 constant text := $o$declare k public.customers; d public.customers; t record; v_moved integer := 0; v_skipped text[] := '{}'; v_n integer;$o$;
  n1 constant text := $n$declare k public.customers; d public.customers; t record; v_moved integer := 0; v_skipped text[] := '{}'; v_n integer; v_outs jsonb; v_kp text; v_km text;$n$;
  o2 constant text := $o$  update public.contact_consents set customer_id = p_keep, evidence = coalesce(evidence, '{}'::jsonb) || jsonb_build_object('merged_from', p_drop)
   where business_id = p_business_id and customer_id = p_drop;$o$;
  n2 constant text := $n$  -- zella_merge_keeps_opt_out (D-247, NN-8): each record's effective latest state per channel and purpose before they
  -- meet, read as zella_can_contact reads it (zella_consent_latest: its own rows and its number's and address's; an
  -- opt-out wins a tie), so an opt-out recorded on a number or address alone counts too (CodeAnt P1 on #728)
  select coalesce(jsonb_agg(jsonb_build_object('channel', p.channel, 'purpose', p.purpose, 'from', r.id)), '[]'::jsonb) into v_outs
    from (select distinct c.channel, c.purpose from public.contact_consents c
           where c.business_id = p_business_id
             and (c.customer_id in (p_keep, p_drop) or c.phone_digits in (public.zella_digits(k.phone), public.zella_digits(d.phone))
                  or c.email_lower in (lower(k.email), lower(d.email)))) p
    cross join (values (k.id, public.zella_digits(k.phone), lower(k.email)), (d.id, public.zella_digits(d.phone), lower(d.email))) r(id, digits, mail)
   where public.zella_consent_latest(p_business_id, r.id, r.digits, r.mail, p.channel, p.purpose) = 'opted_out';
  update public.contact_consents set customer_id = p_keep, evidence = coalesce(evidence, '{}'::jsonb) || jsonb_build_object('merged_from', p_drop)
   where business_id = p_business_id and customer_id = p_drop;
  -- an opt-out on either stays the kept record's latest state: unless the kept record, with the number and address it
  -- has now (its own, or the dropped record's it took over above), already reads as opted out, one opt-out row on it,
  -- dated after every row that reading looks at. A future-dated opt-in doesn't count yet (zella_consent_latest), but it
  -- would once its time comes; dating the carried opt-out after it keeps the merge from undoing the opt-out later
  select c.phone, c.email into v_kp, v_km from public.customers c where c.id = p_keep and c.business_id = p_business_id;
  insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, evidence, recorded_by, recorded_at)
  select p_business_id, p_keep, o.channel, o.purpose, 'opted_out', 'system',
         jsonb_build_object('carried_by_merge', true, 'from', o.src), auth.uid(),
         greatest(clock_timestamp(), (select max(c.recorded_at) + interval '1 millisecond' from public.contact_consents c
                                       where c.business_id = p_business_id and c.channel = o.channel and c.purpose = o.purpose
                                         and (c.customer_id = p_keep or (public.zella_digits(v_kp) is not null and c.phone_digits = public.zella_digits(v_kp))
                                              or (v_km is not null and c.email_lower = lower(v_km)))))
    from (select distinct on (e ->> 'channel', e ->> 'purpose') e ->> 'channel' as channel, e ->> 'purpose' as purpose, e ->> 'from' as src
            from jsonb_array_elements(v_outs) e order by e ->> 'channel', e ->> 'purpose', (e ->> 'from' = p_drop::text) desc) o
   where public.zella_consent_latest(p_business_id, p_keep, public.zella_digits(v_kp), lower(v_km), o.channel, o.purpose) is distinct from 'opted_out'
      or exists (select 1 from public.contact_consents c   -- a future-dated opt-in it reads would count once its time comes
                  where c.business_id = p_business_id and c.channel = o.channel and c.purpose = o.purpose and c.status = 'opted_in'
                    and c.recorded_at > clock_timestamp()
                    and (c.customer_id = p_keep or (public.zella_digits(v_kp) is not null and c.phone_digits = public.zella_digits(v_kp))
                         or (v_km is not null and c.email_lower = lower(v_km))));$n$;
  d text; v_new text;
begin
  if to_regprocedure(s) is null or to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
  if to_regprocedure('public.zella_consent_latest(uuid,uuid,text,text,text,text)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_consent_tie_opt_out.sql first (zella_consent_latest is missing)';
  end if;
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
