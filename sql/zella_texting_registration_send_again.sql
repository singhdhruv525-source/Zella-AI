-- Zella Voice: the business asks Zella Voice to send its texting registration again (M10 "Fix the registration", owner
-- decision D-93, 4 Dec 2026; §27 "Texting registration"; rules COM-10, TEN-3, TEN-9, SEC-17, DB-13, NN-11).
-- Purpose: when the carriers ask for a change (status rejected, sql/zella_texting_registration.sql), the business sees
--   what they said and taps "Send it again"; the Zella Voice team then resubmits by hand. No provider integration
--   (D-93): nothing here calls a provider, and nothing says the registration was resubmitted until an admin records
--   'submitted' with the existing audited admin function.
--   1. texting_registrations gets fix_requested_at, fix_requested_by, fix_requested_for and fix_note (up to 300 characters). Members of
--      the business already read their own row (row security from sql/zella_texting_registration.sql).
--   2. zella_texting_registration_send_again(p_business, p_note): an active owner or admin of that business (two step
--      sign in once set up); only while its registration is rejected (else NOT_REJECTED); one open request per
--      rejection: asking again before Zella Voice records a new submission changes nothing (changed false). The
--      request names the rejection it answers (fix_requested_for = its rejected_at). Audited
--      (comms.texting_registration_send_again, with the role); a platform alert (texting_registration_send_again) asks
--      the Zella Voice team to resubmit. A request is open while the status is rejected and it names that rejection;
--      a new submission closes it, a later rejection (whatever its time) allows a new one.
--   3. zella_texting_customer_state(p_business): any active member of the business (two step sign in once set up) reads
--      whether it has an active Zella Voice number and whether texting is switched on (sms_live), yes or no only, for
--      the card's "Texts to customers" line (CodeAnt review of #276).
-- Dependencies: sql/zella_texting_registration.sql (built, not applied). Absent: VERSION_MISMATCH, nothing changes.
-- Who can do what after it: owners and admins of the business ask; managers, staff, viewers and other businesses get
--   NOT_ALLOWED. Every member of the business reads the request on its own row, and whether the business has an active
--   number and texting is switched on (never the number). Zella Voice's rights are unchanged.
-- Version guard (DB-3): the new function absent or this file's; texting_registrations is the one that file made.
--   Safe to run twice (DB-2).
-- Verify: tests/texting_send_again/run.sh. Rollback: sql/rollback/zella_texting_registration_send_again_rollback.sql
--   (exact; refused once a request is recorded: roll forward).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- texting_registrations is read when a text is prepared (zella_text_sender): never queue its table lock behind a long
-- transaction (AI-12); a busy table refuses, and the file is run again
set local lock_timeout = '5s';
do $$
begin
  if to_regclass('public.texting_registrations') is null or not exists (
       select 1 from pg_description where objoid = to_regclass('public.texting_registrations') and objsubid = 0 and description like 'Zella Voice: texting registration (10DLC)%') then
    raise exception 'VERSION_MISMATCH: texting_registrations is missing: apply sql/zella_texting_registration.sql first';
  end if;
  if to_regprocedure('public.zella_texting_registration_send_again(uuid,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_texting_registration_send_again(uuid,text)'))) <> '7e8ac93196915b5111c44cde53307693' then
    raise exception 'VERSION_MISMATCH: public.zella_texting_registration_send_again(uuid,text) exists and is not this file''s version';
  end if;
  if to_regprocedure('public.zella_texting_registration_fix_request(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_texting_registration_fix_request(uuid)'))) <> '4877bc71be442c7169dcb9d2396460a1' then
    raise exception 'VERSION_MISMATCH: public.zella_texting_registration_fix_request(uuid) exists and is not this file''s version';
  end if;
  if to_regprocedure('public.zella_texting_rejection_seq_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_texting_rejection_seq_trg()'))) <> 'd7f368860b03a7fc5871f8ce8d296b0d' then
    raise exception 'VERSION_MISMATCH: public.zella_texting_rejection_seq_trg() exists and is not this file''s version';
  end if;
  if to_regprocedure('public.zella_texting_customer_state(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_texting_customer_state(uuid)'))) <> '37b6fef88537929d1905601ebaa5e199' then
    raise exception 'VERSION_MISMATCH: public.zella_texting_customer_state(uuid) exists and is not this file''s version';
  end if;
  -- the functions zella_texting_customer_state calls (applied on production)
  if to_regprocedure('public.zella_is_member(uuid)') is null or to_regprocedure('public.zella_mfa_satisfied()') is null
     or to_regprocedure('public.zella_setting(text,jsonb)') is null or to_regclass('public.business_phone_numbers') is null then
    raise exception 'VERSION_MISMATCH: zella_is_member, zella_mfa_satisfied, zella_setting or business_phone_numbers is missing';
  end if;
  -- members read the table through main's table wide SELECT (sql/zella_texting_registration.sql), or through this file's
  -- column grants once it is applied; anything else is not a state this file was written for
  if not exists (select 1 from pg_class c, aclexplode(c.relacl) a where c.oid = 'public.texting_registrations'::regclass
                   and a.grantee = 'authenticated'::regrole and a.privilege_type = 'SELECT')
     and not exists (select 1 from information_schema.column_privileges where table_schema = 'public' and table_name = 'texting_registrations'
                       and grantee = 'authenticated' and privilege_type = 'SELECT' and column_name = 'status') then
    raise exception 'VERSION_MISMATCH: members'' read of texting_registrations is not main''s table wide SELECT';
  end if;
end $$;

alter table public.texting_registrations add column if not exists fix_requested_at timestamptz;
alter table public.texting_registrations add column if not exists fix_requested_by uuid;
alter table public.texting_registrations add column if not exists fix_note text;
alter table public.texting_registrations add column if not exists fix_requested_for timestamptz;
-- each rejection's own identity (CodeAnt nitpick on #276): rejected_at alone can't tell two rejections apart when they
-- carry the same time (one transaction's now(), or a carrier time entered twice), so a counter goes up on every
-- rejection and a request names the one it answers
alter table public.texting_registrations add column if not exists rejection_seq bigint not null default 0;
alter table public.texting_registrations add column if not exists fix_requested_seq bigint;
do $$ begin
  if not exists (select 1 from pg_constraint where conrelid = 'public.texting_registrations'::regclass and conname = 'texting_registrations_fix_note') then
    alter table public.texting_registrations add constraint texting_registrations_fix_note check (fix_note is null or length(fix_note) <= 300);
  end if;
end $$;
comment on column public.texting_registrations.fix_requested_at is 'When an owner or admin last asked Zella Voice to send the registration again (D-93)';
comment on column public.texting_registrations.fix_requested_by is 'The owner or admin who asked (D-93)';
comment on column public.texting_registrations.fix_requested_for is 'The rejection the request answers (its rejected_at): a request is open only for that same rejection (D-93)';
comment on column public.texting_registrations.rejection_seq is 'Goes up by one on every rejection recorded (a new rejected status, or a new rejection time or reason while rejected): the rejection''s identity (D-93)';
comment on column public.texting_registrations.fix_requested_seq is 'The rejection the request answers (its rejection_seq): a request is open only for that same rejection (D-93)';
comment on column public.texting_registrations.fix_note is 'What the business says it changed, up to 300 characters (D-93)';

-- The owner's or admin's note and who asked are for owners and admins only (owner, 6 Dec 2026: this file adds no new
-- exposure; tenant isolation review of #276). Members keep reading every other column of their own row (main's row
-- policy, unchanged); the two new columns are left out of their SELECT grant. A later migration that adds a column must
-- grant it to authenticated itself when members should read it.
-- The table's grants as they were are kept first (raw relacl and every column's attacl, in zella_migration_values), so
-- the rollback gives them back exactly, every role and privilege in its order (DB-4, NN-10; backend review of #276: a
-- rollback that re-granted a fixed list took service_role's TRUNCATE, REFERENCES and TRIGGER). Kept once: running the
-- file again keeps the first record.
do $$
declare cols text;
begin
  if to_regclass('public.zella_migration_values') is null then
    raise exception 'VERSION_MISMATCH: zella_migration_values is missing (sql/zella_privacy_retention.sql, applied on production)';
  end if;
  insert into public.zella_migration_values (migration, key, value)
  select 'zella_texting_registration_send_again', 'texting_registrations_acl',
         jsonb_build_object('relacl', c.relacl::text,
           'attacl', coalesce((select jsonb_object_agg(a.attname, a.attacl::text) from pg_attribute a
                                where a.attrelid = c.oid and a.attnum > 0 and not a.attisdropped and a.attacl is not null), '{}'::jsonb))
    from pg_class c where c.oid = 'public.texting_registrations'::regclass
  on conflict (migration, key) do nothing;
  select string_agg(quote_ident(column_name::text), ', ' order by ordinal_position) into cols
    from information_schema.columns where table_schema = 'public' and table_name = 'texting_registrations'
     and column_name not in ('fix_note', 'fix_requested_by');
  revoke select on public.texting_registrations from authenticated;   -- also clears earlier column grants
  execute format('grant select (%s) on public.texting_registrations to authenticated', cols);
end $$;

-- every rejection gets its own number, whoever records it and however (the admin function or the server)
create or replace function public.zella_texting_rejection_seq_trg() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.status = 'rejected' and (tg_op = 'INSERT' or old.status is distinct from 'rejected'
                                  or old.rejected_at is distinct from new.rejected_at or old.rejection_reason is distinct from new.rejection_reason) then
    new.rejection_seq := case when tg_op = 'INSERT' then greatest(coalesce(new.rejection_seq, 0), 0) + 1 else coalesce(old.rejection_seq, 0) + 1 end;
  elsif tg_op = 'UPDATE' then
    new.rejection_seq := old.rejection_seq;   -- never set by hand
  end if;
  return new;
end $$;
revoke all on function public.zella_texting_rejection_seq_trg() from public, anon, authenticated;
do $$ begin
  if exists (select 1 from pg_trigger where tgrelid = 'public.texting_registrations'::regclass and tgname = 'zella_texting_rejection_seq'
               and md5(pg_get_triggerdef(oid)) <> md5('CREATE TRIGGER zella_texting_rejection_seq BEFORE INSERT OR UPDATE ON public.texting_registrations FOR EACH ROW EXECUTE FUNCTION zella_texting_rejection_seq_trg()')) then
    raise exception 'VERSION_MISMATCH: the zella_texting_rejection_seq trigger exists and is not this file''s';
  end if;
  if not exists (select 1 from pg_trigger where tgrelid = 'public.texting_registrations'::regclass and tgname = 'zella_texting_rejection_seq') then
    create trigger zella_texting_rejection_seq before insert or update on public.texting_registrations
      for each row execute function public.zella_texting_rejection_seq_trg();
  end if;
end $$;

-- An owner or admin of the business reads its request's note and who asked (the business app shows neither today).
create or replace function public.zella_texting_registration_fix_request(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); r public.texting_registrations;
begin
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not exists (select 1 from public.business_members m where m.business_id = p_business and m.user_id = v_uid
                   and m.status = 'active' and m.role in ('owner', 'admin')) then
    raise exception 'NOT_ALLOWED';
  end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select * into r from public.texting_registrations where business_id = p_business;
  return jsonb_build_object('fix_requested_at', r.fix_requested_at, 'fix_requested_by', r.fix_requested_by, 'fix_note', r.fix_note);
end $$;
revoke all on function public.zella_texting_registration_fix_request(uuid) from public, anon;
grant execute on function public.zella_texting_registration_fix_request(uuid) to authenticated, service_role;

-- What the Texting registration card says about customer texts (CodeAnt review of #276, NN-11): any active member of
-- the business asks whether it has an active Zella Voice number (as zella_text_sender picks one) and whether Zella Voice
-- texting is switched on (the platform switch sms_live, read as zella_prepare_sms reads it). Two yes or no facts, never
-- the number. The card used to read business_phone_numbers itself, where row security (zella_mfa_required) hides the
-- rows from a member who set up two step sign in and signed in without it, so it said "no active number" when there
-- was one; here that person gets MFA_REQUIRED, and the card says it couldn't check.
create or replace function public.zella_texting_customer_state(p_business uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'NOT_SIGNED_IN'; end if;
  if not public.zella_is_member(p_business) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  return jsonb_build_object(
    'has_active_number', exists (select 1 from public.business_phone_numbers b where b.business_id = p_business and b.status = 'active'),
    'texts_live', coalesce(public.zella_setting('sms_live', 'false'::jsonb) = 'true'::jsonb, false));
end $$;
revoke all on function public.zella_texting_customer_state(uuid) from public, anon;
grant execute on function public.zella_texting_customer_state(uuid) to authenticated, service_role;

create or replace function public.zella_texting_registration_send_again(p_business uuid, p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_uid uuid := auth.uid(); v_role text; r public.texting_registrations; v_note text := left(nullif(btrim(coalesce(p_note, '')), ''), 300);
begin
  if v_uid is null then raise exception 'NOT_SIGNED_IN'; end if;
  select m.role into v_role from public.business_members m
   where m.business_id = p_business and m.user_id = v_uid and m.status = 'active' and m.role in ('owner', 'admin')
   order by m.role = 'owner' desc limit 1;
  if v_role is null then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  select * into r from public.texting_registrations where business_id = p_business for update;
  if r.business_id is null or r.status <> 'rejected' then raise exception 'NOT_REJECTED'; end if;
  -- open for the rejection it names, never by comparing times: an admin transaction that started before this request
  -- records its rejection with an older time, and that is still a new rejection (CodeAnt on #276); and by the
  -- rejection's own number, never its time, since two rejections can carry the same time (CodeAnt nitpick on #276)
  if r.fix_requested_at is not null and r.fix_requested_seq is not distinct from r.rejection_seq then
    return jsonb_build_object('status', r.status, 'fix_requested_at', r.fix_requested_at, 'changed', false);
  end if;
  -- the time once the row lock is held (clock_timestamp, not the transaction's start), so a request that waited behind a
  -- rejection is recorded after it and stays open
  update public.texting_registrations set fix_requested_at = clock_timestamp(), fix_requested_by = v_uid, fix_note = v_note,
         fix_requested_for = r.rejected_at, fix_requested_seq = r.rejection_seq
   where business_id = p_business returning * into r;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business, v_uid, 'comms.texting_registration_send_again', 'texting_registration', p_business, null,
          -- whether a note was given, never its words: every member reads this business's audit log, and the note is for
          -- owners and admins only (CodeAnt on #276; zella_texting_registration_fix_request)
          jsonb_build_object('by', v_role, 'note_given', v_note is not null, 'rejected_at', r.rejected_at));
  perform public.zella_platform_alert('texting_registration_send_again', 'A business asked to send its texting registration again',
    'The carriers asked for a change and the business says it is fixed. Check its details, resubmit by hand, then record the submission.',
    'warning', p_business, 'texting_send_again:' || r.rejection_seq, jsonb_build_object('note', v_note));
  return jsonb_build_object('status', r.status, 'fix_requested_at', r.fix_requested_at, 'changed', true);
end $$;
revoke all on function public.zella_texting_registration_send_again(uuid, text) from public, anon;
grant execute on function public.zella_texting_registration_send_again(uuid, text) to authenticated, service_role;
commit;
