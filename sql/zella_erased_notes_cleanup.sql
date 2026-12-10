-- Zella Voice: a one time, owner run clean up of the resolution notes left behind by customer erasures done before
-- PR #215 (PRV-5). Built, not applied: the owner approves applying it (NN-4), and running the clean up is a second,
-- separate owner action.
--
-- WHY: sql/zella_erase_customer_resolution_note.sql (PR #215) makes every future erasure also scrub
-- customer_requests.resolution_note. Customers erased before it is applied still have those notes, which staff write
-- when they resolve a request and which can hold personal details.
-- WHAT: four functions, no table, column, setting, trigger or data change when applied:
--   zella_erased_notes_candidates() (server internal, no grants): the requests whose note is left over. A request is
--     a candidate when its resolution_note is not null and not already '[removed]', its customer belongs to the same
--     business, and the erasure marker zella_erase_customer writes exists for that customer: the audit_logs row
--     action 'customer_erased', entity_type 'customer', entity_id = the customer, business_id = the request's business,
--     written at or after the request was created. A request made for an erased customer after the erasure is new
--     information and is kept. Each candidate says whether its business is under a legal hold (PRV-4).
--   zella_erased_notes_confirmation(uuid[]) (server internal, no grants): 'CLEAR <rows> <fingerprint>' for the given
--     requests as they are now. The fingerprint is the first 16 hex digits of
--     md5(string_agg(id || ':' || business_id || ':' || md5(resolution_note), ',' order by id)), so it binds which rows
--     are cleared and the words in each of them, not only how many (CodeRabbit, PR #231): a count preserving swap or a
--     note edited after the dry run no longer matches. It never returns an id or a note, only the hash.
--   zella_admin_erased_notes_dry_run(): Zella Voice owner only (security.manage, then zella_is_zella_owner, else
--     OWNER_ONLY; TEN-6). Returns {businesses: [{business_id, notes}], on_hold: [{business_id, notes}], total,
--     on_hold_total, confirmation}: counts only, never a note, customer or request identifier. Writes one audit record
--     'privacy.erased_notes_dry_run' (no business; counts only).
--   zella_admin_erased_notes_clear(p_confirm): Zella Voice owner only. Takes the legal hold lock (the one
--     zella_legal_hold_place takes), locks the candidate rows of businesses not on hold, recomputes the confirmation
--     from those locked rows and refuses with CONFIRM_MISMATCH unless p_confirm equals it, so it never runs blind, on
--     other rows, or on words that changed since the dry run and the backup. Then sets resolution_note = '[removed]' (the value
--     zella_erase_customer uses) on those rows only, touching no other column, and writes one audit record per
--     business 'privacy.erased_notes_cleared' with new_data {field: 'customer_requests.resolution_note', cleared: n}
--     (DB-13: field name and count, never the words). With nothing left to clear it returns {cleared: 0} and writes
--     nothing, so a second run is a no op. A business under a legal hold is never touched; once the hold is released a
--     new dry run lists it.
-- VERSION GUARD (DB-3): refuses with VERSION_MISMATCH unless zella_erase_customer is PR #215's version
-- (389b0421fde19766c8f8223e27aeec5b) or PR #215 with PR #223 on top (7c5d2561f8db45f9f7adcee5d1d054c6), so it is
-- never applied while erasures still leave notes behind; and unless any of the four functions that already exists is
-- exactly this file's version.
-- ORDER: after sql/zella_erase_customer_resolution_note.sql (PR #215); before or after PR #223.
-- SAFE TO RUN TWICE (DB-2): create or replace of identical definitions; the clean up itself is idempotent.
-- WHO CAN DO WHAT AFTER: only a Zella Voice owner (platform_admins role zella_owner, signed in, with two step sign in
-- where it is set up, as for every admin call) can run the dry run and the clean up. Business members, other platform
-- admins, the server key and anonymous callers cannot. Nothing else changes.
-- VERIFY (after applying):
--   select proname, md5(pg_get_functiondef(oid)) from pg_proc where proname ~ 'erased_notes' order by 1;  -- four rows
--   then, signed in as the Zella Voice owner: select public.zella_admin_erased_notes_dry_run();
--
-- BACKUP BEFORE THE CLEAN UP (NN-10): clearing the notes CANNOT be undone by the rollback or by any function. Before
-- running zella_admin_erased_notes_clear, the owner takes a backup of exactly the affected column, with psql connected
-- to the production database by the owner, saved only to the owner's encrypted backup store (never a repository,
-- ticket, chat or log; PRV-7):
--   \copy (select r.id, r.business_id, r.resolution_note, md5(r.resolution_note) as note_md5, c.confirmation from public.customer_requests r cross join (select public.zella_erased_notes_confirmation(array(select request_id from public.zella_erased_notes_candidates() where not on_hold)) as confirmation) c where r.id in (select request_id from public.zella_erased_notes_candidates() where not on_hold) order by r.id) to 'erased_notes_backup.csv' with csv header
-- CHECK THE BACKUP BEFORE CLEARING: every row's confirmation column equals the confirmation the dry run gave, and the
-- number of rows equals the dry run's total. Anyone can recompute it from the file alone: 'CLEAR <rows> ' followed by
-- the first 16 hex digits of the md5 of the rows' id:business_id:note_md5 joined with ',' in id order (and note_md5 is
-- the md5 of resolution_note). If they differ, the set changed: run a new dry run and a new backup. The clean up then
-- clears only if the rows and words are still exactly those, so it never overwrites a note the backup lacks.
-- The backup holds the very words the erasures were meant to remove, so the owner decides how long it is kept and
-- deletes it once the clean up is verified (PRV-5).
-- TESTS: tests/erased_notes_cleanup/run.sh (isolated local test database only).
-- ROLLBACK (DB-4): sql/rollback/zella_erased_notes_cleanup_rollback.sql drops the four functions only. It does NOT
-- restore cleared notes: once the clean up has run, the only way back is the backup above.
-- DEPLOY: database only, with the owner's approval (NN-4); running the clean up is a separate owner action.
-- Rules: PRV-4, PRV-5, PRV-7, TEN-1, TEN-5, TEN-6, SEC-5, SEC-6, SEC-7, SEC-9, SEC-18, DB-1 to DB-4, DB-8, DB-12, DB-13,
-- NN-4, NN-10.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  v_erase text := md5(pg_get_functiondef(to_regprocedure('public.zella_erase_customer(uuid,uuid)')));
  f record;
begin
  if to_regprocedure('public.zella_is_zella_owner()') is null or to_regprocedure('public.zella_admin_require(text)') is null
     or to_regprocedure('public.zella_admin_audit(text,text,uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_retention_on_hold(uuid)') is null then
    raise exception 'VERSION_MISMATCH: admin, audit or legal hold functions are missing';
  end if;
  if v_erase is null or v_erase not in ('389b0421fde19766c8f8223e27aeec5b', '7c5d2561f8db45f9f7adcee5d1d054c6') then
    raise exception 'VERSION_MISMATCH: apply sql/zella_erase_customer_resolution_note.sql (PR #215) first';
  end if;
  for f in select * from (values
      ('public.zella_erased_notes_candidates()', '576c729fa652367e71886a854f805413'),
      ('public.zella_erased_notes_confirmation(uuid[])', '3c6cadc12011e85285fe0c8029cbdce0'),
      ('public.zella_admin_erased_notes_dry_run()', 'b6e4c743e6521f80a6c07eccaecda109'),
      ('public.zella_admin_erased_notes_clear(text)', '35b92876063dbe206c041c65758586cc')) v(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % exists with another definition', f.sig;
    end if;
  end loop;
end $$;

create or replace function public.zella_erased_notes_candidates()
returns table (request_id uuid, business_id uuid, on_hold boolean)
language sql stable set search_path = public as $$
  select r.id, r.business_id, public.zella_retention_on_hold(r.business_id)
    from public.customer_requests r
    join public.customers c on c.id = r.customer_id and c.business_id = r.business_id
   where r.resolution_note is not null and r.resolution_note <> '[removed]'
     and exists (select 1 from public.audit_logs a
                  where a.action = 'customer_erased' and a.entity_type = 'customer'
                    and a.entity_id = r.customer_id and a.business_id = r.business_id
                    and a.created_at >= r.created_at);
$$;

create or replace function public.zella_erased_notes_confirmation(p_ids uuid[])
returns text language sql stable set search_path = public as $$
  select 'CLEAR ' || count(*) || ' '
         || left(md5(coalesce(string_agg(r.id::text || ':' || r.business_id::text || ':' || md5(r.resolution_note), ',' order by r.id), '')), 16)
    from public.customer_requests r where r.id = any (coalesce(p_ids, '{}'::uuid[]));
$$;

create or replace function public.zella_admin_erased_notes_dry_run()
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_open jsonb; v_held jsonb; v_total integer; v_held_total integer; v_count integer; v_confirm text;
begin
  perform public.zella_admin_require('security.manage');
  if not public.zella_is_zella_owner() then raise exception 'OWNER_ONLY'; end if;
  -- one statement, one snapshot: the counts and the confirmation describe the same rows
  with c as (select * from public.zella_erased_notes_candidates()),
       s as (select c.business_id, c.on_hold, count(*)::integer as n from c group by c.business_id, c.on_hold)
  select coalesce(jsonb_agg(jsonb_build_object('business_id', s.business_id, 'notes', s.n) order by s.business_id) filter (where not s.on_hold), '[]'::jsonb),
         coalesce(jsonb_agg(jsonb_build_object('business_id', s.business_id, 'notes', s.n) order by s.business_id) filter (where s.on_hold), '[]'::jsonb),
         coalesce(sum(s.n) filter (where not s.on_hold), 0), coalesce(sum(s.n) filter (where s.on_hold), 0),
         count(*) filter (where not s.on_hold),
         public.zella_erased_notes_confirmation(array(select c.request_id from c where not c.on_hold))
    into v_open, v_held, v_total, v_held_total, v_count, v_confirm
    from s;
  perform public.zella_admin_audit('privacy.erased_notes_dry_run', 'platform', null, null, null,
    jsonb_build_object('businesses', v_count, 'notes', v_total, 'on_hold_notes', v_held_total));
  return jsonb_build_object('businesses', v_open, 'on_hold', v_held, 'total', v_total, 'on_hold_total', v_held_total,
    'confirmation', v_confirm);
end $$;

create or replace function public.zella_admin_erased_notes_clear(p_confirm text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_ids uuid[]; v_done jsonb; v_cleared integer := 0; b jsonb;
begin
  perform public.zella_admin_require('security.manage');
  if not public.zella_is_zella_owner() then raise exception 'OWNER_ONLY'; end if;
  -- the lock zella_legal_hold_place takes, so a hold can't land between this check and the clearing (PRV-4)
  perform pg_catalog.pg_advisory_xact_lock(pg_catalog.hashtextextended('zella_legal_holds', 0));
  select coalesce(array_agg(s.id order by s.id), '{}') into v_ids
    from (select r.id from public.customer_requests r
           where r.id in (select c.request_id from public.zella_erased_notes_candidates() c where not c.on_hold)
           for update of r) s;
  if cardinality(v_ids) = 0 then return jsonb_build_object('cleared', 0, 'businesses', '[]'::jsonb); end if;   -- nothing left: a no op
  -- the rows and their words as they are now, locked: any change since the dry run (and the backup) refuses
  if p_confirm is null or p_confirm <> public.zella_erased_notes_confirmation(v_ids) then
    raise exception 'CONFIRM_MISMATCH';
  end if;
  with u as (
    update public.customer_requests r set resolution_note = '[removed]'
     where r.id = any (v_ids) and r.resolution_note is not null and r.resolution_note <> '[removed]'
    returning r.business_id)
  select coalesce(jsonb_agg(jsonb_build_object('business_id', x.business_id, 'cleared', x.n) order by x.business_id), '[]'::jsonb)
    into v_done
    from (select u.business_id, count(*)::integer as n from u group by u.business_id) x;
  for b in select value from jsonb_array_elements(v_done) loop
    perform public.zella_admin_audit('privacy.erased_notes_cleared', 'business', (b ->> 'business_id')::uuid, (b ->> 'business_id')::uuid, null,
      jsonb_build_object('field', 'customer_requests.resolution_note', 'cleared', (b ->> 'cleared')::integer));
    v_cleared := v_cleared + (b ->> 'cleared')::integer;
  end loop;
  return jsonb_build_object('cleared', v_cleared, 'businesses', v_done);
end $$;

revoke all on function public.zella_erased_notes_candidates(), public.zella_erased_notes_confirmation(uuid[])
  from public, anon, authenticated, service_role;
revoke all on function public.zella_admin_erased_notes_dry_run(), public.zella_admin_erased_notes_clear(text)
  from public, anon, service_role;
grant execute on function public.zella_admin_erased_notes_dry_run(), public.zella_admin_erased_notes_clear(text) to authenticated;

do $$
declare f record;
begin
  for f in select * from (values
      ('public.zella_erased_notes_candidates()', '576c729fa652367e71886a854f805413'),
      ('public.zella_erased_notes_confirmation(uuid[])', '3c6cadc12011e85285fe0c8029cbdce0'),
      ('public.zella_admin_erased_notes_dry_run()', 'b6e4c743e6521f80a6c07eccaecda109'),
      ('public.zella_admin_erased_notes_clear(text)', '35b92876063dbe206c041c65758586cc')) v(sig, want) loop
    if md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want then
      raise exception 'VERSION_MISMATCH: % is not this file''s definition after applying', f.sig;
    end if;
  end loop;
end $$;

commit;
