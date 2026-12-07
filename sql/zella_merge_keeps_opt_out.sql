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
--   The merge also refuses a dropped record that is already merged away or archived (MERGE_ALREADY_MERGED, a stable
--   code the app translates, DB-12), checked before it waits for that record and again once it holds it; an archived
--   kept record is still refused (KEEP_ARCHIVED).
-- ONE MERGE AT A TIME PER BUSINESS (backend review on #728): after its role check and before any row lock,
--   zella_merge_customers takes a transaction advisory lock for its business,
--   pg_advisory_xact_lock(hashtextextended('zella_merge|' || p_business_id::text, 0)), held to commit. Merges in one
--   business never overlap; merges in different businesses never share a customer (every lock is by business_id).
-- LOCK ORDER: so no wait-for cycle between customer row locks can form. Every path that takes customer row locks:
--   - zella_merge_customers: waits for the business's merge lock holding no customer (the API calls it as its own
--     statement; zella_resolve_duplicate holds only its review row first). Then it locks keep, then drop. Only a
--     merge sets merged_into, and no other merge runs, so the drop it saw live (MERGE_ALREADY_MERGED otherwise, checked
--     before it waits and again once it holds it) stays live while it holds keep and waits for drop. An archived keep
--     is refused (KEEP_ARCHIVED) once it holds it, holding nothing else then.
--   - zella_merged_flag_carry: fires only on a merged-away record (it holds that row) and waits for the live customer
--     at the end of its chain. It holds at most that one customer, and only ever waits on a merge or a writer.
--   - zella_consent_customer_guard and zella_customer_lock_final: wait for the given customer with a key share lock
--     released at once (a subtransaction), then lock only the final customer. They hold at most that one customer.
--   - zella_record_consent: one customer through the guard, then its flag on the same customer.
--   - zella_set_contact_preferences: zella_customer_lock_final, then updates and consent rows on that same customer.
--   - zella_receive_inbound_email: a key share on the matched customer (its conversation and message rows), then
--     zella_record_consent and zella_customer_lock_final, which end on that customer when it is live, or on the end of
--     its chain when it was merged away.
--   - a direct flag write: one row; on a merged-away row it is the carry above.
--   So every session but the one merge holds at most one customer, and the only ones that wait while holding one hold
--   a merged-away record and wait for a live one. The one merge waits only for keep (holding no customer) or for a
--   live drop, whose holder waits for nothing a merge holds. No cycle can form, and an opt-out is never a deadlock's
--   victim (NN-8). The same lock also removes the deadlock between merge(K, D) and merge(D, K): the second waits for
--   the first and is then refused (KEEP_ARCHIVED or MERGE_ALREADY_MERGED).
-- A START with an old id during an in-flight merge is resolved after the merge wait: zella_record_consent flags the
--   customer its consent row landed on (the consent write guard's choice), and zella_set_contact_preferences waits
--   through zella_customer_lock_final and then reads the customer in a statement of its own (as the merge left it,
--   phone and email included), so a do-not-contact flag set or cleared with a merged-away id, and its opt-out rows,
--   reach the kept customer, even while the merge is still running; an unsubscribe reply by email
--   (zella_receive_inbound_email) suppresses the kept customer's email the same way (CodeAnt P2 on #728).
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
  v_to constant text := '8ae898332920a7c2bad51997daabbd70';
  o1 constant text := $o$declare k public.customers; d public.customers; t record; v_moved integer := 0; v_skipped text[] := '{}'; v_n integer;$o$;
  n1 constant text := $n$declare k public.customers; d public.customers; t record; v_moved integer := 0; v_skipped text[] := '{}'; v_n integer; v_outs jsonb; v_kp text; v_km text;$n$;
  o3 constant text := $o$  select * into d from public.customers where id = p_drop and business_id = p_business_id for update;$o$;
  n3 constant text := $n$  -- zella_merge_keeps_opt_out: a record already merged away (or archived) can't be merged again
  -- (MERGE_ALREADY_MERGED; CodeAnt P2 on #728): checked before this merge waits for it, and again once it is locked, so
  -- a merge never holds the kept customer while waiting for an archived record (see the lock order note above)
  if exists (select 1 from public.customers x where x.id = p_drop and x.business_id = p_business_id
               and (x.status = 'archived' or coalesce(x.metadata, '{}'::jsonb) ? 'merged_into')) then
    raise exception 'MERGE_ALREADY_MERGED';
  end if;
  select * into d from public.customers where id = p_drop and business_id = p_business_id for update;
  if d.status = 'archived' or coalesce(d.metadata, '{}'::jsonb) ? 'merged_into' then raise exception 'MERGE_ALREADY_MERGED'; end if;$n$;
  o4 constant text := $o$  select * into k from public.customers where id = p_keep and business_id = p_business_id for update;$o$;
  n4 constant text := $n$  -- zella_merge_keeps_opt_out: one merge at a time per business, taken before any row lock and held to commit, so
  -- merges never overlap and no lock cycle with the flag carry or a consent writer can form (the lock order note above)
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_merge|' || p_business_id::text, 0));
  select * into k from public.customers where id = p_keep and business_id = p_business_id for update;$n$;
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
  if md5(pg_get_functiondef('public.zella_consent_latest(uuid,uuid,text,text,text,text)'::regprocedure)) <> '59b215f9aa6f063788fa8e041fa8ee90' then
    raise exception 'VERSION_MISMATCH: zella_consent_latest is not sql/zella_consent_tie_opt_out.sql''s version';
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
  if (length(d) - length(replace(d, o1, ''))) / length(o1) <> 1 or (length(d) - length(replace(d, o2, ''))) / length(o2) <> 1
     or (length(d) - length(replace(d, o3, ''))) / length(o3) <> 1 or (length(d) - length(replace(d, o4, ''))) / length(o4) <> 1 then
    raise exception 'VERSION_MISMATCH: % does not hold the text this file edits exactly once', s;
  end if;
  v_new := replace(replace(replace(replace(d, o1, n1), o2, n2), o3, n3), o4, n4);
  if md5(v_new) <> v_to then raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (%)', s, md5(v_new); end if;
  insert into public.zella_function_archive (migration, signature, definition, definition_md5)
  values ('zella_merge_keeps_opt_out', s, d, md5(d)) on conflict (migration, signature) do nothing;
  execute v_new;
end $$;

-- a consent written while a merge runs, or just after it (CodeAnt P1 on #728; NN-8): every write of a consent row for a
-- customer first waits on that customer, so it waits for a merge in progress (the merge holds both
-- customers for update, then moves their consent: customers first, then consent, the same order here). After the
-- wait, a row for a customer since merged away goes to the customer it was merged into (in the same business), so a
-- late opt-out always lands on the kept record. The merge's own moves and carried rows meet a current customer and pass.
-- It waits for the merge with a key share lock that it releases at once, follows the chain to its end (any length; a
-- cycle is refused), then locks only that customer FOR NO KEY UPDATE, the strongest lock the writer will need (its
-- do-not-contact flag update), so no lock is upgraded later while a merge waits (CodeAnt P1 on #728). That wait,
-- follow and lock is one shared helper, zella_customer_lock_final, which every writer of a consent row or a
-- do-not-contact flag for a given customer id uses (ARC-7; CodeAnt P2 on #728)
do $$ begin
  if (to_regprocedure('public.zella_consent_customer_guard()') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_consent_customer_guard()'))) <> '0fc2601ceb17dadd841fcb211b0e2016')
     or (to_regprocedure('public.zella_customer_resolve_merged(uuid,uuid)') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_customer_resolve_merged(uuid,uuid)'))) <> '28a7d3336270539af0bf2b08262b1ad2')
     or (to_regprocedure('public.zella_customer_lock_final(uuid,uuid)') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_customer_lock_final(uuid,uuid)'))) <> '731114ac61433dd47bda4accb6449937')
     or (to_regprocedure('public.zella_merged_flag_carry()') is not null
      and md5(pg_get_functiondef(to_regprocedure('public.zella_merged_flag_carry()'))) <> 'c63806d13c9022b6053cfadfb946b434')
     or exists (select 1 from pg_trigger where tgrelid = 'public.contact_consents'::regclass and tgname = 'zella_consent_customer_guard'
                  and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zella_consent_customer_guard BEFORE INSERT OR UPDATE OF customer_id ON public.contact_consents FOR EACH ROW EXECUTE FUNCTION zella_consent_customer_guard()')
     or exists (select 1 from pg_trigger where tgrelid = 'public.customers'::regclass and tgname = 'zella_merged_flag_carry'
                  and pg_get_triggerdef(oid) <> 'CREATE TRIGGER zella_merged_flag_carry AFTER UPDATE OF do_not_contact, do_not_sms, do_not_call, do_not_email ON public.customers FOR EACH ROW EXECUTE FUNCTION zella_merged_flag_carry()') then
    raise exception 'VERSION_MISMATCH: zella_customer_resolve_merged, zella_customer_lock_final, zella_consent_customer_guard or zella_merged_flag_carry is not this file''s';
  end if;
end $$;
-- one place that follows a merged-away customer to the one it was merged into, to the end of the chain, within the
-- business (ARC-7); zella_customer_lock_final uses it after the merge wait, so a consent row and its do-not-contact
-- flag always reach the same customer (CodeAnt P2 on #728). A cycle, or a chain that leaves the business (only
-- possible by hand), is refused
create or replace function public.zella_customer_resolve_merged(p_business_id uuid, p_customer_id uuid) returns uuid
language plpgsql stable security definer set search_path = '' as $f$
declare v uuid := p_customer_id; c record; v_seen uuid[] := '{}'; v_next uuid;
begin
  if v is null then return null; end if;
  loop
    select x.id, x.status, x.metadata into c from public.customers x where x.id = v and x.business_id = p_business_id;
    exit when c.id is null or c.status is distinct from 'archived' or not (coalesce(c.metadata, '{}'::jsonb) ? 'merged_into');
    if v = any (v_seen) then raise exception 'CONSENT_CUSTOMER_CYCLE'; end if;
    v_seen := v_seen || v;
    v_next := (c.metadata ->> 'merged_into')::uuid;
    if not exists (select 1 from public.customers x where x.id = v_next and x.business_id = p_business_id) then
      raise exception 'MERGE_CHAIN_BROKEN';
    end if;
    v := v_next;
  end loop;
  return v;
end $f$;
revoke all on function public.zella_customer_resolve_merged(uuid, uuid) from public, anon, authenticated, service_role;

-- the customer a write for p_customer_id must reach, locked (CodeAnt P1 and P2 on #728; NN-8). Server only: the consent
-- write guard, zella_record_consent (through that guard) and zella_set_contact_preferences use it, never a caller
--   1. waits for a merge in progress on the customer (its FOR UPDATE), holding nothing after: the lock is taken in a
--      subtransaction that ends at once
--   2. follows merged_into to the end of the chain, within the business (zella_customer_resolve_merged)
--   3. locks only that final customer FOR NO KEY UPDATE, the strongest lock a writer needs (a do-not-contact flag
--      update), so there is no later upgrade while a merge waits; two writers for one customer queue
--   4. merged away while this waited: follows again
-- A customer not in the business comes back as given and nothing is locked (the caller refuses or its foreign key does)
create or replace function public.zella_customer_lock_final(p_business_id uuid, p_customer_id uuid) returns uuid
language plpgsql security definer set search_path = '' as $f$
declare c record; v uuid := p_customer_id;
begin
  if v is null then return null; end if;
  loop
    begin
      perform 1 from public.customers x where x.id = v and x.business_id = p_business_id for key share;
      raise exception 'ZELLA_MERGE_WAITED';
    exception when raise_exception then
      if sqlerrm <> 'ZELLA_MERGE_WAITED' then raise; end if;
    end;
    v := public.zella_customer_resolve_merged(p_business_id, v);
    select x.id, x.status, x.metadata into c from public.customers x where x.id = v and x.business_id = p_business_id for no key update;
    exit when c.id is null or c.status is distinct from 'archived' or not (coalesce(c.metadata, '{}'::jsonb) ? 'merged_into');
  end loop;
  return v;
end $f$;
revoke all on function public.zella_customer_lock_final(uuid, uuid) from public, anon, authenticated, service_role;

create or replace function public.zella_consent_customer_guard() returns trigger
language plpgsql security definer set search_path = '' as $f$
declare v_target uuid;
begin
  if new.customer_id is null then return new; end if;
  v_target := public.zella_customer_lock_final(new.business_id, new.customer_id);
  if v_target is distinct from new.customer_id then
    new.evidence := coalesce(new.evidence, '{}'::jsonb) || jsonb_build_object('redirected_from_merged', new.customer_id);
    new.customer_id := v_target;
  end if;
  return new;
end $f$;
revoke all on function public.zella_consent_customer_guard() from public, anon, authenticated, service_role;

-- zella_record_consent, zella_set_contact_preferences and zella_receive_inbound_email write a consent row and a do-not-contact flag for one
-- customer: given a merged-away customer's id, both now reach the kept customer, not only the row, also while the merge
-- is still running. zella_record_consent flags the customer its insert returns (the guard's choice after the merge
-- wait); zella_set_contact_preferences waits through zella_customer_lock_final and then reads its customer in a
-- statement of its own, so it sees the customer as the merge left it. zella_receive_inbound_email's unsubscribe
-- suppression goes through the helper too, so it lands on the kept customer (exact text edits, production's versions
-- only, originals archived; CodeAnt P2 on #728, backend review)
do $$
declare
  v constant jsonb := jsonb_build_array(
    jsonb_build_object('sig', 'public.zella_record_consent(uuid,text,text,text,uuid,text,text,text,text,jsonb)', 'pairs', '[["4044d26f09c28639deeffa61a4449beb", "ee24be23d3c8283965d95b85d43d6fb7"]]'::jsonb,
      'old', $o$  returning id into v_id;$o$,
      'new', $n$  returning id, customer_id into v_id, v_cust;   -- zella_merge_keeps_opt_out: the customer the row landed on after any merge wait (a merged-away id means its kept customer), so the flag below reaches the same customer$n$),
    jsonb_build_object('sig', 'public.zella_set_contact_preferences(uuid,uuid,text,boolean,boolean,boolean)', 'pairs', '[["9f241bc9f8f1e3ed6c89479e1e701e56", "332357c1782f9ca72de984891b04a4b0"]]'::jsonb,
      'old', $o$declare c record;
begin
  if not public.zella_has_role(p_business_id, array['owner','admin','manager','staff']) then raise exception 'NOT_ALLOWED'; end if;
  select * into c from public.customers where id = p_customer_id and business_id = p_business_id;$o$,
      'new', $n$declare c record; v_cust uuid;
begin
  if not public.zella_has_role(p_business_id, array['owner','admin','manager','staff']) then raise exception 'NOT_ALLOWED'; end if;
  -- zella_merge_keeps_opt_out: wait for a merge in progress (a merged-away id means its kept customer, locked), then read
  -- the customer in a statement of its own, so it is read as the merge left it (its phone and email included)
  v_cust := public.zella_customer_lock_final(p_business_id, p_customer_id);
  select * into c from public.customers where id = v_cust and business_id = p_business_id;$n$),
    -- production's receiver, or main's sql/zella_inbound_email_sender.sql's (6a50df02) when that file is applied first
    jsonb_build_object('sig', 'public.zella_receive_inbound_email(text,jsonb)',
      'pairs', '[["1f3faa7e6a9fe868b8fd87c4cf22c880", "932cfbf936e7b423c334ecd16f5efd34"], ["6a50df0218c690b415494d843fbacdcc", "3ecb45212ec9bb6f6f82882cd7a6c18a"]]'::jsonb,
      'old', $o$      update public.customers set do_not_email = true, email_suppressed_at = now(), email_suppressed_reason = 'unsubscribed'$o$,
      'new', $n$      v_cust := public.zella_customer_lock_final(v_biz, v_cust);   -- zella_merge_keeps_opt_out: after any merge wait, the kept customer
      update public.customers set do_not_email = true, email_suppressed_at = now(), email_suppressed_reason = 'unsubscribed'$n$));
  r jsonb; s text; d text; v_new text;
begin
  for r in select * from jsonb_array_elements(v) loop
    s := r ->> 'sig';
    if to_regprocedure(s) is null then raise exception 'VERSION_MISMATCH: % is missing', s; end if;
    d := md5(pg_get_functiondef(s::regprocedure));
    -- each pair is a version this file accepts and the version it edits it to
    if exists (select 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 1 = d) then
      if not exists (select 1 from public.zella_function_archive a, jsonb_array_elements(r -> 'pairs') p
                      where a.migration = 'zella_merge_keeps_opt_out' and a.signature = s and p ->> 1 = d
                        and md5(a.definition) = a.definition_md5 and a.definition_md5 = p ->> 0) then
        raise exception 'VERSION_MISMATCH: % is this file''s version but its original is not archived', s;
      end if;
    elsif not exists (select 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 0 = d) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', s, d;
    end if;
  end loop;
  for r in select * from jsonb_array_elements(v) loop
    s := r ->> 'sig'; d := pg_get_functiondef(s::regprocedure);
    if exists (select 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 1 = md5(d)) then continue; end if;
    if (length(d) - length(replace(d, r ->> 'old', ''))) / length(r ->> 'old') <> 1 then
      raise exception 'VERSION_MISMATCH: % does not hold the text this file edits exactly once', s;
    end if;
    v_new := replace(d, r ->> 'old', r ->> 'new');
    if md5(v_new) is distinct from (select p ->> 1 from jsonb_array_elements(r -> 'pairs') p where p ->> 0 = md5(d)) then raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (%)', s, md5(v_new); end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_merge_keeps_opt_out', s, d, md5(d)) on conflict (migration, signature) do nothing;
    execute v_new;
  end loop;
end $$;
drop trigger if exists zella_consent_customer_guard on public.contact_consents;
create trigger zella_consent_customer_guard before insert or update of customer_id on public.contact_consents
  for each row execute function public.zella_consent_customer_guard();
-- and a do-not-contact flag set on a customer since merged away (a writer holding its old id) is carried to the customer
-- at the end of its merge chain, in the same business, audited; never cleared. It sets that customer directly, never
-- through the records in between (one may already have the flag; CodeAnt P2 on #728).
-- It waits for that customer's lock, so the flag always arrives (NN-8). That wait can't deadlock: it holds only a
-- merged-away record, merges in one business run one at a time, and the one merge never waits for a merged-away
-- record while holding a customer (MERGE_ALREADY_MERGED, KEEP_ARCHIVED; the lock order note at the top of this file)
create or replace function public.zella_merged_flag_carry() returns trigger
language plpgsql security definer set search_path = '' as $f$
declare v_final uuid; c record;
begin
  if new.status is distinct from 'archived' or not (coalesce(new.metadata, '{}'::jsonb) ? 'merged_into') then return null; end if;
  if not ((coalesce(new.do_not_contact, false) and not coalesce(old.do_not_contact, false)) or (coalesce(new.do_not_sms, false) and not coalesce(old.do_not_sms, false))
          or (coalesce(new.do_not_call, false) and not coalesce(old.do_not_call, false)) or (coalesce(new.do_not_email, false) and not coalesce(old.do_not_email, false))) then
    return null;
  end if;
  v_final := public.zella_customer_resolve_merged(new.business_id, new.id);
  loop
    if v_final is null or v_final = new.id or not exists (select 1 from public.customers x where x.id = v_final and x.business_id = new.business_id) then
      return null;
    end if;
    select x.id, x.status, x.metadata into c from public.customers x where x.id = v_final and x.business_id = new.business_id for no key update;
    -- merged away while this waited: on to the end of its chain
    exit when c.id is null or c.status is distinct from 'archived' or not (coalesce(c.metadata, '{}'::jsonb) ? 'merged_into');
    v_final := public.zella_customer_resolve_merged(new.business_id, v_final);
  end loop;
  update public.customers k set
      do_not_contact = coalesce(k.do_not_contact, false) or coalesce(new.do_not_contact, false),
      do_not_sms = coalesce(k.do_not_sms, false) or coalesce(new.do_not_sms, false),
      do_not_call = coalesce(k.do_not_call, false) or coalesce(new.do_not_call, false),
      do_not_email = coalesce(k.do_not_email, false) or coalesce(new.do_not_email, false),
      updated_at = now()
   where k.id = v_final and k.business_id = new.business_id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
  values (new.business_id, auth.uid(), 'customer.merged_flag_carried', 'customer', v_final,
          jsonb_build_object('from', new.id, 'do_not_contact', new.do_not_contact, 'do_not_sms', new.do_not_sms,
                             'do_not_call', new.do_not_call, 'do_not_email', new.do_not_email));
  return null;
end $f$;
revoke all on function public.zella_merged_flag_carry() from public, anon, authenticated, service_role;
drop trigger if exists zella_merged_flag_carry on public.customers;
create trigger zella_merged_flag_carry after update of do_not_contact, do_not_sms, do_not_call, do_not_email on public.customers
  for each row execute function public.zella_merged_flag_carry();
commit;
