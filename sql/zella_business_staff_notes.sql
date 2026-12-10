-- Zella Voice: private staff notes about a business (admin dashboard review, 29 Nov 2026, business page step 2).
-- Zella Voice staff keep short notes on a business's page ("owner prefers email", "waiting on their new number").
-- The business never sees them.
--   1. A server only table, business_staff_notes (row security on, no policies, no grants to signed in people): only
--      the three functions below read and write it.
--   2. zella_admin_business_notes(business, limit): the newest notes first, with who wrote each and whether the caller
--      may remove it. Needs businesses.view.
--   3. zella_admin_business_note_add(business, body): 1 to 2000 characters. Needs businesses.manage. Audited as
--      business.note_added with the note's id and length only (never its text, so the audit log never holds it).
--   Audit rows for notes carry the business inside new_data, not in audit_logs.business_id: a business's members may
--   read audit rows with their business_id (policy "business members can view audit logs"), and the business must not
--   learn that a note exists or why one was removed.
--   4. zella_admin_business_note_remove(note, reason): the note's author, or a Zella Voice owner or super admin, with a
--      reason. Needs businesses.manage. The note is kept and marked removed (removed notes aren't listed). Audited as
--      business.note_removed with the reason.
-- Each function checks the caller's admin role and permission itself (zella_admin_require), so the browser calls them
-- directly. Safe to re-run after zella_business_export.sql.
-- What an export never contains: the exclusions in zella_business_export.sql, plus business_staff_notes.
-- Rollback: sql/rollback/zella_business_staff_notes_rollback.sql (drops the admin functions and restores the exporter
-- exactly; the notes stay out of exports because their business_id column is renamed, so the exporter can't find them).
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare
  v_export regprocedure := to_regprocedure('public.zella_export_tables()');
begin
  if to_regclass('public.businesses') is null then raise exception 'VERSION_MISMATCH: businesses is missing'; end if;
  if to_regprocedure('public.zella_admin_require(text)') is null or to_regprocedure('public.zella_admin_audit(text,text,uuid,uuid,jsonb,jsonb)') is null
     or to_regprocedure('public.zella_admin_role()') is null then
    raise exception 'VERSION_MISMATCH: needs zella_admin_ops.sql and zella_settings_system.sql';
  end if;
  if to_regclass('public.business_staff_notes') is not null and not exists (
       select 1 from information_schema.columns where table_schema = 'public' and table_name = 'business_staff_notes' and column_name = 'removed_reason') then
    raise exception 'VERSION_MISMATCH: a different business_staff_notes table already exists';
  end if;
  if v_export is null or md5(pg_get_functiondef(v_export)) not in (
      'aba79deaddde7257e17b778805caa099', -- zella_business_export.sql
      '691dbf2a9de58f442eaad6e7c5a7c3b6'  -- this file, on reapply
  ) then
    raise exception 'VERSION_MISMATCH: zella_export_tables() must match zella_business_export.sql or this file';
  end if;
  if md5(pg_get_functiondef(v_export)) = 'aba79deaddde7257e17b778805caa099' then
    execute replace(pg_get_functiondef(v_export), '''business_export_jobs'')', '''business_export_jobs'', ''business_staff_notes'')');
    if md5(pg_get_functiondef(v_export)) <> '691dbf2a9de58f442eaad6e7c5a7c3b6' then
      raise exception 'PATCH_FAILED: zella_export_tables() did not get the staff notes exclusion';
    end if;
  end if;
  -- Rollback archives the foreign key under a name the original exporter does not discover.
  if exists (select 1 from information_schema.columns where table_schema = 'public'
      and table_name = 'business_staff_notes' and column_name = 'archived_business_id') then
    alter table public.business_staff_notes rename column archived_business_id to business_id;
  end if;
end $$;

create table if not exists public.business_staff_notes (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses(id) on delete cascade,
  author_id uuid,
  body text not null check (length(btrim(body)) between 1 and 2000),
  created_at timestamptz not null default now(),
  removed_at timestamptz,
  removed_by uuid,
  removed_reason text check (removed_reason is null or length(removed_reason) <= 300)
);
create index if not exists business_staff_notes_business_idx on public.business_staff_notes (business_id, created_at desc) where removed_at is null;
alter table public.business_staff_notes enable row level security;
revoke all on table public.business_staff_notes from public, anon, authenticated;
grant all on table public.business_staff_notes to service_role;

-- The newest notes on one business (at most 100), with each author's email and whether the caller may remove it.
create or replace function public.zella_admin_business_notes(p_business_id uuid, p_limit integer default 50) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_me uuid := public.zella_admin_require('businesses.view');
  v_all boolean := public.zella_admin_role() in ('zella_owner', 'super_admin');
  v_manage boolean := public.zella_admin_can('businesses.manage');
begin
  if p_business_id is null or not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  return jsonb_build_object(
    'canAdd', v_manage,
    'total', (select count(*) from public.business_staff_notes where business_id = p_business_id and removed_at is null),
    'rows', coalesce((
      select jsonb_agg(jsonb_build_object('id', n.id, 'body', n.body, 'created_at', n.created_at, 'author_email', u.email,
               'mine', n.author_id = v_me, 'canRemove', v_manage and (n.author_id = v_me or v_all)) order by n.created_at desc, n.id)
        from (select * from public.business_staff_notes
               where business_id = p_business_id and removed_at is null
               order by created_at desc, id limit greatest(1, least(coalesce(p_limit, 50), 100))) n
        left join auth.users u on u.id = n.author_id), '[]'::jsonb));
end $$;

create or replace function public.zella_admin_business_note_add(p_business_id uuid, p_body text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.zella_admin_require('businesses.manage');
  v_body text := btrim(coalesce(p_body, ''));
  v_note public.business_staff_notes;
begin
  if p_business_id is null or not exists (select 1 from public.businesses where id = p_business_id) then raise exception 'NOT_FOUND'; end if;
  if length(v_body) < 1 then raise exception 'NOTE_EMPTY'; end if;
  if length(v_body) > 2000 then raise exception 'NOTE_TOO_LONG'; end if;
  insert into public.business_staff_notes (business_id, author_id, body) values (p_business_id, v_me, v_body) returning * into v_note;
  perform public.zella_admin_audit('business.note_added', 'business_staff_note', v_note.id, null, null,
    jsonb_build_object('business_id', p_business_id, 'note_id', v_note.id, 'length', length(v_body)));
  return jsonb_build_object('id', v_note.id, 'body', v_note.body, 'created_at', v_note.created_at,
    'author_email', (select email from auth.users where id = v_me), 'mine', true, 'canRemove', true);
end $$;

create or replace function public.zella_admin_business_note_remove(p_note_id uuid, p_reason text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_me uuid := public.zella_admin_require('businesses.manage');
  v_reason text := btrim(coalesce(p_reason, ''));
  v_note public.business_staff_notes;
begin
  if length(v_reason) < 3 then raise exception 'REASON_REQUIRED'; end if;
  select * into v_note from public.business_staff_notes where id = p_note_id for update;
  if not found or v_note.removed_at is not null then raise exception 'NOT_FOUND'; end if;
  if v_note.author_id is distinct from v_me and public.zella_admin_role() not in ('zella_owner', 'super_admin') then
    raise exception 'NOT_YOUR_NOTE';
  end if;
  update public.business_staff_notes set removed_at = now(), removed_by = v_me, removed_reason = left(v_reason, 300) where id = p_note_id;
  perform public.zella_admin_audit('business.note_removed', 'business_staff_note', p_note_id, null,
    jsonb_build_object('business_id', v_note.business_id, 'note_id', p_note_id, 'author_id', v_note.author_id),
    jsonb_build_object('business_id', v_note.business_id, 'reason', left(v_reason, 300)));
  return jsonb_build_object('id', p_note_id, 'removed', true);
end $$;

revoke all on function public.zella_admin_business_notes(uuid, integer), public.zella_admin_business_note_add(uuid, text),
  public.zella_admin_business_note_remove(uuid, text) from public, anon;
grant execute on function public.zella_admin_business_notes(uuid, integer), public.zella_admin_business_note_add(uuid, text),
  public.zella_admin_business_note_remove(uuid, text) to authenticated, service_role;

commit;
