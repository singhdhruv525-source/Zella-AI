-- Zella Voice: one shared record of refused cross-business requests (tenant isolation audit F-13, group REC; owner
-- direction of 5 Dec 2026: "If the business cannot be verified, or the records belong to different businesses, the
-- automation should stop and record an error for investigation").
-- WHY: every same-business guard refuses by raising an error ('TENANT_MISMATCH: ...', errcode 23514). The error rolls
-- back the whole transaction, so nothing of the refusal is kept for investigation. Postgres has no autonomous
-- transaction here (no dblink, no pg_background; ARC-10: no new extension), so the record is written OUTSIDE the
-- refused work in one of two ways:
--   (a) an entry function that can answer with a code runs the guarded work in a subtransaction
--       (begin ... exception when others then ...): the refused writes roll back, the handler sees a message that
--       starts with TENANT_MISMATCH, calls zella_record_tenant_mismatch with the context it gave to the refusal (never
--       the error's detail, which is redacted for a signed in person) and returns a refusal; the record commits.
--       A refusal raised by a guard deeper down that the entry point did not build carries the full context in its
--       detail when no person is signed in (workers, webhooks, calls); for a signed in member the detail holds the
--       function, reason, actor and trusted business only, and the entry point adds what it knows itself.
--       (The same pattern as the Stripe pipeline's BINDING quarantine, sql/zella_stripe_pipeline.sql.)
--   (b) a refusal that reaches the adapter (n8n or an edge function, as a PostgREST error whose message starts with
--       TENANT_MISMATCH) is posted by the adapter to zella_record_tenant_mismatch in a new request.
--   Known limit: a signed in member's direct table write refused by a guard trigger is refused but not recorded (the
--   browser is not trusted to report it, and holds no service credential).
-- WHAT IT ADDS (new objects only; nothing existing changes):
--   1. public.tenant_mismatches: append only (updates refused; deletes only of rows older than 7 years, PRV-4 audit
--      and security retention). A platform security record that names businesses (TEN-10): it has NO business_id
--      column on purpose, so per business sweeps that find tenant tables by that column (the whole business export,
--      zella_export_tables, TEN-8) never pick it up and give one business rows naming another. The trusted business is
--      trusted_business_id (input key business_id); scope is 'business' when it is known, else 'platform'. Holds the function, the reason code, the actor kind, the trusted business, the business that owns
--      the foreign record, and record or provider IDs only. No phone numbers, emails, names or message text (PRV-7):
--      an ID value is kept only when it is a UUID (record IDs and the provider IDs the callers pass: Telnyx event and
--      message IDs, Vapi call IDs); anything else is stored as "redacted", so a name (even Alice-1) or a phone number
--      is never kept, and any key that is not a known
--      ID name (customer_id, call_id, ...) is stored as other_<n>, so a key can't carry personal data either. No foreign key to businesses on
--      purpose: a security record outlives a deleted business (PRV-4). Row security on, no policies for signed in
--      people (the two step sign in policy zella_mfa_required is there too, like every table); the service role reads.
--   2. zella_tenant_mismatch_clean(jsonb): the one sanitizer (ARC-7), used by both functions below.
--   3. zella_record_tenant_mismatch(jsonb) returns uuid: writes one row and raises ONE grouped platform alert
--      (kind tenant_mismatch, urgent, no business, dedupe 'tenant_mismatch'; later refusals add to its occurrences).
--      Urgent, so an alert rule can never switch it off or lower it (sql/zella_alert_rules.sql).
--   4. zella_refuse_tenant_mismatch(jsonb): optional helper for guards; raises the existing convention,
--      'TENANT_MISMATCH: <reason>' with errcode 23514, and the sanitized jsonb as DETAIL. Fail closed (SEC-14): the
--      other business and the record IDs stay in the DETAIL only for the service role or a direct database session
--      with no request (workers, migrations); for a signed in member or an anonymous request they are removed. It writes nothing. Service role only; guard triggers are
--      security definer functions and call it as their owner (SEC-6).
--   5. zella_tenant_mismatches_fingerprint() returns text: the one fingerprint of the table (columns, constraints,
--      indexes, policies, table and column grants, triggers by their full definition, row security), used by this
--      file's version guard, the rollback and the DEPLOY_ORDER pre-apply check (ARC-7). Owner only.
--   Input keys: function, reason, actor_kind (member, call, link, webhook, worker, api_key, scheduler, service),
--   business_id, other_business_id, ids (an object, at most 10 keys).
-- NOT INCLUDED (named gaps): an audited admin read of tenant_mismatches (TEN-6; until then the alert is the signal),
-- and the scheduled purge of rows older than 7 years (PRV-4; the append only trigger already allows that delete, the
-- retention job adds it).
-- DEPENDS ON: zella_platform_alert (sql/zella_alert_rules.sql), zella_mfa_satisfied (sql/zella_admin_mfa.sql).
-- VERSION GUARD (DB-3): each object must be absent or exactly this file's version (a function: its definition and who
-- may execute it; the table: the whole-table fingerprint), otherwise VERSION_MISMATCH.
-- LOCK: read committed only (ISOLATION_REQUIRED), then the schema change lock hashtextextended('zella_schema_change', 0).
-- WHO CAN DO WHAT AFTER: only the server (service_role) runs the functions and reads the table; anon and signed in
-- people can do neither (a guard trigger on a member's write calls the refuse helper as its definer owner).
-- VERIFY: select to_regclass('public.tenant_mismatches'), to_regprocedure('public.zella_record_tenant_mismatch(jsonb)');
-- TESTS: tests/tenant_mismatch_log/run.sh (isolated Postgres only).
-- ROLLBACK: sql/rollback/zella_tenant_mismatch_log_rollback.sql (refuses while the log holds rows; see there).
-- Rules: TEN-1, TEN-10, TEN-12, TEN-13, PRV-4, PRV-7, SEC-5 to SEC-9, DB-1 to DB-4, DB-12, ARC-7, ARC-10, OBS-2.
begin;
do $$ begin   -- read committed only: a statement after the lock below sees what the session before it committed
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare
  f record;
  cols text;
begin
  if to_regprocedure('public.zella_platform_alert(text,text,text,text,uuid,text,jsonb)') is null
     or to_regprocedure('public.zella_mfa_satisfied()') is null then
    raise exception 'VERSION_MISMATCH: something this file needs is missing';
  end if;
  for f in select * from (values
      -- each function's definition and who may execute it (an added grant changes who may call a definer, SEC-6)
      ('public.zella_tenant_mismatch_clean(jsonb)', '4cc72ceeafd01a7478399f20ae7a7122', 'anon:false,authenticated:false,public:false,service_role:true'),
      ('public.zella_record_tenant_mismatch(jsonb)', '671cb4f5fd591199e643af3e71a9ff57', 'anon:false,authenticated:false,public:false,service_role:true'),
      ('public.zella_refuse_tenant_mismatch(jsonb)', '106987c74600ecb691f319af8b36d172', 'anon:false,authenticated:false,public:false,service_role:true'),
      ('public.zella_tenant_mismatches_append_only()', '752943699c4cccad80d6af8dbba03891', 'anon:false,authenticated:false,public:false,service_role:false'),
      ('public.zella_tenant_mismatches_fingerprint()', '974317ff96bac6cfbae331650f3bf821', 'anon:false,authenticated:false,public:false,service_role:false')) v(sig, want, grants) loop
    if to_regprocedure(f.sig) is not null and (md5(pg_get_functiondef(to_regprocedure(f.sig))) <> f.want
        or (select string_agg(r || ':' || has_function_privilege(r, to_regprocedure(f.sig), 'execute'), ',' order by r)
              from unnest(array['anon', 'authenticated', 'public', 'service_role']) r) <> f.grants) then
      raise exception 'VERSION_MISMATCH: % is not a version this file was written for (definition or grants)', f.sig;
    end if;
  end loop;
  if to_regclass('public.tenant_mismatches') is not null then
    -- the whole table as this file makes it (the one fingerprint, zella_tenant_mismatches_fingerprint, below); a table
    -- without that function is not this file's either
    if to_regprocedure('public.zella_tenant_mismatches_fingerprint()') is null then
      raise exception 'VERSION_MISMATCH: a different tenant_mismatches table already exists';
    end if;
    execute 'select public.zella_tenant_mismatches_fingerprint()' into cols;
    if cols is distinct from 'b597dc272cfffb53384cf2cd4d34ae4b' then
      raise exception 'VERSION_MISMATCH: a different tenant_mismatches table already exists';
    end if;
  end if;
end $$;

-- The one fingerprint of the table as this file makes it (ARC-7), used by the version guard above, the rollback and the
-- DEPLOY_ORDER pre-apply check: columns (name, type, not null, default), constraints (definition and whether validated),
-- indexes (definition, valid, ready), policies (with USING and WITH CHECK), table and column grants for anon,
-- authenticated, public and service_role, triggers (their full definition, so a column list or a WHEN condition counts,
-- and whether enabled) and row security (on and forced). Owner only; nothing else runs it.
create or replace function public.zella_tenant_mismatches_fingerprint()
returns text language sql stable set search_path = '' as $$
  select md5(concat_ws('|',
    (select string_agg(c.column_name || ':' || c.data_type || ':' || c.is_nullable || ':' || coalesce(c.column_default, '-'), ',' order by c.ordinal_position)
       from information_schema.columns c where c.table_schema = 'public' and c.table_name = 'tenant_mismatches'),
    (select string_agg(k.conname || ':' || pg_catalog.pg_get_constraintdef(k.oid) || ':' || k.convalidated::text, ',' order by k.conname)
       from pg_catalog.pg_constraint k where k.conrelid = pg_catalog.to_regclass('public.tenant_mismatches')),
    (select string_agg(pg_catalog.pg_get_indexdef(i.indexrelid) || ':' || i.indisvalid::text || ':' || i.indisready::text, ',' order by pg_catalog.pg_get_indexdef(i.indexrelid))
       from pg_catalog.pg_index i where i.indrelid = pg_catalog.to_regclass('public.tenant_mismatches')),
    (select string_agg(p.policyname || ':' || p.permissive || ':' || array_to_string(p.roles, ' ') || ':' || p.cmd || ':' || coalesce(p.qual, '') || ':' || coalesce(p.with_check, ''), ',' order by p.policyname)
       from pg_catalog.pg_policies p where p.schemaname = 'public' and p.tablename = 'tenant_mismatches'),
    (select string_agg(r || ':' || x || ':' || pg_catalog.has_table_privilege(r, pg_catalog.to_regclass('public.tenant_mismatches')::oid, x)
                       || ':' || case when x in ('select', 'insert', 'update', 'references')
                                      then pg_catalog.has_any_column_privilege(r, pg_catalog.to_regclass('public.tenant_mismatches')::oid, x)::text else '-' end,
                       ',' order by r, x)
       from unnest(array['anon', 'authenticated', 'public', 'service_role']) r,
            unnest(array['select', 'insert', 'update', 'delete', 'truncate', 'references', 'trigger']) x),
    (select string_agg(pg_catalog.pg_get_triggerdef(t.oid) || ':' || t.tgenabled::text, ',' order by t.tgname)
       from pg_catalog.pg_trigger t where t.tgrelid = pg_catalog.to_regclass('public.tenant_mismatches') and not t.tgisinternal),
    (select c.relrowsecurity::text || c.relforcerowsecurity::text from pg_catalog.pg_class c where c.oid = pg_catalog.to_regclass('public.tenant_mismatches'))));
$$;
revoke all on function public.zella_tenant_mismatches_fingerprint() from public, anon, authenticated, service_role;

create table if not exists public.tenant_mismatches (
  id uuid primary key default gen_random_uuid(),
  occurred_at timestamptz not null default now(),
  scope text not null check (scope in ('business', 'platform')),
  trusted_business_id uuid,
  other_business_id uuid,
  actor_kind text not null check (actor_kind in ('member', 'call', 'link', 'webhook', 'worker', 'api_key', 'scheduler', 'service')),
  function_name text not null check (function_name ~ '^[a-z_][a-z0-9_]{0,62}$'),
  reason text not null check (reason ~ '^[a-z][a-z0-9_]{0,60}$'),
  ids jsonb not null default '{}'::jsonb check (jsonb_typeof(ids) = 'object'),
  alert_id uuid,
  constraint tenant_mismatches_scope_business_check check ((scope = 'business') = (trusted_business_id is not null))
);
create index if not exists tenant_mismatches_occurred_idx on public.tenant_mismatches (occurred_at desc);
create index if not exists tenant_mismatches_business_idx on public.tenant_mismatches (trusted_business_id, occurred_at desc) where trusted_business_id is not null;
create index if not exists tenant_mismatches_other_business_idx on public.tenant_mismatches (other_business_id, occurred_at desc) where other_business_id is not null;
alter table public.tenant_mismatches enable row level security;
revoke all on table public.tenant_mismatches from public, anon, authenticated, service_role;
grant select on table public.tenant_mismatches to service_role;
do $$ begin
  if not exists (select 1 from pg_policies where schemaname = 'public' and tablename = 'tenant_mismatches' and policyname = 'zella_mfa_required') then
    create policy zella_mfa_required on public.tenant_mismatches as restrictive for all to authenticated
      using ((select public.zella_mfa_satisfied())) with check ((select public.zella_mfa_satisfied()));
  end if;
end $$;
comment on table public.tenant_mismatches is
  'Refused cross-business requests, for investigation (sql/zella_tenant_mismatch_log.sql). Append only; IDs only, no personal data.';

-- Append only: a security record is never edited; it is deleted only after its 7 year retention (PRV-4).
create or replace function public.zella_tenant_mismatches_append_only()
returns trigger language plpgsql set search_path = '' as $$
begin
  if tg_op = 'DELETE' and old.occurred_at < now() - interval '7 years' then return old; end if;
  raise exception 'APPEND_ONLY: tenant_mismatches rows are never changed or deleted before their retention ends' using errcode = '42501';
end $$;
revoke all on function public.zella_tenant_mismatches_append_only() from public, anon, authenticated, service_role;
drop trigger if exists zella_tenant_mismatches_append_only on public.tenant_mismatches;  -- re-created below (safe to run twice)
create trigger zella_tenant_mismatches_append_only before update or delete on public.tenant_mismatches
  for each row execute function public.zella_tenant_mismatches_append_only();

-- The one sanitizer: known top level keys only, known ID key names only (others become other_<n>), the function and
-- the reason as known codes only, IDs only (PRV-7).
create or replace function public.zella_tenant_mismatch_clean(p jsonb)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  u constant text := '^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$';
  v_in jsonb := case when jsonb_typeof(p) = 'object' then p else '{}'::jsonb end;
  v_ids jsonb := '{}'::jsonb; k text; v jsonb; s text; n int := 0; o int := 0;
  -- the ID names a key may keep; any other key is stored as other_<n>, so a key can never carry personal data
  known constant text[] := array['appointment_id', 'automation_id', 'booking_id', 'call_id', 'callback_id', 'conversation_id',
    'customer_id', 'event_id', 'external_call_id', 'file_id', 'followup_task_id', 'invitation_id', 'lead_id', 'location_id',
    'message_id', 'phone_number_id', 'provider_call_id', 'provider_event_id', 'provider_message_id', 'record_id', 'resource_id',
    'service_id', 'staff_id', 'task_id', 'template_id', 'user_id', 'work_item_id'];
  -- reason codes: <thing>_id, <thing>_ids or <thing>_other_business for a known thing, or one of the general codes
  things constant text := 'appointment|automation|booking|call|callback|conversation|crew_staff|customer|destination|event|'
    || 'external_call|file|followup_task|invitation|lead|location|message|number|phone_number|provider_call|provider_event|'
    || 'provider_message|record|resource|sender|service|staff|task|template|user|work_item';
  codes constant text[] := array['business_mismatch', 'envelope_mismatch', 'provider_mapping_mismatch'];
  f text := v_in ->> 'function'; r text := v_in ->> 'reason';
begin
  if jsonb_typeof(v_in -> 'ids') = 'object' then
    for k, v in select key, value from jsonb_each(v_in -> 'ids') order by key loop
      exit when n >= 10;
      continue when k !~ '^[a-z][a-z0-9_]{0,40}$';
      if not (k = any (known)) then o := o + 1; k := 'other_' || o; end if;
      s := case when jsonb_typeof(v) = 'string' then v #>> '{}' end;
      -- the one accepted ID format is a UUID: every record ID, and every provider ID the callers pass (Telnyx event and
      -- message IDs, Vapi call IDs). Anything else (a name, even with a number on the end such as Alice-1, a phone
      -- number, an email, free text) is stored as "redacted". A new provider format is added here, as an exact shape
      -- with a test, only when a caller needs it.
      v_ids := v_ids || jsonb_build_object(k, case when s ~ u then lower(s) else 'redacted' end);
      n := n + 1;
    end loop;
  end if;
  return jsonb_build_object(
    -- codes only, never free text (PRV-7): a function is kept when it names a real database function (an n8n or edge
    -- adapter names the database function it called); a reason when it is a known code; else unknown or unspecified
    'function', case when f ~ '^[a-z_][a-z0-9_]{0,62}$' and exists (select 1 from pg_catalog.pg_proc p where p.proname = f)
                     then f else 'unknown' end,
    'reason', case when r ~ '^[a-z][a-z0-9_]{0,60}$' and (r = any (codes) or r ~ ('^(' || things || ')(_ids?|_other_business)$'))
                   then r else 'unspecified' end,
    'actor_kind', case when v_in ->> 'actor_kind' in ('member', 'call', 'link', 'webhook', 'worker', 'api_key', 'scheduler', 'service')
                       then v_in ->> 'actor_kind' else 'service' end,
    'business_id', case when v_in ->> 'business_id' ~ u then lower(v_in ->> 'business_id') end,
    'other_business_id', case when v_in ->> 'other_business_id' ~ u then lower(v_in ->> 'other_business_id') end,
    'ids', v_ids);
end $$;
revoke all on function public.zella_tenant_mismatch_clean(jsonb) from public, anon, authenticated;
grant execute on function public.zella_tenant_mismatch_clean(jsonb) to service_role;

-- Record one refusal and raise the one grouped alert. Call it outside the refused work (see the header).
create or replace function public.zella_record_tenant_mismatch(p jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare c jsonb := public.zella_tenant_mismatch_clean(p); v_id uuid := gen_random_uuid(); v_alert uuid;
begin
  v_alert := public.zella_platform_alert('tenant_mismatch', 'A cross-business request was refused',
    (c ->> 'function') || ': ' || (c ->> 'reason'), 'urgent', null, 'tenant_mismatch',
    jsonb_build_object('last_id', v_id, 'last_function', c ->> 'function', 'last_reason', c ->> 'reason'));
  insert into public.tenant_mismatches (id, scope, trusted_business_id, other_business_id, actor_kind, function_name, reason, ids, alert_id)
  values (v_id, case when c ->> 'business_id' is null then 'platform' else 'business' end, (c ->> 'business_id')::uuid,
          (c ->> 'other_business_id')::uuid, c ->> 'actor_kind', c ->> 'function', c ->> 'reason', c -> 'ids', v_alert);
  return v_id;
end $$;
revoke all on function public.zella_record_tenant_mismatch(jsonb) from public, anon, authenticated;
grant execute on function public.zella_record_tenant_mismatch(jsonb) to service_role;

-- Refuse with the existing convention (message prefix TENANT_MISMATCH, errcode 23514) and the sanitized details.
-- It only raises and writes nothing (only zella_record_tenant_mismatch writes). Guard triggers are security definer
-- functions and call it as their owner, so signed in people get no grant (SEC-6).
create or replace function public.zella_refuse_tenant_mismatch(p jsonb)
returns void language plpgsql security definer set search_path = public as $$
declare
  c jsonb := public.zella_tenant_mismatch_clean(p);
  v_claims text := nullif(current_setting('request.jwt.claims', true), '');
  v_role text := coalesce(current_setting('role', true), 'none');   -- the caller's role (current_user is this owner)
begin
  -- fail closed (SEC-14): the other business and its record IDs go into the error only for a trusted server context,
  -- the service role (its role or its JWT role) or a direct database session with no request at all (workers,
  -- migrations); everyone else, a signed in member or an anonymous request, gets them removed. The entry point that
  -- catches the refusal records the full context it gave here, not this detail.
  if not (v_role = 'service_role'
          or (v_claims is not null and v_claims::jsonb ->> 'role' = 'service_role')
          or (v_claims is null and v_role = 'none' and session_user not in ('authenticator', 'anon', 'authenticated'))) then
    c := c - 'other_business_id' - 'ids';
  end if;
  raise exception 'TENANT_MISMATCH: %', c ->> 'reason' using errcode = '23514', detail = c::text;
end $$;
revoke all on function public.zella_refuse_tenant_mismatch(jsonb) from public, anon, authenticated;
grant execute on function public.zella_refuse_tenant_mismatch(jsonb) to service_role;

commit;
