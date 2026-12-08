-- Exact rollback of sql/zella_texting_registration_send_again.sql: drops zella_texting_registration_send_again,
-- zella_texting_registration_fix_request and zella_texting_customer_state, gives members main's table wide SELECT back, and drops the
-- fix_requested_at, fix_requested_by, fix_requested_for, fix_requested_seq, rejection_seq and fix_note columns with their
-- check, and the rejection number trigger. The grants come back exactly, each by its own grantor. Refuses (ROLLBACK_BLOCKED) once a business
-- has asked: those columns are the business's record; roll forward instead. Refuses (ROLLBACK_DRIFT) a function it
-- didn't make. Safe to run twice.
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
declare asked boolean := false;
begin
  if to_regclass('public.texting_registrations') is null then return; end if;
  -- no request can be recorded between this check and the column drop: writers wait until this transaction ends
  lock table public.texting_registrations in access exclusive mode;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'texting_registrations' and column_name = 'fix_requested_at') then
    execute 'select exists (select 1 from public.texting_registrations where fix_requested_at is not null)' into asked;
  end if;
  if asked then raise exception 'ROLLBACK_BLOCKED: a business has asked to send its registration again; roll forward instead'; end if;
  if to_regprocedure('public.zella_texting_registration_send_again(uuid,text)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_texting_registration_send_again(uuid,text)'))) <> '7e8ac93196915b5111c44cde53307693' then
    raise exception 'ROLLBACK_DRIFT: public.zella_texting_registration_send_again(uuid,text) is not the version this file made';
  end if;
  if to_regprocedure('public.zella_texting_registration_fix_request(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_texting_registration_fix_request(uuid)'))) <> '4877bc71be442c7169dcb9d2396460a1' then
    raise exception 'ROLLBACK_DRIFT: public.zella_texting_registration_fix_request(uuid) is not the version this file made';
  end if;
  if to_regprocedure('public.zella_texting_rejection_seq_trg()') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_texting_rejection_seq_trg()'))) <> 'd7f368860b03a7fc5871f8ce8d296b0d' then
    raise exception 'ROLLBACK_DRIFT: public.zella_texting_rejection_seq_trg() is not the version this file made';
  end if;
  if exists (select 1 from pg_trigger where tgrelid = 'public.texting_registrations'::regclass and tgname = 'zella_texting_rejection_seq'
               and md5(pg_get_triggerdef(oid)) <> md5('CREATE TRIGGER zella_texting_rejection_seq BEFORE INSERT OR UPDATE ON public.texting_registrations FOR EACH ROW EXECUTE FUNCTION zella_texting_rejection_seq_trg()')) then
    raise exception 'ROLLBACK_DRIFT: the zella_texting_rejection_seq trigger is not the one this file made';
  end if;
  if to_regprocedure('public.zella_texting_customer_state(uuid)') is not null
     and md5(pg_get_functiondef(to_regprocedure('public.zella_texting_customer_state(uuid)'))) <> '37b6fef88537929d1905601ebaa5e199' then
    raise exception 'ROLLBACK_DRIFT: public.zella_texting_customer_state(uuid) is not the version this file made';
  end if;
end $$;
drop trigger if exists zella_texting_rejection_seq on public.texting_registrations;
drop function if exists public.zella_texting_rejection_seq_trg();
drop function if exists public.zella_texting_registration_send_again(uuid, text);
drop function if exists public.zella_texting_registration_fix_request(uuid);
drop function if exists public.zella_texting_customer_state(uuid);
-- members' read back to main's table wide SELECT (a table revoke clears this file's column grants)
-- the table's grants exactly as the file found them (raw relacl and each column's attacl, kept by the file): every role
-- but the owner loses what it holds now, then gets back what it held, in the order it held it, so the ACL reads exactly
-- as before; service_role keeps every privilege it had (backend review of #276, DB-4)
do $$
declare v jsonb; x record; c record; tbl regclass;
begin
  tbl := to_regclass('public.texting_registrations');
  if tbl is null then return; end if;
  if to_regclass('public.zella_migration_values') is not null then
    select value into v from public.zella_migration_values where migration = 'zella_texting_registration_send_again' and key = 'texting_registrations_acl';
  end if;
  if v is null then
    if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'texting_registrations' and column_name = 'fix_requested_at') then
      raise exception 'ROLLBACK_ARCHIVE_MISSING: the grants texting_registrations had before sql/zella_texting_registration_send_again.sql are not recorded';
    end if;
    return;   -- the file isn't applied: nothing to give back
  end if;
  -- each entry is revoked and granted again by its own grantor (SET ROLE to it), so every aclitem comes back exactly,
  -- grantor included, whoever ran the file (CodeAnt nitpick on #276: a grant made by another role came back with this
  -- session's role as its grantor, and the exactness check below then stopped the rollback)
  -- revoked as the owner, with CASCADE: every grant made by another role rests on one of the owner's, so it goes too
  -- (revoking per grantor in any order could reach a grantor that had already lost its grant option)
  for x in select distinct a.grantee from pg_class k, aclexplode(k.relacl) a where k.oid = tbl and a.grantee <> k.relowner and a.grantor = k.relowner loop
    execute format('revoke all on public.texting_registrations from %s cascade', case when x.grantee = 0 then 'public' else quote_ident(x.grantee::regrole::text) end);
  end loop;
  for c in select distinct a.attname, g.grantee from pg_class k, pg_attribute a, aclexplode(a.attacl) g
            where k.oid = tbl and a.attrelid = tbl and a.attnum > 0 and not a.attisdropped and a.attacl is not null and g.grantor = k.relowner loop
    execute format('revoke all (%I) on public.texting_registrations from %s cascade', c.attname, case when c.grantee = 0 then 'public' else quote_ident(c.grantee::regrole::text) end);
  end loop;
  if exists (select 1 from pg_class k, aclexplode(k.relacl) a where k.oid = tbl and a.grantee <> k.relowner) then
    raise exception 'ROLLBACK_DRIFT: texting_registrations holds a grant that rests on no grant of its owner';
  end if;
  for x in select a.grantor, a.grantee, a.privilege_type, a.is_grantable from pg_class k, aclexplode((v ->> 'relacl')::aclitem[]) with ordinality a
            where k.oid = tbl and a.grantee <> k.relowner order by ordinality loop
    execute format('set local role %I', x.grantor::regrole::text);
    execute format('grant %s on public.texting_registrations to %s%s', x.privilege_type,
                   case when x.grantee = 0 then 'public' else quote_ident(x.grantee::regrole::text) end, case when x.is_grantable then ' with grant option' else '' end);
    reset role;
  end loop;
  for c in select e.key as col, a.grantor, a.grantee, a.privilege_type, a.is_grantable from jsonb_each_text(v -> 'attacl') e, aclexplode(e.value::aclitem[]) with ordinality a
            order by e.key, ordinality loop
    execute format('set local role %I', c.grantor::regrole::text);
    execute format('grant %s (%I) on public.texting_registrations to %s%s', c.privilege_type, c.col,
                   case when c.grantee = 0 then 'public' else quote_ident(c.grantee::regrole::text) end, case when c.is_grantable then ' with grant option' else '' end);
    reset role;
  end loop;
  if (select relacl::text from pg_class where oid = tbl) is distinct from (v ->> 'relacl') then
    raise exception 'ROLLBACK_DRIFT: texting_registrations'' grants did not come back exactly';
  end if;
  delete from public.zella_migration_values where migration = 'zella_texting_registration_send_again' and key = 'texting_registrations_acl';
end $$;
alter table if exists public.texting_registrations drop constraint if exists texting_registrations_fix_note;
alter table if exists public.texting_registrations drop column if exists fix_note;
alter table if exists public.texting_registrations drop column if exists fix_requested_by;
alter table if exists public.texting_registrations drop column if exists fix_requested_at;
alter table if exists public.texting_registrations drop column if exists fix_requested_for;
alter table if exists public.texting_registrations drop column if exists fix_requested_seq;
alter table if exists public.texting_registrations drop column if exists rejection_seq;
commit;
