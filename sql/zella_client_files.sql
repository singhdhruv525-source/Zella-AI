-- Zella Voice: files and photos on a person (REQ-CRM-07, the Clients page the owner approved on 24 Dec 2026).
-- Rules DB-3 (version guards), NN-1 and TEN-5 (every link stays inside its business), NN-6, PRV-5 (erasure), PRV-7.
-- Purpose: until now a file belonged to a record (a client card, a vehicle). It may now belong to a person instead, never both, and goes
-- through the same path: reserved, uploaded to the private bucket record-files, checked for what it really is by the record-files function,
-- shown only once that says yes, opened by links that end.
--   1. crm_record_files gets customer_id; record_id may be empty; exactly one of them is set.
--   2. zella_begin_client_file, new: zella_begin_record_file's checks (kinds, 10 MB, 50 files, private in sensitive industries) for a person.
--   3. Replaced (each kept in zella_function_archive): zella_can_see_record_file (a private file of a person: an owner, admin or manager, the
--      staff member who looks after them, and whoever added it), zella_record_file_checked and zella_remove_record_file (a person has no record
--      history, so the audit trail is told, without the file's name), zella_client_files (their own files too).
--   A merge moves the files with everything else that has customer_id; an erasure removes them as it does a record's (zella_client_files_erased), and
--   the clean up deletes what is stored; a deleted customer or business takes them along.
-- Order: after zella_clients. Verify: tests/clients_page/run.sh (isolated database only). Rollback: sql/rollback/zella_client_files_rollback.sql.
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
set local client_min_messages = warning;

create function pg_temp.mine() returns table (sig text, want text) language sql as $$ values
/*mine*/
  ('public.zella_can_see_record_file(public.crm_record_files)', 'd6433b428d0f8ff7fd8c6873f0484401'),
  ('public.zella_record_file_checked(uuid,boolean,text,text,bigint)', 'f89eb6b24d0a25bcb63c137203cd2ede'),
  ('public.zella_remove_record_file(uuid)', '80d6453c136079411d90ddc75abe45d7'),
  ('public.zella_client_files(uuid,uuid)', '8da6611d28f75223cab1c74ef3e251ca'),
  ('public.zella_client_files_erased()', '0e5aa8d02465abe1daac5bbad174ed45'),
  ('public.zella_begin_client_file(uuid,text,text,bigint,text,boolean)', '18284bb8fd06eb324dd42ce71c2527f7')
/*end*/ $$;
create function pg_temp.olds() returns table (sig text, want text) language sql as $$ values
/*olds*/
  ('public.zella_can_see_record_file(public.crm_record_files)', '6599c0f4e24fa8c5cc51c3722a34ab25'),
  ('public.zella_record_file_checked(uuid,boolean,text,text,bigint)', 'd536f9df58549f19867dcc6cd0c4f055'),
  ('public.zella_remove_record_file(uuid)', 'e5c6d07d85fea9989fb7f3d168969ef7'),
  ('public.zella_client_files(uuid,uuid)', '04127732408a7d7eafbfd70e9eef614c')
/*end*/ $$;

do $$
declare v_mine integer; v_old integer; v_there integer; v_column boolean; r record;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for r in select * from (values
/*deps*/
  ('public.zella_clients_gate(uuid)', 'a0ea02c09ed13b8c40edc66458d78310'),
  ('public.zella_client_one(uuid,uuid)', '9fcdda4a8d6742522a89a0fcb0f7c335'),
  ('public.zella_can_read_record_secrets(uuid)', '0dbfee636e333ffc00409e99bbd17038'),
  ('public.zella_finish_record_file(uuid)', 'aebd06f69c21e87345ff57da193c56e0'),
  ('public.zella_record_file_storage_ok(text,text)', '70e99a323abfc7bebcac288a7a9f7431'),
  ('public.zella_sensitive_industry(uuid)', 'be26e6cd036052ebd206de5573fed180'),
  ('public.zella_erased_customer_link_guard()', '7785935bceb1a106b93a402a9d4a4f26')
/*end*/) x(sig, want) loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then
      raise exception 'VERSION_MISMATCH: % is not the version this file relies on', r.sig;
    end if;
  end loop;
  select exists (select 1 from pg_attribute where attrelid = 'public.crm_record_files'::regclass and attname = 'customer_id' and not attisdropped) into v_column;
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want) into v_mine from pg_temp.mine();
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want) into v_old from pg_temp.olds();
  select count(*) into v_there from pg_temp.mine() m where to_regprocedure(m.sig) is not null and not exists (select 1 from pg_temp.olds() o where o.sig = m.sig);
  if v_old = 4 and v_there = 0 and not v_column then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    select 'zella_client_files', sig, pg_get_functiondef(to_regprocedure(sig)), want from pg_temp.olds();
  elsif v_mine = (select count(*) from pg_temp.mine()) and v_column then
    if (select count(*) from pg_temp.olds() o join public.zella_function_archive z on z.migration = 'zella_client_files' and z.signature = o.sig and z.definition_md5 = o.want) <> 4 then
      raise exception 'VERSION_MISMATCH: an archived original is missing';
    end if;
  else
    raise exception 'VERSION_MISMATCH: a function or column is neither the version this file replaces nor this file''s';
  end if;
end $$;

-- 1. whose file it is
do $$ begin
  if exists (select 1 from pg_attribute where attrelid = 'public.crm_record_files'::regclass and attname = 'customer_id' and not attisdropped) then return; end if;
  alter table public.crm_record_files add column customer_id uuid, alter column record_id drop not null,
    add constraint crm_record_files_one_owner check (num_nonnulls(record_id, customer_id) = 1),
    add constraint crm_record_files_customer_same_biz foreign key (business_id, customer_id) references public.customers (business_id, id) on delete cascade;
  comment on column public.crm_record_files.customer_id is 'The person the file is about, when it belongs to no record. Exactly one of record_id and customer_id is set.';
end $$;
create index if not exists crm_record_files_customer_idx on public.crm_record_files (business_id, customer_id, created_at desc) where customer_id is not null;
create or replace trigger zella_erased_customer_link_guard before insert or update of customer_id on public.crm_record_files for each row execute function public.zella_erased_customer_link_guard();

-- an erasure's own audit row (only zella_erase_customer writes it, last) removes their files as it does a record's
create or replace function public.zella_client_files_erased() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  update public.crm_record_files set file_name = '[removed]', caption = null, status = 'removed', removed_at = coalesce(removed_at, now()), removed_by = coalesce(removed_by, auth.uid())
   where business_id = new.business_id and customer_id = new.entity_id;
  return null;
end $$;
create or replace trigger zella_client_files_erased after insert on public.audit_logs for each row
  when (new.action = 'customer_erased' and new.entity_type = 'customer') execute function public.zella_client_files_erased();

-- 2. who may see it
create or replace function public.zella_can_see_record_file(p_file public.crm_record_files) returns boolean
language sql stable security definer set search_path = public as $$
  select p_file.status not in ('removed', 'rejected') and public.zella_is_member(p_file.business_id)
     and (not p_file.private
          or case when p_file.record_id is not null then public.zella_can_read_record_secrets(p_file.record_id)
                  else public.zella_has_role(p_file.business_id, array['owner', 'admin', 'manager'])
                    or (public.zella_has_role(p_file.business_id, array['staff']) and (p_file.uploaded_by = auth.uid()
                        or exists (select 1 from public.customers c where c.id = p_file.customer_id and c.business_id = p_file.business_id and c.assigned_to = auth.uid()))) end)
     and (p_file.status = 'ready' or p_file.uploaded_by = auth.uid());
$$;

-- 3. adding one: zella_begin_record_file, for a person
create or replace function public.zella_begin_client_file(p_customer_id uuid, p_file_name text, p_mime_type text, p_size_bytes bigint, p_caption text default null, p_private boolean default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare c record; v_id uuid := gen_random_uuid(); v_path text; v_private boolean;
begin
  -- held, so two people adding at once can't pass the limit together, and an erasure under way comes first
  select x.id, x.business_id, x.status into c from public.customers x where x.id = p_customer_id for no key update;
  if not found or not public.zella_can_edit(c.business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if c.status = 'archived' then raise exception 'NOT_VALID'; end if;
  if p_mime_type is null or p_mime_type not in ('image/jpeg', 'image/png', 'image/webp', 'image/heic', 'application/pdf') then raise exception 'BAD_FILE_TYPE'; end if;
  if p_size_bytes is null or p_size_bytes <= 0 or p_size_bytes > 10485760 then raise exception 'FILE_TOO_BIG'; end if;
  if (select count(*) from public.crm_record_files where business_id = c.business_id and customer_id = c.id and status not in ('removed', 'rejected')) >= 50 then raise exception 'TOO_MANY_FILES'; end if;
  -- reservations nobody finished within a day are let go
  delete from public.crm_record_files where business_id = c.business_id and customer_id = c.id and status = 'pending' and created_at < now() - interval '1 day';
  v_private := public.zella_sensitive_industry(c.business_id) or coalesce(p_private, false);
  v_path := c.business_id || '/' || c.id || '/' || v_id || case p_mime_type when 'image/jpeg' then '.jpg' when 'image/png' then '.png' when 'image/webp' then '.webp' when 'image/heic' then '.heic' else '.pdf' end;
  insert into public.crm_record_files (id, business_id, customer_id, path, file_name, mime_type, size_bytes, kind, caption, private, uploaded_by)
  values (v_id, c.business_id, c.id, v_path, left(coalesce(nullif(trim(p_file_name), ''), 'file'), 200), p_mime_type, p_size_bytes,
          case when p_mime_type like 'image/%' then 'photo' else 'document' end, left(nullif(trim(coalesce(p_caption, '')), ''), 300), v_private, auth.uid());
  return jsonb_build_object('id', v_id, 'path', v_path, 'bucket', 'record-files', 'private', v_private);
end $$;

-- 4. what the check found, and removing one. A record's history is written as before; a person's file goes to the audit trail, ids only
create or replace function public.zella_record_file_checked(p_file_id uuid, p_ok boolean, p_reason text, p_sha256 text, p_size bigint) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f public.crm_record_files;
begin
  select * into f from public.crm_record_files where id = p_file_id for update;
  if not found then raise exception 'NOT_FOUND'; end if;
  if f.status <> 'checking' then return jsonb_build_object('id', f.id, 'status', f.status); end if;
  if p_ok then
    update public.crm_record_files set status = 'ready', checked_at = now(), sha256 = left(p_sha256, 64), check_result = 'ok',
           size_bytes = coalesce(p_size, size_bytes) where id = f.id;
  else
    update public.crm_record_files set status = 'rejected', checked_at = now(), sha256 = left(p_sha256, 64), check_result = left(coalesce(p_reason, 'refused'), 200),
           removed_at = now() where id = f.id;
  end if;
  if f.record_id is not null then
    insert into public.crm_record_events (business_id, record_id, kind, detail, actor)
    -- a private file's name can itself be private ("gate code 1234.jpg"): the history, which every member reads, doesn't show it
    values (f.business_id, f.record_id, case when p_ok then 'file_added' else 'file_rejected' end,
            case when f.private then 'A private file' else f.file_name end || case when p_ok then '' else ': ' || left(coalesce(p_reason, 'refused'), 120) end, f.uploaded_by);
  elsif p_ok then
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
    values (f.business_id, f.uploaded_by, 'customer.file_added', 'customer_file', f.id, jsonb_build_object('customer_id', f.customer_id));
  end if;
  return jsonb_build_object('id', f.id, 'status', case when p_ok then 'ready' else 'rejected' end);
end $$;

create or replace function public.zella_remove_record_file(p_file_id uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare f public.crm_record_files;
begin
  select * into f from public.crm_record_files where id = p_file_id for update;
  if not found or not (public.zella_has_role(f.business_id, array['owner', 'admin', 'manager'])
                       or (f.uploaded_by = auth.uid() and f.created_at > now() - interval '1 day' and public.zella_can_edit(f.business_id))) then
    raise exception 'NOT_ALLOWED';
  end if;
  if f.status = 'removed' then return jsonb_build_object('id', f.id, 'path', f.path, 'status', 'removed'); end if;
  update public.crm_record_files set status = 'removed', removed_at = now(), removed_by = auth.uid() where id = f.id;
  if f.status = 'ready' and f.record_id is not null then
    insert into public.crm_record_events (business_id, record_id, kind, detail, actor)
    values (f.business_id, f.record_id, 'file_removed', case when f.private then 'A private file' else f.file_name end, auth.uid());
  elsif f.status = 'ready' then
    insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, new_data)
    values (f.business_id, auth.uid(), 'customer.file_removed', 'customer_file', f.id, jsonb_build_object('customer_id', f.customer_id));
  end if;
  return jsonb_build_object('id', f.id, 'path', f.path, 'status', 'removed');
end $$;

-- 5. their own files, then those on their records
create or replace function public.zella_client_files(p_business_id uuid, p_customer_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  perform public.zella_clients_gate(p_business_id); perform public.zella_client_one(p_business_id, p_customer_id);
  return coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'path', f.path, 'file_name', f.file_name, 'mime_type', f.mime_type, 'kind', f.kind, 'caption', f.caption, 'private', f.private,
             'created_at', f.created_at, 'uploaded_by', f.uploaded_by, 'record', case when r.id is not null then jsonb_build_object('id', r.id, 'title', r.title, 'type_key', r.type_key) end) order by f.created_at desc, f.id)
    from (select x.id from public.crm_record_files x where x.business_id = p_business_id and x.customer_id = p_customer_id
          union all
          select x.id from public.crm_records c join public.crm_record_files x on x.record_id = c.id and x.business_id = c.business_id
           where c.business_id = p_business_id and c.customer_id = p_customer_id and c.archived_at is null) i
    join public.crm_record_files f on f.id = i.id left join public.crm_records r on r.id = f.record_id
   where f.status = 'ready' and public.zella_can_see_record_file(f)), '[]');
end $$;

-- 7. Execute rights (SEC-6, SEC-7), and the result is exactly this file's. The replaced ones keep theirs
do $$ declare r record; begin
  revoke all on function public.zella_client_files_erased(), public.zella_begin_client_file(uuid, text, text, bigint, text, boolean) from public, anon, authenticated, service_role;
  grant execute on function public.zella_client_files_erased(), public.zella_begin_client_file(uuid, text, text, bigint, text, boolean) to service_role;
  grant execute on function public.zella_begin_client_file(uuid, text, text, bigint, text, boolean) to authenticated;
  for r in select * from pg_temp.mine() loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.want then raise exception 'VERSION_MISMATCH: % is not this file''s version (%)', r.sig, md5(pg_get_functiondef(to_regprocedure(r.sig))); end if;
  end loop;
end $$;
commit;
