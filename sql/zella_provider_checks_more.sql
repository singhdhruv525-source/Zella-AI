-- Zella Voice: health checks for more outside services, and the monthly bills the owners type in (the Providers page,
-- owner, 16 Dec 2026: "Everything should exist").
-- Before: zella_record_provider_check() accepts only telnyx, vapi and resend, and zella_claim_provider_checks() hands
-- only those three to the Connection Tests workflow (n8n). Costs are tracked only for voice (zella_voice_usage).
-- After:
--   1. zella_record_provider_check() also accepts stripe, cartesia, elevenlabs, anthropic and n8n. Stripe, Cartesia and
--      ElevenLabs are checked by the owner-provision-business action provider_check (their keys are Supabase secrets),
--      and n8n by the same action through n8n's own API (N8N_API_KEY); Anthropic by the Connection Tests workflow (its
--      key is an n8n credential).
--   2. zella_claim_provider_checks() also hands out anthropic (the workflow's own check). The three the server checks are
--      never handed to the workflow.
--   Both are one exact text change made on the live definition (nothing retyped). Each function must be production's
--   version (16 Dec 2026, read only) or this file's, otherwise VERSION_MISMATCH and nothing changes. The versions
--   replaced are archived in zella_function_archive for the exact rollback.
--   3. provider_bills: one row per outside service and month, the bill a Zella Voice owner typed in for a service whose
--      cost Zella Voice doesn't track. Server only (row security on, no policies, no grants to signed in people).
--   4. zella_provider_bill_set(actor, provider, month, amount_cents, currency, note): either Zella Voice owner (the same
--      approver check as zella_provider_rate_add); the month is its first day; 0 to $1,000,000; one of the price
--      currencies; a note up to 200 characters. Sets or replaces that month's bill. Audited as billing.provider_bill_set
--      with the old and the new row, in the same transaction.
--   5. zella_provider_bills(actor, month): that month's bills, for the same two owners.
--   Both are called by the owner-provision-business function only (service role), which passes the signed in admin.
-- Nothing is sent anywhere (NN-3). Checks only run while provider_checks_live is on (off in production).
-- Safe to run twice. Needs the owner's approval before production (NN-4).
-- Rollback: sql/rollback/zella_provider_checks_more_rollback.sql (the two functions back exactly; the two new functions
-- dropped; provider_bills and any provider_health rows are kept, DB-4).
-- Tests: tests/provider_checks_more/run.sh. Verify:
--   select md5(pg_get_functiondef('public.zella_record_provider_check(text,boolean,text)'::regprocedure));  -- 24b0012d34c008cd332d64cd2a6a2a68
--   select md5(pg_get_functiondef('public.zella_claim_provider_checks(integer)'::regprocedure));            -- 76b861f076df11ff157d51748e5b1161
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare d text; n integer; r record;
begin
  if to_regprocedure('public.zella_platform_is_approver(uuid)') is null
     or to_regprocedure('public.zella_actor_audit(uuid,text,text,uuid,uuid,jsonb,jsonb)') is null then
    raise exception 'VERSION_MISMATCH: needs zella_platform_is_approver and zella_actor_audit';
  end if;
  if to_regclass('public.provider_bills') is not null and not exists (select 1 from information_schema.columns
       where table_schema = 'public' and table_name = 'provider_bills' and column_name = 'amount_cents') then
    raise exception 'VERSION_MISMATCH: a different provider_bills table already exists';
  end if;
  for r in select * from (values
      ('public.zella_record_provider_check(text,boolean,text)', 'a1e326e19d39c53ea4d742e913afd203', '24b0012d34c008cd332d64cd2a6a2a68',
       'if p_provider not in (''telnyx'', ''vapi'', ''resend'') then',
       'if p_provider not in (''telnyx'', ''vapi'', ''resend'', ''stripe'', ''cartesia'', ''elevenlabs'', ''anthropic'', ''n8n'') then'),
      ('public.zella_claim_provider_checks(integer)', '42a5d0a4d4b45d42336e8e1865c33dac', '76b861f076df11ff157d51748e5b1161',
       'foreach p in array array[''telnyx'', ''vapi'', ''resend''] loop',
       'foreach p in array array[''telnyx'', ''vapi'', ''resend'', ''anthropic''] loop')
    ) v(sig, old_md5, new_md5, old_text, new_text)
  loop
    if to_regprocedure(r.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', r.sig; end if;
    d := pg_get_functiondef(r.sig::regprocedure);
    continue when md5(d) = r.new_md5;   -- already this file's version
    if md5(d) <> r.old_md5 then raise exception 'VERSION_MISMATCH: % is not the version this file was written for', r.sig; end if;
    n := (length(d) - length(replace(d, r.old_text, ''))) / length(r.old_text);
    if n <> 1 then raise exception 'VERSION_MISMATCH: % has the text to change % times, not once', r.sig, n; end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5)
    values ('zella_provider_checks_more', r.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    execute replace(d, r.old_text, r.new_text);
    if md5(pg_get_functiondef(r.sig::regprocedure)) <> r.new_md5 then raise exception 'VERSION_MISMATCH: % came out different', r.sig; end if;
  end loop;
end $$;

create table if not exists public.provider_bills (
  id uuid primary key default gen_random_uuid(),
  provider text not null check (provider in ('supabase', 'telnyx', 'vapi', 'deepgram', 'anthropic', 'cartesia', 'elevenlabs',
    'stripe', 'resend', 'n8n', 'google', 'microsoft', 'google-business', 'google-ads', 'meta', 'shopify')),
  month date not null check (month = date_trunc('month', month)::date),
  amount_cents bigint not null check (amount_cents between 0 and 100000000),
  currency text not null default 'USD' check (currency in ('USD', 'CAD', 'GBP', 'EUR', 'AUD')),
  note text check (note is null or length(note) <= 200),
  set_by uuid,
  set_at timestamptz not null default now(),
  unique (provider, month)
);
alter table public.provider_bills enable row level security;
revoke all on table public.provider_bills from public, anon, authenticated;
grant all on table public.provider_bills to service_role;

create or replace function public.zella_provider_bill_set(p_actor uuid, p_provider text, p_month date, p_amount_cents bigint,
  p_currency text default 'USD', p_note text default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare v_before public.provider_bills; v public.provider_bills; v_month date;
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  if p_provider is null or p_provider not in ('supabase', 'telnyx', 'vapi', 'deepgram', 'anthropic', 'cartesia', 'elevenlabs',
      'stripe', 'resend', 'n8n', 'google', 'microsoft', 'google-business', 'google-ads', 'meta', 'shopify') then
    raise exception 'INVALID_PROVIDER';
  end if;
  if p_month is null or p_month <> date_trunc('month', p_month)::date then raise exception 'INVALID_MONTH'; end if;
  v_month := p_month;
  if p_amount_cents is null or p_amount_cents < 0 or p_amount_cents > 100000000 then raise exception 'INVALID_AMOUNT'; end if;
  if coalesce(p_currency, 'USD') not in ('USD', 'CAD', 'GBP', 'EUR', 'AUD') then raise exception 'INVALID_CURRENCY'; end if;
  if length(btrim(coalesce(p_note, ''))) > 200 then raise exception 'NOTE_TOO_LONG'; end if;
  select * into v_before from public.provider_bills where provider = p_provider and month = v_month for update;
  insert into public.provider_bills (provider, month, amount_cents, currency, note, set_by, set_at)
  values (p_provider, v_month, p_amount_cents, coalesce(p_currency, 'USD'), nullif(btrim(coalesce(p_note, '')), ''), p_actor, now())
  on conflict (provider, month) do update set amount_cents = excluded.amount_cents, currency = excluded.currency,
    note = excluded.note, set_by = excluded.set_by, set_at = excluded.set_at
  returning * into v;
  perform public.zella_actor_audit(p_actor, 'billing.provider_bill_set', 'provider_bill', v.id, null,
    case when v_before.id is null then null else to_jsonb(v_before) end, to_jsonb(v));
  return to_jsonb(v);
end $$;

create or replace function public.zella_provider_bills(p_actor uuid, p_month date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not public.zella_platform_is_approver(p_actor) then raise exception 'APPROVER_REQUIRED'; end if;
  if p_month is null or p_month <> date_trunc('month', p_month)::date then raise exception 'INVALID_MONTH'; end if;
  return jsonb_build_object('month', p_month, 'rows', coalesce((
    select jsonb_agg(jsonb_build_object('provider', b.provider, 'amount_cents', b.amount_cents, 'currency', b.currency,
             'note', b.note, 'set_at', b.set_at) order by b.provider)
      from public.provider_bills b where b.month = p_month), '[]'::jsonb));
end $$;

revoke all on function public.zella_provider_bill_set(uuid, text, date, bigint, text, text), public.zella_provider_bills(uuid, date)
  from public, anon, authenticated;
grant execute on function public.zella_provider_bill_set(uuid, text, date, bigint, text, text), public.zella_provider_bills(uuid, date)
  to service_role;

commit;
