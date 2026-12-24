-- Zella Voice: the CRM's Tasks board (REQ-CRM-13, the board the owner approved on 24 Dec 2026).
-- Rules DB-3 (version guards), NN-1 and TEN-5 (every link stays inside its business), NN-6 (the database decides), PRV-5 (erasure),
-- D-91, D-231 and D-361 (staff work on their own and nobody's tasks), D-363 (a business sees "Zella Voice", never who at Zella Voice).
-- Purpose:
--   1. crm_tasks gets call_id and conversation_id (keys with the business in them, emptied when the call or conversation goes),
--      completed_by (who finished it; empty: an automation) and notes: at most 50 {id, by, by_name, text, at}, written only by
--      zella_task_note. A task the receptionist made from a call is given its call now, and by zella_task_links from here on, so
--      zella_save_call_insight stays as it is. The same trigger empties notes and links when an erasure empties the title.
--   2. zella_task_change(uuid, jsonb): its time, who has it, how urgent. Only what is sent changes, so two people changing different
--      things both keep theirs. A new time gives it a new overdue notice.
--   3. zella_task_note(uuid, text), zella_task_reopen(uuid), zella_task_add(uuid, jsonb): a note, open again, a new task with where it
--      came from. zella_staff_create_task stays for the pages that use it.
--   4. zella_task_story(uuid): how it came about: the call, the customer's last message before it, notes, and what changed.
--   5. zella_complete_task, replaced: also keeps who, and an audit row. zella_ai_text_tool, replaced: one more tool for the AI text
--      reply worker, team_task: a short task for the team from a text it is answering, once per conversation and title, due when the
--      business closes. It works only on a text that worker holds, so it is off whenever AI texting is.
--   Every change writes an audit row with ids, times and levels only: never a title, a note or a name (PRV-7).
-- Errors: NOT_ALLOWED, MFA_REQUIRED, NOT_YOURS, TASK_CLOSED, BAD_INPUT, TOO_MANY, CUSTOMER_ERASED, ALREADY_OPEN; zella_task_add as
-- zella_staff_create_task: ASSIGN_NOT_ALLOWED, EMPTY_TITLE.
-- Replaces (archived in zella_function_archive): zella_complete_task(uuid,boolean), md5 4fc8bea9c483d6c7928823ce9b5ae8ad;
-- zella_ai_text_tool(uuid,uuid,text,text,jsonb), md5 c4a5b624394b61adab3bedd31398f805.
-- Version guard (DB-3): both are those versions, or this file's with their archives; everything new is absent or this file's;
-- otherwise VERSION_MISMATCH and nothing changes. Read committed only, under the zella_schema_change lock, at most 2 seconds for
-- any table. Safe to run twice. Apply after zella_crm_messages, zella_task_title_number and zella_support_identity_hidden, before the
-- web app and before the AI Text Replies workflow file.
-- Verify: tests/task_board/run.sh (isolated database only). Rollback: sql/rollback/zella_task_board_rollback.sql.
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
  ('public.zella_complete_task(uuid,boolean)', '47c2648310777af5260894e87b13c136'),
  ('public.zella_ai_text_tool(uuid,uuid,text,text,jsonb)', '44c1b9db1dab0879b67b6ff8a07b3ace'),
  ('public.zella_task_links()', '43c6ee133be0d6e98b727c7f8a7fd111'),
  ('public.zella_task_person(uuid,uuid,text)', 'f95d090fd1fcc9f7f8f03b7403f63065'),
  ('public.zella_task_mine(uuid)', 'b00c553ff5b6e1f5a91030ca22a68c2f'),
  ('public.zella_task_input_time(jsonb)', 'a59693c0a1ffd07bcae819ae3a7ff19b'),
  ('public.zella_task_input_id(jsonb)', 'c38c8e90edb21372efb56a3ad3f10421'),
  ('public.zella_task_day_end(uuid,timestamptz)', '9f91f2225a8939881392f31069350e1f'),
  ('public.zella_task_change(uuid,jsonb)', 'e5a218120fe213e7ba7f01f12b77cdf9'),
  ('public.zella_task_note(uuid,text)', 'f401189894d08f3fb72d61393bf9ec6f'),
  ('public.zella_task_reopen(uuid)', '8e8fd5e7910f4b1a70e44f2996dce1aa'),
  ('public.zella_task_add(uuid,jsonb)', '1bd5b6f4205b3ed58a949c79e2c476a6'),
  ('public.zella_task_story(uuid)', '46dfbd74344a4d7d995ff5b47a136c39') $$;
create function pg_temp.olds() returns table (sig text, want text) language sql as $$ values
  ('public.zella_complete_task(uuid,boolean)', '4fc8bea9c483d6c7928823ce9b5ae8ad'), ('public.zella_ai_text_tool(uuid,uuid,text,text,jsonb)', 'c4a5b624394b61adab3bedd31398f805') $$;

do $$
declare v_mine integer; v_old integer; v_there integer; v_cols integer; r record;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for r in select * from (values
    ('public.zella_can_edit(uuid)', '15313da361cafa0399f81d2c674a9b6d'), ('public.zella_staff_may_work(uuid,uuid,boolean)', '15e4d3bbdf3d6bb36c2aae951c23f105'),
    ('public.zella_open_ranges(uuid,date,date)', 'de1e8f3aa98839471809f4d793424d15'), ('public.zella_task_title_number()', '5c29be8d069afb2649fbdf4a2b21295b'),
    ('public.zella_audit_person(uuid,uuid)', '9bf5ae9d996c8f2e23c5a788acd2937f')) x(sig, want) loop
    if to_regprocedure(r.sig) is null or md5(pg_get_functiondef(to_regprocedure(r.sig))) <> r.want then
      raise exception 'VERSION_MISMATCH: % is not the version this file relies on', r.sig;
    end if;
  end loop;
  -- its list of member actions grows with other files: it only has to be there
  if to_regprocedure('public.zella_audit_by_zella(text,text,jsonb,text)') is null then raise exception 'VERSION_MISMATCH: zella_audit_by_zella is missing'; end if;
  if not exists (select 1 from pg_attribute where attrelid = 'public.conversations'::regclass and attname = 'spam' and not attisdropped) then
    raise exception 'VERSION_MISMATCH: apply sql/zella_crm_messages.sql first';
  end if;
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want) into v_mine from pg_temp.mine();
  select count(*) filter (where md5(pg_get_functiondef(to_regprocedure(sig))) = want) into v_old from pg_temp.olds();
  select count(*) into v_there from pg_proc where pronamespace = 'public'::regnamespace and proname in ('zella_task_links', 'zella_task_person', 'zella_task_mine',
    'zella_task_day_end', 'zella_task_input_time', 'zella_task_input_id', 'zella_task_change', 'zella_task_note', 'zella_task_add', 'zella_task_reopen', 'zella_task_story');
  select count(*) into v_cols from pg_attribute where attrelid = 'public.crm_tasks'::regclass and attname in ('call_id', 'conversation_id', 'completed_by', 'notes') and not attisdropped;
  if v_old = 2 and v_there = 0 and v_cols = 0 then
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    select 'zella_task_board', sig, pg_get_functiondef(to_regprocedure(sig)), want from pg_temp.olds();
  elsif v_mine = (select count(*) from pg_temp.mine()) and v_there = 11 and v_cols = 4 then
    if (select count(*) from pg_temp.olds() o join public.zella_function_archive z on z.migration = 'zella_task_board' and z.signature = o.sig and z.definition_md5 = o.want) <> 2 then
      raise exception 'VERSION_MISMATCH: an archived original is missing';
    end if;
  else
    raise exception 'VERSION_MISMATCH: a function or column is neither the version this file replaces nor this file''s';
  end if;
end $$;

-- 0. what a task knows
do $$ begin
  if exists (select 1 from pg_attribute where attrelid = 'public.crm_tasks'::regclass and attname = 'notes' and not attisdropped) then return; end if;
  alter table public.crm_tasks add column call_id uuid, add column conversation_id uuid, add column completed_by uuid,
    add column notes jsonb not null default '[]'::jsonb;
  update public.crm_tasks t set call_id = c.id from public.calls c where t.source = 'ai' and c.id = t.entity_id and c.business_id = t.business_id and t.title <> '[removed]';
  alter table public.crm_tasks
    add constraint crm_tasks_notes_check check (jsonb_typeof(notes) = 'array' and jsonb_array_length(notes) <= 50),
    add constraint crm_tasks_call_same_biz foreign key (business_id, call_id) references public.calls (business_id, id) on delete set null (call_id),
    add constraint crm_tasks_conversation_same_biz foreign key (business_id, conversation_id) references public.conversations (business_id, id) on delete set null (conversation_id);
  comment on column public.crm_tasks.call_id is 'The call it came from, in the same business.';
  comment on column public.crm_tasks.conversation_id is 'The conversation it came from, in the same business.';
  comment on column public.crm_tasks.completed_by is 'Who finished or canceled it; empty: an automation did, or it was before this was kept.';
  comment on column public.crm_tasks.notes is 'The team''s notes, oldest first, at most 50: {id, by, by_name, text, at}. Written only by zella_task_note.';
end $$;
create index if not exists crm_tasks_call_idx on public.crm_tasks (business_id, call_id) where call_id is not null;
create index if not exists crm_tasks_conversation_idx on public.crm_tasks (business_id, conversation_id) where conversation_id is not null;

create or replace function public.zella_task_links() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    -- a task the receptionist made from a call (zella_save_call_insight names the call in entity_id)
    if new.source = 'ai' and new.call_id is null and new.entity_id is not null then
      select c.id into new.call_id from public.calls c where c.id = new.entity_id and c.business_id = new.business_id;
    end if;
  elsif new.title = '[removed]' then
    -- the customer was erased (zella_erase_customer): what the team wrote about them and where it came from go too (PRV-5)
    new.notes := '[]'::jsonb; new.call_id := null; new.conversation_id := null;
  end if;
  return new;
end $$;
do $$ begin
  if not exists (select 1 from pg_trigger where tgrelid = 'public.crm_tasks'::regclass and tgname = 'zella_task_links') then
    create trigger zella_task_links before insert or update of title on public.crm_tasks for each row execute function public.zella_task_links();
  end if;
end $$;

-- 1. what the functions below share
-- the name a business sees for who did something: "Zella Voice" by the one rule (zella_audit_by_zella, D-363), else their own
create or replace function public.zella_task_person(p_business_id uuid, p_user uuid, p_action text) returns text
language sql stable security definer set search_path = public as $$
  select case when p_user is null then null
    when public.zella_audit_by_zella(public.zella_audit_person(p_business_id, p_user), p_action, null, null) then 'Zella Voice'
    else (select nullif(btrim(concat_ws(' ', nullif(btrim(p.first_name), ''), nullif(btrim(p.last_name), ''))), '') from public.profiles p where p.id = p_user) end
$$;

-- a task the caller may work on, locked. Whoever comes second waits, then is answered by how the first one left it. An erasure under
-- way holds the row too, so a task is never written to after its customer was erased
create or replace function public.zella_task_mine(p_task_id uuid) returns public.crm_tasks
language plpgsql security definer set search_path = public as $$
declare t public.crm_tasks;
begin
  select * into t from public.crm_tasks where id = p_task_id for update;
  if not found or not public.zella_can_edit(t.business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if not public.zella_staff_may_work(t.business_id, t.assigned_to, true) then raise exception 'NOT_YOURS'; end if;
  if t.customer_id is not null and exists (select 1 from public.audit_logs a where a.entity_type = 'customer' and a.entity_id = t.customer_id
      and a.action = 'customer_erased' and a.business_id = t.business_id) then raise exception 'CUSTOMER_ERASED'; end if;
  return t;
end $$;

-- a time or an id as the app sends it: null is nothing, anything else unreadable is BAD_INPUT. A time names its zone, so the server's
-- own zone never decides
create or replace function public.zella_task_input_time(p jsonb) returns timestamptz
language plpgsql stable set search_path = public as $$
declare v timestamptz;
begin
  if p is null or p = 'null' then return null; end if;
  if jsonb_typeof(p) <> 'string' or p #>> '{}' !~ '^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}(:\d{2}(\.\d{1,6})?)?(Z|[+-]\d{2}(:?\d{2})?)$' then raise exception 'BAD_INPUT'; end if;
  begin v := (p #>> '{}')::timestamptz; exception when others then raise exception 'BAD_INPUT'; end;
  if v not between now() - interval '1 year' and now() + interval '5 years' then raise exception 'BAD_INPUT'; end if;
  return v;
end $$;
create or replace function public.zella_task_input_id(p jsonb) returns uuid
language plpgsql immutable set search_path = public as $$
begin
  if p is null or p = 'null' then return null; end if;
  if jsonb_typeof(p) <> 'string' or p #>> '{}' !~* '^[0-9a-f]{8}-([0-9a-f]{4}-){3}[0-9a-f]{12}$' then raise exception 'BAD_INPUT'; end if;
  return (p #>> '{}')::uuid;
end $$;

-- when the business's working day ends: today's last closing time, else the next open day's; no hours: 5 pm, today or tomorrow. A
-- business that never closes: midnight
create or replace function public.zella_task_day_end(p_business_id uuid, p_at timestamptz) returns timestamptz
language plpgsql stable security definer set search_path = public as $$
declare v_tz text; v_day date; v tstzmultirange; r tstzrange; v_end timestamptz;
begin
  v_tz := coalesce(public.zella_subject_time_zone(p_business_id, null), 'UTC');
  v_day := (p_at at time zone v_tz)::date;
  v := public.zella_open_ranges(p_business_id, v_day - 1, v_day + 14);
  select x into r from unnest(v) x where upper(x) > p_at order by lower(x) limit 1;
  if r is null then
    v_end := (v_day + time '17:00') at time zone v_tz;
    return case when v_end > p_at then v_end else (v_day + 1 + time '17:00') at time zone v_tz end;
  end if;
  if upper(r) - lower(r) > interval '24 hours' then return least(upper(r), (greatest(v_day, (lower(r) at time zone v_tz)::date) + 1)::timestamp at time zone v_tz); end if;
  -- a lunch break isn't the end of the day
  select max(upper(x)) into v_end from unnest(v) x where (lower(x) at time zone v_tz)::date = (lower(r) at time zone v_tz)::date;
  return v_end;
end $$;

-- 2. changing one
create or replace function public.zella_task_change(p_task_id uuid, p_changes jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t public.crm_tasks; n public.crm_tasks; v_old jsonb := '{}'; v_new jsonb := '{}'; k text;
begin
  t := public.zella_task_mine(p_task_id);
  if t.status <> 'open' then raise exception 'TASK_CLOSED'; end if;
  if jsonb_typeof(p_changes) is distinct from 'object' or p_changes = '{}' or p_changes - array['due_at', 'assigned_to', 'priority'] <> '{}' then raise exception 'BAD_INPUT'; end if;
  n := t;
  if p_changes ? 'due_at' then n.due_at := public.zella_task_input_time(p_changes -> 'due_at'); end if;
  if p_changes ? 'assigned_to' then
    n.assigned_to := public.zella_task_input_id(p_changes -> 'assigned_to');
    -- staff never give, take or let go of work (D-91): only an owner, Admin or manager says who has it
    if n.assigned_to is distinct from t.assigned_to and not public.zella_has_role(t.business_id, array['owner', 'admin', 'manager']) then raise exception 'NOT_YOURS'; end if;
    -- someone active who can finish it: a viewer only reads
    if n.assigned_to is not null and n.assigned_to is distinct from t.assigned_to and not exists (select 1 from public.business_members m where m.business_id = t.business_id
        and m.user_id = n.assigned_to and m.status = 'active' and m.role in ('owner', 'admin', 'manager', 'staff')) then raise exception 'BAD_INPUT'; end if;
  end if;
  if p_changes ? 'priority' then
    n.priority := p_changes ->> 'priority';
    if n.priority is null or n.priority not in ('normal', 'high', 'urgent') then raise exception 'BAD_INPUT'; end if;
  end if;
  foreach k in array array['due_at', 'assigned_to', 'priority'] loop
    if to_jsonb(n) -> k is distinct from to_jsonb(t) -> k then
      v_old := v_old || jsonb_build_object(k, to_jsonb(t) -> k); v_new := v_new || jsonb_build_object(k, to_jsonb(n) -> k);
    end if;
  end loop;
  if v_new = '{}' then return to_jsonb(t); end if;
  update public.crm_tasks set due_at = n.due_at, assigned_to = n.assigned_to, priority = n.priority,
         overdue_notified_at = case when v_new ? 'due_at' then null else overdue_notified_at end,
         escalated_at = case when v_new ? 'due_at' then null else escalated_at end
   where id = t.id returning * into n;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (t.business_id, auth.uid(), 'task.changed', 'crm_task', t.id, v_old, v_new);
  return to_jsonb(n);
end $$;

create or replace function public.zella_task_note(p_task_id uuid, p_body text) returns jsonb
language plpgsql security definer set search_path = public as $$
declare t public.crm_tasks; v text := btrim(coalesce(p_body, ''), E' \t\r\n'); v_name text; v_note jsonb;
begin
  t := public.zella_task_mine(p_task_id);
  if length(v) not between 1 and 1000 then raise exception 'BAD_INPUT'; end if;
  if jsonb_array_length(t.notes) >= 50 then raise exception 'TOO_MANY'; end if;
  v_name := public.zella_task_person(t.business_id, auth.uid(), 'task.note_added');
  v_note := jsonb_build_object('id', gen_random_uuid(), 'by', case when v_name is distinct from 'Zella Voice' then auth.uid() end, 'by_name', v_name, 'text', v, 'at', now());
  update public.crm_tasks set notes = notes || jsonb_build_array(v_note) where id = t.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id) values (t.business_id, auth.uid(), 'task.note_added', 'crm_task', t.id);
  return v_note;
end $$;

-- not zella_task_mine: an erased customer's open task holds none of their words and is still closed, or it would stay on the board for good
create or replace function public.zella_complete_task(p_task_id uuid, p_cancel boolean default false) returns boolean
language plpgsql security definer set search_path = public as $$
declare v_b uuid; v_to uuid;
begin
  select business_id, assigned_to into v_b, v_to from public.crm_tasks where id = p_task_id for update;
  if v_b is null or not public.zella_can_edit(v_b) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  /* zella_staff_own_work (D-91, D-231) */ if not public.zella_staff_may_work(v_b, v_to, true) then raise exception 'NOT_YOURS'; end if;
  update public.crm_tasks set status = case when p_cancel then 'cancelled' else 'done' end, completed_at = now(), completed_by = auth.uid() where id = p_task_id and status = 'open';
  if not found then return false; end if;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id)
  values (v_b, auth.uid(), case when p_cancel then 'task.cancelled' else 'task.completed' end, 'crm_task', p_task_id);
  return true;
end $$;

-- false: it was open already
create or replace function public.zella_task_reopen(p_task_id uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare t public.crm_tasks;
begin
  t := public.zella_task_mine(p_task_id);
  if t.status = 'open' then return false; end if;
  begin
    update public.crm_tasks set status = 'open', completed_at = null, completed_by = null where id = t.id;
  exception when unique_violation then raise exception 'ALREADY_OPEN';   -- one open reminder of its kind for each customer (crm_tasks_one_open_idx)
  end;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id) values (t.business_id, auth.uid(), 'task.reopened', 'crm_task', t.id);
  return true;
end $$;

-- 3. a new one
create or replace function public.zella_task_add(p_business_id uuid, p_input jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare v_id uuid; v_title text; v_due timestamptz; v_to uuid; v_cust uuid; v_conv uuid; v_call uuid; v_prio text; c record;
begin
  if not public.zella_can_edit(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  if jsonb_typeof(p_input) is distinct from 'object' or p_input - array['title', 'due_at', 'assigned_to', 'priority', 'customer_id', 'conversation_id', 'call_id'] <> '{}'
     or jsonb_typeof(p_input -> 'title') not in ('string', 'null') then raise exception 'BAD_INPUT'; end if;
  v_title := btrim(regexp_replace(coalesce(p_input ->> 'title', ''), '\s+', ' ', 'g'));
  if v_title = '' then raise exception 'EMPTY_TITLE'; end if;
  v_prio := coalesce(p_input ->> 'priority', 'normal');
  if length(v_title) > 200 or v_prio not in ('normal', 'high', 'urgent') then raise exception 'BAD_INPUT'; end if;
  v_due := public.zella_task_input_time(p_input -> 'due_at'); v_to := public.zella_task_input_id(p_input -> 'assigned_to');
  v_cust := public.zella_task_input_id(p_input -> 'customer_id'); v_conv := public.zella_task_input_id(p_input -> 'conversation_id'); v_call := public.zella_task_input_id(p_input -> 'call_id');
  if not public.zella_staff_may_work(p_business_id, v_to, true) then raise exception 'ASSIGN_NOT_ALLOWED'; end if;
  if v_to is not null and not exists (select 1 from public.business_members m where m.business_id = p_business_id and m.user_id = v_to and m.status = 'active'
      and m.role in ('owner', 'admin', 'manager', 'staff')) then raise exception 'BAD_INPUT'; end if;
  if v_cust is not null and not exists (select 1 from public.customers x where x.id = v_cust and x.business_id = p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  -- what it came from says who it is about, so an erasure finds it; two different customers is a mistake
  for c in select v_conv as id, (select x.customer_id from public.conversations x where x.id = v_conv and x.business_id = p_business_id) as customer_id,
                  exists (select 1 from public.conversations x where x.id = v_conv and x.business_id = p_business_id) as there
           union all
           select v_call, (select x.customer_id from public.calls x where x.id = v_call and x.business_id = p_business_id),
                  exists (select 1 from public.calls x where x.id = v_call and x.business_id = p_business_id) loop
    continue when c.id is null;
    if not c.there then raise exception 'NOT_ALLOWED'; end if;
    if v_cust <> c.customer_id then raise exception 'BAD_INPUT'; end if;
    v_cust := coalesce(v_cust, c.customer_id);
  end loop;
  insert into public.crm_tasks (business_id, customer_id, kind, title, priority, due_at, assigned_to, source, conversation_id, call_id)
  values (p_business_id, v_cust, 'follow_up', v_title, v_prio, v_due, v_to, 'staff', v_conv, v_call) returning id into v_id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id) values (p_business_id, auth.uid(), 'task.added', 'crm_task', v_id);
  return v_id;
end $$;

-- 4. how it came about
create or replace function public.zella_task_story(p_task_id uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare t public.crm_tasks; v_done text;
begin
  select * into t from public.crm_tasks where id = p_task_id;
  if not found or not public.zella_is_member(t.business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  v_done := public.zella_task_person(t.business_id, t.completed_by, 'task.completed');
  return jsonb_build_object(
    -- calls_view decides who sees a call at all
    'call', (select jsonb_build_object('id', c.id, 'at', coalesce(c.started_at, c.created_at), 'seconds', c.duration_seconds, 'summary', nullif(btrim(c.summary), ''))
               from public.calls_view c where c.id = t.call_id and c.business_id = t.business_id),
    'message', (select jsonb_build_object('conversation_id', m.conversation_id, 'channel', c.channel, 'text', left(m.content, 1000), 'at', m.created_at)
                  from public.conversation_messages m join public.conversations c on c.id = m.conversation_id
                 where m.conversation_id = t.conversation_id and c.business_id = t.business_id and m.sender_type = 'customer' and nullif(btrim(m.content), '') is not null
                   and m.created_at <= t.created_at order by m.created_at desc, m.id desc limit 1),
    'notes', t.notes, 'created_at', t.created_at, 'completed_at', t.completed_at,
    'completed_by', case when v_done is distinct from 'Zella Voice' then t.completed_by end, 'completed_by_name', v_done,
    'changes', coalesce((select jsonb_agg(jsonb_build_object('what', x.what, 'by_name', public.zella_task_person(t.business_id, x.user_id, x.action), 'at', x.created_at) order by x.created_at desc, x.id, x.what)
      from (select a.id, a.user_id, a.action, a.created_at, w.what from public.audit_logs a
              cross join lateral (select jsonb_object_keys(a.new_data) as what where a.action = 'task.changed'
                                  union all select substr(a.action, 6) where a.action in ('task.added', 'task.completed', 'task.cancelled', 'task.reopened')) w
             where a.entity_type = 'crm_task' and a.entity_id = t.id and a.business_id = t.business_id
             order by a.created_at desc, a.id, w.what limit 20) x), '[]'::jsonb));
end $$;

-- 5. a task from a text the receptionist is answering
create or replace function public.zella_ai_text_tool(p_item_id uuid, p_claim_token uuid, p_tool text, p_action text, p_args jsonb)
returns jsonb language plpgsql security definer set search_path = public as $$
declare r public.ai_text_replies; s public.business_ai_texting; v_from text; v_args jsonb; v_res jsonb; v_title text; v_ours boolean;
begin
  if auth.uid() is not null then raise exception 'NOT_ALLOWED'; end if;
  select * into r from public.ai_text_replies where id = p_item_id for update;
  if not found or r.status <> 'claimed' or r.claim_token is distinct from p_claim_token or r.claim_expires_at < now() then
    raise exception 'CLAIM_INVALID';
  end if;
  if not ((p_tool = 'booking' and p_action in ('availability', 'book')) or (p_tool = 'manage_booking' and p_action in ('find', 'reschedule', 'cancel'))
          or (p_tool = 'team_task' and p_action = 'add')) then
    raise exception 'BAD_TOOL';
  end if;
  select * into s from public.business_ai_texting where business_id = r.business_id;
  if p_action in ('book', 'reschedule', 'cancel') and not coalesce(s.bookings_by_text, false) then
    v_res := jsonb_build_object('ok', false, 'status', 'not_allowed',
      'say', 'This business handles booking changes by text through its team. Say the team will follow up, then hand the conversation to the team.');
  elsif p_tool = 'team_task' then
    -- the AI's words only: one line, no phone number and no link (the overdue notices carry the title). A number is in the conversation
    v_title := case when jsonb_typeof(p_args -> 'title') = 'string' then p_args ->> 'title' end;
    v_title := regexp_replace(coalesce(v_title, ''), '(https?://|www\.)\S*', '', 'gi');
    v_title := regexp_replace(v_title, '(?<![0-9+])(?:\+[0-9](?:[\s\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff().-]*[0-9]){7,14}|(?:1[\s\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff.-]*)?(?:\([0-9]{3}\)|[0-9]{3})[\s\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff.-]*[0-9]{3}[\s\u00a0\u1680\u2000-\u200a\u2028\u2029\u202f\u205f\u3000\ufeff.-]*[0-9]{4})(?![0-9])', '', 'g');
    v_title := btrim(left(btrim(regexp_replace(v_title, '\s+', ' ', 'g')), 100));
    -- the conversation is locked, so the same request twice at once makes one task; a person who took over meanwhile has it
    select c.ai_handled and c.spam is null into v_ours from public.conversations c where c.id = r.conversation_id and c.business_id = r.business_id for update;
    if length(v_title) < 3 then
      v_res := jsonb_build_object('ok', false, 'status', 'no_title', 'say', 'Nothing was noted for the team. Hand the conversation to the team.');
    elsif not coalesce(v_ours, false) then
      v_res := jsonb_build_object('ok', false, 'status', 'team_has_it', 'say', 'The team is answering this conversation. Hand it to the team.');
    else
      if exists (select 1 from public.crm_tasks t where t.business_id = r.business_id and t.conversation_id = r.conversation_id and t.status = 'open' and lower(t.title) = lower(v_title)) then
        v_res := jsonb_build_object('ok', true, 'status', 'already_noted');
      else
        insert into public.crm_tasks (business_id, customer_id, kind, title, due_at, source, conversation_id)
        values (r.business_id, r.customer_id, 'follow_up', v_title, public.zella_task_day_end(r.business_id, now()), 'ai', r.conversation_id);
        v_res := jsonb_build_object('ok', true, 'status', 'noted');
      end if;
      v_res := v_res || jsonb_build_object('say', 'Tell the customer only: I''ll pass that on. Promise no time, no result and no call back.');
    end if;
  else
    -- TEN-4: the number comes from the inbound text the provider verified, never from the AI's arguments
    select m.from_number into v_from from public.sms_messages m where m.id = r.inbound_sms_id and m.business_id = r.business_id;
    v_args := (case when jsonb_typeof(p_args) = 'object' then p_args else '{}'::jsonb end) - 'phone' - 'caller_number';
    if p_tool = 'booking' then
      v_res := public.zella_ai_booking(null, r.business_id, p_action, v_args || jsonb_build_object('phone', v_from));
    else
      v_res := public.zella_ai_manage_booking(null, r.business_id, p_action, v_args || jsonb_build_object('caller_number', v_from));
    end if;
  end if;
  update public.ai_text_replies set tool_log = tool_log || jsonb_build_array(jsonb_build_object(
           'tool', p_tool, 'action', p_action, 'ok', coalesce((v_res ->> 'ok')::boolean, false), 'status', v_res ->> 'status', 'at', now())),
         updated_at = now()
   where id = r.id;
  return v_res;
end $$;

revoke all on function public.zella_task_links(), public.zella_task_person(uuid, uuid, text), public.zella_task_mine(uuid), public.zella_task_day_end(uuid, timestamptz),
  public.zella_task_input_time(jsonb), public.zella_task_input_id(jsonb) from public, anon, authenticated, service_role;
revoke all on function public.zella_task_change(uuid, jsonb), public.zella_task_note(uuid, text), public.zella_task_add(uuid, jsonb), public.zella_task_reopen(uuid),
  public.zella_task_story(uuid) from public, anon, service_role;
grant execute on function public.zella_task_change(uuid, jsonb), public.zella_task_note(uuid, text), public.zella_task_add(uuid, jsonb), public.zella_task_reopen(uuid),
  public.zella_task_story(uuid) to authenticated;

do $$ declare r record; begin
  for r in select * from pg_temp.mine() loop
    if md5(pg_get_functiondef(to_regprocedure(r.sig))) is distinct from r.want then raise exception 'VERSION_MISMATCH: % is not this file''s version (%)', r.sig, md5(pg_get_functiondef(to_regprocedure(r.sig))); end if;
  end loop;
end $$;
commit;
