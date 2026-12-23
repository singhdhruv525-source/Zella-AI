-- Zella Voice: invite a staff member from the admin business page (#169 rebuild R8, docs/admin/PR169_REBUILD_PLAN.md
-- item 7; owner decisions D-113, D-115, D-145, D-151 and D-173 of 5 Dec 2026; rules TEN-3, TEN-7, TEN-9, SEC-7, SEC-19,
-- DB-8, DB-13, NN-3).
-- Before this file only the business app invited staff (zella_invite_staff); the admin business page could not.
--   1. zella_admin_staff_invite(actor, business, email, name, role, reason): server only (the edge action member_invite,
--      which checked the admin's session and two step sign in; the database checks the admin again: businesses.manage,
--      NOT_ALLOWED). Manager, staff or viewer: an owner is never invited here (D-115; the owner invitation has its
--      own flow), OWNER_NOT_HERE; an admin neither, since only the business owner makes someone an Admin (D-173),
--      ADMIN_OWNER_ONLY. A reason of 10 to 300 characters (REASON_REQUIRED). The business app's rules and
--      limits (zella_invite_staff, sql/zella_invitation_limits.sql): the email in lower case is the only one that can
--      accept (SEC-19, BAD_EMAIL), not an active member (ALREADY_A_MEMBER), never someone already an
--      owner or Admin of this business whatever their status (MEMBER_ROLE_PROTECTED, D-115, D-173; the finalizer checks
--      it again), one open invitation per email
--      (ALREADY_INVITED), the same shared counters of 20 an hour and 60 a day per business (TOO_MANY_INVITES), the
--      plan's seats (TEAM_LIMIT_REACHED, from zella_team_capacity_trg), 14 days to accept. A closed business is
--      BUSINESS_CLOSED. The business row is held, so two admin invitations to one business run one at a time. Audit
--      staff_invited (role, reason_given, by platform_admin; never the email address, PRV-1, PRV-7, nor the reason text,
--      which goes to staff_invitation_admin_reasons where business members can't read it, TEN-9) in the same transaction.
--      Nothing is emailed here: the staff-invite function sends next, and only through zella_invite_email_gate (R6,
--      D-113, D-145: while invitation emails are off the invitation is saved and not emailed).
--      Every active owner of the business is told in the app, one notification each (owner decision D-151; no name or
--      email address in it, UX-24; it says "Open Team access to see who." and doesn't repeat the reason, which is kept
--      in staff_invitation_admin_reasons). Answer { id, business_id, role, status, expires_at }.
--   2. zella_admin_staff_invite_finalize(actor, invitation, auth user, existing account): server only. staff-invite
--      calls it right after the email went out, naming the admin it acts for; the admin is checked again here
--      (businesses.manage). The same checks as the business app's zella_staff_invite_finalize: NOT_FOUND, CLOSED,
--      EXPIRED, NOT_ALLOWED (an owner invitation, or an Admin one: D-173), BUSINESS_CLOSED, EMAIL_MISMATCH,
--      ALREADY_MEMBER, MEMBER_ROLE_PROTECTED, and NOT_ADMIN_INVITATION for one the business app made (no staff_invited audit
--      row by platform_admin); otherwise 'sent',
--      tied to that account, audit staff_invitation.sent by the admin (no email address).
--   4. zella_team_capacity_trg (the seat check every invitation insert runs, the business app's included) holds the
--      business row before it counts, so every writer takes a business's seats one at a time (DB-9; CodeAnt on #705),
--      and then refuses a second open invitation for the same email with ALREADY_INVITED, so the business app's check
--      then insert, racing an admin invite, never meets a raw uniqueness error (CodeAnt nitpick on #705).
--      md5 guarded against production's version; the rollback puts production's back exactly.
--   5. staff_invitation_admin_reasons is listed in the failed payment stop's payment_stop_tables (#676, D-124) as not
--      guarded, ('staff_invitation_admin_reasons', false, 'Zella Voice platform data'); the list is made, empty and in
--      #676's shape, if #676 isn't applied yet, so the two files apply in either order.
--   3. The unique index business_invitations_one_open_staff: one open (pending or sent) staff invitation per business
--      and email, for every writer, the business app included (DB-8: a unique key, never only check then insert). If
--      open duplicates already exist the file stops with OPEN_DUPLICATES and how many, changing nothing: a person
--      resolves them first.
-- Who can do what after it: admins with businesses.manage invite staff through the edge; signed in and signed out
-- callers can't run either function (SEC-7). The business app's own team page is unchanged, except that a second open
-- invitation for the same email is now refused by the index too.
-- Dependencies: sql/zella_number_orders.sql (zella_actor_can; applied), sql/zella_invitation_hardening.sql (applied);
-- sql/zella_invite_email_gate.sql (R6) before staff-invite is deployed.
-- Version guard (DB-3): each function absent or exactly this file's version, otherwise VERSION_MISMATCH and nothing
-- changes. Nothing existing is replaced. Read committed only, under the zella_schema_change lock. Safe to run twice.
-- Deploy: this file, then owner-provision-business and staff-invite, then the web build. Verify:
-- tests/admin_staff_invite/run.sh.
-- Rollback: sql/rollback/zella_admin_staff_invite_rollback.sql (drops its functions and the index; keeps every
-- invitation and audit row). Needs the owner's approval before production (NN-4).
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare s text; n integer;
  owned constant jsonb := '{
    "public.zella_admin_staff_invite(uuid,uuid,text,text,text,text)": "5d1ebfd6f51b4b6f10695ce7463175e5",
    "public.zella_admin_staff_invite_finalize(uuid,uuid,uuid,boolean)": "0d0b2b5af3646226d4370cca57a8878f",
    "public.zella_admin_staff_invitation_reasons(uuid,uuid,uuid)": "da7e5d40f11c8ef2a3769a3230162dbc",
    "public.zella_admin_staff_invite_send_step(uuid,uuid,jsonb)": "30f46106b6dcc02ceba142bb7c451863",
    "public.zella_admin_staff_invite_hold_subscription(uuid)": "56956df01a69234849f973172b7e65bb"
  }';
begin
  -- D-150 is a hard gate, not only a written hold: nothing here applies until the failed payment stop check exists
  if to_regprocedure('public.zella_payment_stop(uuid)') is null or to_regprocedure('public.zella_payment_stop_note(uuid,text)') is null then
    raise exception 'PAYMENT_STOP_MISSING: D-150 needs the failed payment stop check (sql/zella_payment_stop.sql, #671) applied first';
  end if;
  if to_regprocedure('public.zella_actor_can(uuid,text)') is null or to_regprocedure('public.zella_rate_limit(text,integer,integer)') is null
     or to_regprocedure('public.zella_rate_limit_day(text,integer,uuid)') is null
     or to_regclass('public.business_invitations') is null or to_regclass('public.business_members') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing (sql/zella_number_orders.sql)';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(to_regprocedure(s))) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: a different % already exists', s;
    end if;
  end loop;
  -- the seat check every invitation writer runs: production's version (sql/baseline) or this file's
  if md5(pg_get_functiondef('public.zella_team_capacity_trg()'::regprocedure)) not in ('3cfa845dc9e75f1bc7ad6dd6b30dfe03', 'd093705380a780b0ff2ffece37b18ac5') then
    raise exception 'VERSION_MISMATCH: zella_team_capacity_trg is not the version this file was written against';
  end if;
  -- an index of that name must be exactly this file's unique index, valid, ready and live (never a failed build);
  -- anything else stops the file and a person resolves it (CodeAnt on #705)
  if to_regclass('public.business_invitations_one_open_staff') is not null
     and (not exists (select 1 from pg_index x where x.indexrelid = to_regclass('public.business_invitations_one_open_staff')
                        and x.indisvalid and x.indisready and x.indislive)
          or pg_get_indexdef(to_regclass('public.business_invitations_one_open_staff')) is distinct from
         'CREATE UNIQUE INDEX business_invitations_one_open_staff ON public.business_invitations USING btree (business_id, lower(email)) WHERE ((status = ANY (ARRAY[''pending''::text, ''sent''::text])) AND (role <> ''owner''::text))') then
    raise exception 'INDEX_MISMATCH: an index named business_invitations_one_open_staff exists but is not this file''s valid unique index';
  end if;
  -- the index below needs no two open staff invitations for one business and email; never resolved by guessing
  if to_regclass('public.business_invitations_one_open_staff') is null then
    select count(*) into n from (select 1 from public.business_invitations where status in ('pending', 'sent') and role <> 'owner'
                                 group by business_id, lower(email) having count(*) > 1) d;
    if n > 0 then
      raise exception 'OPEN_DUPLICATES: % business and email pairs have more than one open staff invitation; resolve them first', n;
    end if;
  end if;
end $$;

-- the reasons Zella Voice admins give for staff invitations from the admin business page (TEN-9; as #287 does): one row
-- per invite, Send again or cancel, beside its audit row, which says only reason_given (every member of the business
-- reads audit rows). Row security on, no grant and no permissive policy: members never read it; Zella Voice staff with
-- audit.view read it only through zella_admin_staff_invitation_reasons (TEN-6). Any other table of that name is refused.
do $$
declare t regclass := to_regclass('public.staff_invitation_admin_reasons'); v_shape text; v_path text := current_setting('search_path');
begin
  if t is not null then
    perform set_config('search_path', 'public', true);
    select md5(string_agg(x, ',' order by x)) into v_shape from (
      select a.attname || format_type(a.atttypid, a.atttypmod) || a.attnotnull || coalesce(pg_get_expr(d.adbin, d.adrelid), '') x
        from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
       where a.attrelid = t and a.attnum > 0 and not a.attisdropped
      union all select pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = t
      union all select pg_get_indexdef(i.indexrelid) from pg_index i where i.indrelid = t
      union all select g.tgname::text from pg_trigger g where g.tgrelid = t and not g.tgisinternal) s;
    perform set_config('search_path', v_path, true);
    if v_shape is distinct from 'c8f0d387e405af18fb6bf92e58ba9e7c'
       or not (select relrowsecurity from pg_class where oid = t)
       or exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'staff_invitation_admin_reasons'
                    and not (policyname = 'zella_mfa_required' and permissive = 'RESTRICTIVE'))
       or has_table_privilege('authenticated', t, 'select') or has_table_privilege('anon', t, 'select') then
      raise exception 'VERSION_MISMATCH: a different staff_invitation_admin_reasons already exists';
    end if;
  end if;
end $$;
create table if not exists public.staff_invitation_admin_reasons (
  id uuid not null default gen_random_uuid() primary key,
  business_id uuid not null references public.businesses (id) on delete cascade,
  invitation_id uuid not null,
  audit_log_id uuid not null,
  action text not null check (action in ('staff_invited', 'staff_invitation.resend_requested', 'invitation_revoked')),
  actor uuid not null,
  reason text not null check (length(reason) between 10 and 300),
  created_at timestamptz not null default now()
);
create index if not exists staff_invitation_admin_reasons_invitation_idx
  on public.staff_invitation_admin_reasons (business_id, invitation_id, created_at desc);
alter table public.staff_invitation_admin_reasons enable row level security;
revoke all on table public.staff_invitation_admin_reasons from public, anon, authenticated, service_role;
do $$ begin
  if to_regprocedure('public.zella_mfa_satisfied()') is not null
     and not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'staff_invitation_admin_reasons' and policyname = 'zella_mfa_required') then
    execute 'create policy zella_mfa_required on public.staff_invitation_admin_reasons as restrictive for all to authenticated using (public.zella_mfa_satisfied()) with check (public.zella_mfa_satisfied())';
  end if;
end $$;
comment on table public.staff_invitation_admin_reasons is
  'Reasons Zella Voice admins give for staff invitations from the admin business page (TEN-9): read only through zella_admin_staff_invitation_reasons';

-- the failed payment stop's list of tables (sql/zella_payment_stop_writes.sql, #676; D-124): the reasons table is
-- written only by Zella Voice staff through a server function, so it is listed as not guarded (DEPLOY_ORDER, R12b
-- step 2). The list is made here, empty and exactly as #676 makes it, when #676 isn't applied yet, so either file can go
-- first and #676 can run again; #676 keeps it. A list already there is used only when its whole definition (columns
-- with type, not null and default; constraints; indexes; triggers, as one md5) and its security (owner, grants, row
-- security on and not forced, no policy, #676's comment; one md5) are #676's, as #671 checks payment_stop_events
-- (CodeAnt on #671); any other is refused (VERSION_MISMATCH), never adopted, and nothing changes.
do $$
declare t regclass := to_regclass('public.payment_stop_tables'); v_shape text; v_sec text; v_path text := current_setting('search_path');
begin
  if t is not null then
    perform set_config('search_path', 'public', true);   -- the definitions below print names the same way wherever it runs
    select md5(string_agg(x, ',' order by x)) into v_shape from (
      select a.attname || format_type(a.atttypid, a.atttypmod) || a.attnotnull || coalesce(pg_get_expr(d.adbin, d.adrelid), '') x
        from pg_attribute a left join pg_attrdef d on d.adrelid = a.attrelid and d.adnum = a.attnum
       where a.attrelid = t and a.attnum > 0 and not a.attisdropped
      union all select pg_get_constraintdef(c.oid) from pg_constraint c where c.conrelid = t
      union all select pg_get_indexdef(i.indexrelid) from pg_index i where i.indrelid = t
      union all select g.tgname::text from pg_trigger g where g.tgrelid = t and not g.tgisinternal) s;
    -- owned by the role running this file; its grants to anyone but the owner (through aclexplode, so the owner's own
    -- privilege letters, which differ between Postgres 16 and 17, don't count); row security and its force flag; its
    -- policies and comment
    select md5((c.relowner = (select oid from pg_roles where rolname = current_user))::text || '|'
               || coalesce((select string_agg(case when a.grantee = 0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end || ':'
                                              || a.privilege_type || ':' || a.is_grantable, ','
                                              order by case when a.grantee = 0 then 'PUBLIC' else pg_get_userbyid(a.grantee) end, a.privilege_type)
                              from aclexplode(c.relacl) a where a.grantee <> c.relowner), '') || '|' || c.relrowsecurity || '|' || c.relforcerowsecurity || '|'
               || coalesce(obj_description(c.oid, 'pg_class'), '') || '|'
               || coalesce((select string_agg(p.polname || p.polpermissive::text || p.polcmd::text || coalesce(pg_get_expr(p.polqual, p.polrelid), '')
                                              || coalesce(pg_get_expr(p.polwithcheck, p.polrelid), ''), ',' order by p.polname)
                              from pg_policy p where p.polrelid = c.oid), ''))
      into v_sec from pg_class c where c.oid = t;
    perform set_config('search_path', v_path, true);
    if v_shape is distinct from 'fea36dd1f7392465ef280286c2881aa3' or coalesce(v_sec, '') not in ('a8887abf4ccbe74989681db0e78ede79', '79b6cfe9b6bddac8295ad722c0345a61') then   -- the second with zella_mfa_required (sql/zella_mfa_policy_gap.sql)
      raise exception 'VERSION_MISMATCH: a different payment_stop_tables already exists';
    end if;
  end if;
end $$;
create table if not exists public.payment_stop_tables (
  table_name text primary key,
  guarded boolean not null,
  why text not null
);
comment on table public.payment_stop_tables is
  'Zella Voice failed payment stop: every table with a business''s rows, guarded or not and why (sql/zella_payment_stop_writes.sql)';
alter table public.payment_stop_tables enable row level security;
revoke all on table public.payment_stop_tables from public, anon, authenticated, service_role;
grant select on table public.payment_stop_tables to service_role;
insert into public.payment_stop_tables (table_name, guarded, why)
values ('staff_invitation_admin_reasons', false, 'Zella Voice platform data')
on conflict (table_name) do nothing;

-- the failed payment stop's subscription row, held shared to commit before an admin invitation path's last payment
-- stop read (CodeAnt on #705): a payment provider's update that would stop the business waits for this transaction,
-- or this one sees it once it has committed. Taken after the business row and never by waiting on it: the daily
-- zella_apply_payment_policy holds the subscription and then waits for the business row, and a provider update's own
-- triggers write alert rows that hold the business row too, so a blocking wait here could close a cycle. It asks again
-- every 50 ms for about half a second, holding nothing it waits on, then refuses PAYMENT_STOP_UNKNOWN (fails closed;
-- the caller's whole call is undone and can be tried again). Half a second at most because the caller holds the business
-- row meanwhile, and the receptionist's writes for that business (calls, messages, callbacks) wait for it (REL-1, SCL-4). A business with no subscription row needs nothing more: a new
-- one waits for the business row the caller holds. Server only, for the admin invitation functions alone.
-- The time based stops (the renewal date passed unpaid, #691) are read from now(), fixed for the whole transaction, so
-- they need no lock.
create or replace function public.zella_admin_staff_invite_hold_subscription(p_business uuid)
returns void language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  for n in 1 .. 10 loop
    perform 1 from public.subscriptions s where s.business_id = p_business for share skip locked;
    if found or not exists (select 1 from public.subscriptions s where s.business_id = p_business) then return; end if;
    perform pg_sleep(0.05);
  end loop;
  raise exception 'PAYMENT_STOP_UNKNOWN';
end $$;
revoke all on function public.zella_admin_staff_invite_hold_subscription(uuid) from public, anon, authenticated, service_role;

create or replace function public.zella_admin_staff_invite(p_actor uuid, p_business uuid, p_email text, p_name text, p_role text, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare v_reason text := btrim(coalesce(p_reason, '')); v_email text := lower(btrim(coalesce(p_email, ''))); b record; i public.business_invitations;
  v_stop jsonb; v_audit uuid;
begin
  if p_actor is null or not coalesce(public.zella_actor_can(p_actor, 'businesses.manage'), false) then raise exception 'NOT_ALLOWED'; end if;
  -- D-115: an owner is invited only by the owner invitation
  if p_role = 'owner' then raise exception 'OWNER_NOT_HERE'; end if;
  -- D-173: Zella Voice staff invite up to Manager only; only the business owner makes someone an Admin
  if p_role = 'admin' then raise exception 'ADMIN_OWNER_ONLY'; end if;
  if p_role is null or p_role not in ('manager', 'staff', 'viewer') then raise exception 'BAD_ROLE'; end if;
  if length(v_reason) not between 10 and 300 then raise exception 'REASON_REQUIRED'; end if;
  if v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(v_email) > 254 then raise exception 'BAD_EMAIL'; end if;
  -- read only here; the business row is held only after the shared counters below, in the business app's order
  select id, cancelled_at into b from public.businesses where id = p_business;
  if b.id is null then raise exception 'NOT_FOUND'; end if;
  if b.cancelled_at is not null then raise exception 'BUSINESS_CLOSED'; end if;
  -- D-150: refused while the business is paused for payment, the same rule for everyone (D-132); while the stop is a dry
  -- run (payment_stop_live off) the check is recorded and the invitation goes ahead (D-125, ARC-8)
  -- an answer that can't be read refuses (fails closed, CodeAnt on #705)
  v_stop := public.zella_payment_stop_note(p_business, 'writes');
  if v_stop is null or jsonb_typeof(v_stop -> 'enforced') is distinct from 'boolean' then raise exception 'PAYMENT_STOP_UNKNOWN'; end if;
  if (v_stop ->> 'enforced')::boolean then raise exception 'PAUSED_FOR_PAYMENT'; end if;
  if exists (select 1 from public.business_members m join auth.users u on u.id = m.user_id
              where m.business_id = p_business and lower(u.email) = v_email and m.status = 'active') then
    raise exception 'ALREADY_A_MEMBER';
  end if;
  -- an owner or Admin of this business, whatever their status: accepting would give them the invitation's role
  -- (D-115: owners change only by ownership transfer; D-173: only the business owner changes an Admin's role)
  if exists (select 1 from public.business_members m join auth.users u on u.id = m.user_id
              where m.business_id = p_business and lower(u.email) = v_email and m.role in ('owner', 'admin')) then
    raise exception 'MEMBER_ROLE_PROTECTED';
  end if;
  if exists (select 1 from public.business_invitations where business_id = p_business and lower(email) = v_email and status in ('pending', 'sent')) then
    raise exception 'ALREADY_INVITED';
  end if;
  -- the business app's counters (zella_invitation_limits): 20 an hour and 60 a day per business, shared
  if not public.zella_rate_limit('invite:business:' || p_business::text || ':h', 20, 3600)
     or not public.zella_rate_limit_day('invite:business:' || p_business::text || ':d', 60, p_business) then
    raise exception 'TOO_MANY_INVITES';
  end if;
  -- the business row after the counters, as the business app (counters, then the seat check's lock): the two paths take
  -- their locks in one order, so they can't deadlock (CodeAnt on #705). Admin invitations to one business run one at a
  -- time from here; a cancellation meanwhile is honored.
  perform 1 from public.businesses x where x.id = p_business for update of x;
  if exists (select 1 from public.businesses x where x.id = p_business and x.cancelled_at is not null) then raise exception 'BUSINESS_CLOSED'; end if;
  -- membership once more under the lock (CodeAnt on #705): someone who became a member, or an owner or Admin, while this
  -- waited is refused, and the whole call is undone. Their membership rows are held until this commits, so a role or
  -- status change to them waits too
  perform 1 from public.business_members m join auth.users u on u.id = m.user_id
   where m.business_id = p_business and lower(u.email) = v_email for share of m;
  if exists (select 1 from public.business_members m join auth.users u on u.id = m.user_id
              where m.business_id = p_business and lower(u.email) = v_email and m.status = 'active') then
    raise exception 'ALREADY_A_MEMBER';
  end if;
  if exists (select 1 from public.business_members m join auth.users u on u.id = m.user_id
              where m.business_id = p_business and lower(u.email) = v_email and m.role in ('owner', 'admin')) then
    raise exception 'MEMBER_ROLE_PROTECTED';
  end if;
  -- D-150 once more under the lock: a stop that began while this waited is honored, and nothing is saved or counted
  -- (the whole call is undone). Read only here; the first check recorded it (CodeAnt on #705)
  -- the subscription row too, shared, after the business row and without ever waiting on it (CodeAnt on #705)
  perform public.zella_admin_staff_invite_hold_subscription(p_business);
  -- the payment stop switch's own lock, shared, as #676's write guard and the invitation email gate take it, held to
  -- commit: a switch change waits for this check, and this read sees one that committed first (CodeAnt P1 on #705).
  -- Last in the lock order: the invitation, the emails switch, the counters, the business row, the subscription, then this
  perform pg_advisory_xact_lock_shared(hashtextextended('zella_live_switch:payment_stop_live:', 0));
  v_stop := public.zella_payment_stop(p_business);
  if v_stop is null or jsonb_typeof(v_stop -> 'enforced') is distinct from 'boolean' then raise exception 'PAYMENT_STOP_UNKNOWN'; end if;
  if (v_stop ->> 'enforced')::boolean then raise exception 'PAUSED_FOR_PAYMENT'; end if;
  begin
    -- the business app's expiry: 14 days; the plan's seats are checked by zella_team_capacity_trg (TEAM_LIMIT_REACHED)
    insert into public.business_invitations (business_id, email, owner_name, invited_by, status, role, invited_at, expires_at)
    values (p_business, v_email, left(coalesce(nullif(btrim(p_name), ''), v_email), 100), p_actor, 'pending', p_role, now(), now() + interval '14 days')
    returning * into i;
  exception when unique_violation then
    raise exception 'ALREADY_INVITED';   -- the business app saved one for this email at the same moment
  end;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (p_business, p_actor, 'staff_invited', 'business_invitation', i.id, null,
          jsonb_build_object('role', p_role, 'reason_given', true, 'by', 'platform_admin'))
  returning id into v_audit;
  -- the reason text beside it, where business members never read it (TEN-9)
  insert into public.staff_invitation_admin_reasons (business_id, invitation_id, audit_log_id, action, actor, reason)
  values (p_business, i.id, v_audit, 'staff_invited', p_actor, v_reason);
  -- D-151: the business's owners are always told, in the app, by one notification each (no name or email address in
  -- it, so a push carries no personal data, UX-24)
  perform public.zella_notify(p_business, 'staff_invited_by_zella_voice', 'Zella Voice invited someone to your team',
                              'A Zella Voice admin invited a new ' || case p_role when 'staff' then 'staff member' else p_role end || '. Open Team access to see who.',
                              'info', 'settings', i.id, m.user_id)
     from public.business_members m where m.business_id = p_business and m.role = 'owner' and m.status = 'active';
  return jsonb_build_object('id', i.id, 'business_id', i.business_id, 'role', i.role, 'status', i.status, 'expires_at', i.expires_at);
end $$;

create or replace function public.zella_admin_staff_invite_finalize(p_actor uuid, p_invitation uuid, p_auth_user uuid, p_existing_account boolean)
returns text language plpgsql security definer set search_path = public as $$
declare i public.business_invitations; v_email text;
begin
  -- the server acts for an admin it checked; checked again here, failing closed
  if p_actor is null or not coalesce(public.zella_actor_can(p_actor, 'businesses.manage'), false) then return 'NOT_ALLOWED'; end if;
  select * into i from public.business_invitations where id = p_invitation for update;
  if not found then return 'NOT_FOUND'; end if;
  -- never the owner's invitation (D-115), nor an Admin one: only the business owner makes someone an Admin (D-173, TEN-9)
  if i.role in ('owner', 'admin') then return 'NOT_ALLOWED'; end if;
  if i.status not in ('pending', 'sent', 'failed') then return 'CLOSED'; end if;
  if i.expires_at is not null and i.expires_at <= now() then return 'EXPIRED'; end if;
  if exists (select 1 from public.businesses b where b.id = i.business_id and b.cancelled_at is not null) then return 'BUSINESS_CLOSED'; end if;
  select lower(u.email) into v_email from auth.users u where u.id = p_auth_user;
  if v_email is null or v_email <> lower(i.email) then return 'EMAIL_MISMATCH'; end if;
  if exists (select 1 from public.business_members m where m.business_id = i.business_id and m.user_id = p_auth_user and m.status = 'active') then
    return 'ALREADY_MEMBER';
  end if;
  -- checked again: never for an owner or Admin of this business, whatever their status (D-115, D-173)
  if exists (select 1 from public.business_members m where m.business_id = i.business_id and m.user_id = p_auth_user
               and m.role in ('owner', 'admin')) then
    return 'MEMBER_ROLE_PROTECTED';
  end if;
  -- only an invitation made on the admin business page: its staff_invited audit row, by platform_admin, written in the
  -- same transaction as the invitation (CodeAnt on #705). A business app invitation is finished by the business app.
  if not exists (select 1 from public.audit_logs a where a.business_id = i.business_id and a.entity_type = 'business_invitation'
                   and a.entity_id = i.id and a.action = 'staff_invited' and a.new_data ->> 'by' = 'platform_admin') then
    return 'NOT_ADMIN_INVITATION';
  end if;
  -- the email time is when it went out, not when the invitation was made, so Send again's 10 minute wait starts then
  -- (an invitation held while emails were off; CodeAnt on #705)
  update public.business_invitations set status = 'sent', auth_user_id = p_auth_user, invited_at = now(), last_error = null, updated_at = now() where id = i.id;
  insert into public.audit_logs (business_id, user_id, action, entity_type, entity_id, old_data, new_data)
  values (i.business_id, p_actor, 'staff_invitation.sent', 'business_invitation', i.id, jsonb_build_object('status', i.status),
          jsonb_build_object('status', 'sent', 'role', i.role, 'existing_account', coalesce(p_existing_account, false), 'by', 'platform_admin'));
  return 'sent';
end $$;

revoke all on function public.zella_admin_staff_invite(uuid, uuid, text, text, text, text), public.zella_admin_staff_invite_finalize(uuid, uuid, uuid, boolean)
  from public, anon, authenticated;
grant execute on function public.zella_admin_staff_invite(uuid, uuid, text, text, text, text), public.zella_admin_staff_invite_finalize(uuid, uuid, uuid, boolean)
  to service_role;

-- every invitation writer, the business app's zella_invite_staff included, takes a business's seats one at a time: the
-- seat check holds the business row (as zella_admin_staff_invite and its Send again do) before it counts, so two
-- writers can't both see the last seat free (CodeAnt on #705; DB-9). Owner invitations hold no seat and don't wait.
-- the admin first send's server step (CodeAnt on #705): right before the email, staff-invite hands it the email limits;
-- it holds the invitation, takes the switch's shared lock, then counts every limit and reads the payment stop again,
-- all or nothing (the business app's lock order: the invitation, the switch, the counters). Only a pending invitation
-- made on the admin page, in a business not cancelled; never an owner or Admin one. 'ok', or a refusal code with nothing counted.
create or replace function public.zella_admin_staff_invite_send_step(p_actor uuid, p_invitation uuid, p_send_limits jsonb)
returns text language plpgsql security definer set search_path = public as $$
declare i public.business_invitations; l jsonb; v_stop jsonb;
begin
  if p_actor is null or not coalesce(public.zella_actor_can(p_actor, 'businesses.manage'), false) then return 'NOT_ALLOWED'; end if;
  select * into i from public.business_invitations where id = p_invitation for update;
  if not found then return 'NOT_FOUND'; end if;
  if i.role in ('owner', 'admin') then return 'NOT_ALLOWED'; end if;
  if not exists (select 1 from public.audit_logs a where a.business_id = i.business_id and a.entity_type = 'business_invitation'
                   and a.entity_id = i.id and a.action = 'staff_invited' and a.new_data ->> 'by' = 'platform_admin') then
    return 'NOT_ADMIN_INVITATION';
  end if;
  if i.status <> 'pending' then return 'CLOSED'; end if;
  -- a business cancelled since the invitation was saved gets no email (as the admin invite and resend refuse it)
  if exists (select 1 from public.businesses b where b.id = i.business_id and b.cancelled_at is not null) then return 'BUSINESS_CLOSED'; end if;
  perform pg_advisory_xact_lock_shared(hashtextextended('zella_live_switch:auth_invite_emails_live:', 0));
  if coalesce((select value = 'true'::jsonb from public.platform_settings where key = 'auth_invite_emails_live'), false) is not true then
    return 'INVITE_EMAILS_OFF';
  end if;
  begin
    for l in select * from jsonb_array_elements(coalesce(p_send_limits, '[]'::jsonb)) loop
      if not public.zella_rate_limit(l ->> 0, (l ->> 1)::integer, (l ->> 2)::integer) then raise exception 'TOO_MANY_EMAILS'; end if;
    end loop;
    -- the business row, then the subscription row shared (the lock order of the admin invite and Send again: a new
    -- subscription waits for the business row; CodeAnt on #705); a cancellation meanwhile is honored
    perform 1 from public.businesses b where b.id = i.business_id for update of b;
    if exists (select 1 from public.businesses b where b.id = i.business_id and b.cancelled_at is not null) then raise exception 'BUSINESS_CLOSED'; end if;
    perform public.zella_admin_staff_invite_hold_subscription(i.business_id);
    -- the payment stop switch's own lock, shared, as #676's write guard and the invitation email gate take it, held to
    -- commit: a switch change waits for this check, and this read sees one that committed first (CodeAnt P1 on #705).
    -- Last in the lock order: the invitation, the emails switch, the counters, the business row, the subscription, then this
    perform pg_advisory_xact_lock_shared(hashtextextended('zella_live_switch:payment_stop_live:', 0));
    v_stop := public.zella_payment_stop(i.business_id);
    if v_stop is null or jsonb_typeof(v_stop -> 'enforced') is distinct from 'boolean' then raise exception 'PAYMENT_STOP_UNKNOWN'; end if;
    if (v_stop ->> 'enforced')::boolean then raise exception 'PAUSED_FOR_PAYMENT'; end if;
  exception when raise_exception then
    -- the block is undone, so no limit stays counted
    if sqlerrm in ('TOO_MANY_EMAILS', 'PAYMENT_STOP_UNKNOWN', 'PAUSED_FOR_PAYMENT', 'BUSINESS_CLOSED') then return sqlerrm; end if;
    raise;
  end;
  return 'ok';
end $$;
revoke all on function public.zella_admin_staff_invite_send_step(uuid, uuid, jsonb) from public, anon, authenticated;
grant execute on function public.zella_admin_staff_invite_send_step(uuid, uuid, jsonb) to service_role;

-- Zella Voice staff with audit.view read an invitation's reasons, newest first (server only, the actor checked here)
create or replace function public.zella_admin_staff_invitation_reasons(p_actor uuid, p_business uuid, p_invitation uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if p_actor is null or not coalesce(public.zella_actor_can(p_actor, 'audit.view'), false) then raise exception 'NOT_ALLOWED'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('at', r.created_at, 'action', r.action, 'by', r.actor, 'reason', r.reason)
                                    order by r.created_at desc, r.id)
                     from public.staff_invitation_admin_reasons r
                    where r.business_id = p_business and r.invitation_id = p_invitation), '[]'::jsonb);
end $$;
revoke all on function public.zella_admin_staff_invitation_reasons(uuid, uuid, uuid) from public, anon, authenticated;
grant execute on function public.zella_admin_staff_invitation_reasons(uuid, uuid, uuid) to service_role;

create or replace function public.zella_team_capacity_trg() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.role <> 'owner' then
    perform 1 from public.businesses b where b.id = new.business_id for no key update of b;
    -- one open invitation per business and email, asked after the business row lock (CodeAnt nitpick on #705): an
    -- insert that waited for another writer's sees what it committed and refuses with the business app's own code,
    -- never a raw uniqueness error; the unique index business_invitations_one_open_staff still backs it (DB-8)
    if new.status in ('pending', 'sent') and exists (select 1 from public.business_invitations i
         where i.business_id = new.business_id and lower(i.email) = lower(new.email) and i.status in ('pending', 'sent')
           and i.role <> 'owner' and i.id is distinct from new.id) then
      raise exception 'ALREADY_INVITED';
    end if;
    if not public.zella_entitlement_allows(new.business_id, 'team_members', 1) then
      raise exception 'TEAM_LIMIT_REACHED';
    end if;
  end if;
  return new;
end $$;

create unique index if not exists business_invitations_one_open_staff on public.business_invitations (business_id, lower(email))
  where status in ('pending', 'sent') and role <> 'owner';

do $$ begin
  if md5(pg_get_functiondef('public.zella_admin_staff_invite(uuid,uuid,text,text,text,text)'::regprocedure)) <> '5d1ebfd6f51b4b6f10695ce7463175e5'
     or md5(pg_get_functiondef('public.zella_admin_staff_invite_finalize(uuid,uuid,uuid,boolean)'::regprocedure)) <> '0d0b2b5af3646226d4370cca57a8878f'
     or md5(pg_get_functiondef('public.zella_team_capacity_trg()'::regprocedure)) <> 'd093705380a780b0ff2ffece37b18ac5'
     or md5(pg_get_functiondef('public.zella_admin_staff_invitation_reasons(uuid,uuid,uuid)'::regprocedure)) <> 'da7e5d40f11c8ef2a3769a3230162dbc'
     or md5(pg_get_functiondef('public.zella_admin_staff_invite_send_step(uuid,uuid,jsonb)'::regprocedure)) <> '30f46106b6dcc02ceba142bb7c451863'
     or md5(pg_get_functiondef('public.zella_admin_staff_invite_hold_subscription(uuid)'::regprocedure)) <> '56956df01a69234849f973172b7e65bb' then
    raise exception 'VERSION_MISMATCH: a function after the change is not this file''s version';
  end if;
end $$;
commit;
