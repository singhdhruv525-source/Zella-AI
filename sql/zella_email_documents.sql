-- Zella Voice: our own documents (owner decision MA4): receipts with no Stripe invoice, plan change confirmations and
-- location change confirmations (the email review's PDF list, items 1, 4 and 5), as a printable US Letter page behind a
-- signed link that opens one document of one business and expires after 7 days (SEC-16). No PDF library (ARC-10): the
-- page prints or saves as PDF in the browser. Emails link to it and never attach it. Stripe's own PDF stays the link for
-- invoices and credit notes. Amounts are copied from stored integer cents (DB-11) and never worked out again; dates are
-- written on the business's clock in American style (AA21, AA27). No customer data in any document (COM-5).
-- Purpose:
--   1. business_documents: one row per document (tenant owned, row security on, read by its owners, admins and managers
--      only); its facts are fixed when it is made. business_document_links: the signed links, stored as a SHA-256 hash
--      of a 64 character random code (the code itself only ever exists in the email), bound to one document and its
--      business by a composite key (TEN-5), with an expiry.
--   2. zella_document_create (server only): one document per business, kind and source (safe to call twice).
--      zella_document_link_url (server only): a fresh link for one document, or null while no link address is set
--      (platform setting document_link_base_url, else app_base_url + /documents).
--      zella_document_link_new (signed in owners, admins and managers of that document's business): a fresh link, from
--      the app, after the email's link expired.
--      zella_document_open (server only, called by the document-link edge function): the document for a link that is
--      for exactly this document and not expired; anything else is refused with one answer (LINK_INVALID), an expired
--      link with LINK_EXPIRED.
--   3. The emails that link a document (a trigger before the intent is queued, in the event's transaction): E11 (an
--      extra location or number added: plan change confirmation, the charge from the paid invoice's stored amount) and
--      P7 (a location closed: location change confirmation). Receipts: zella_document_create's call point is ready; the
--      paid pack and setup fee payment paths don't call it yet.
-- Who can do what after it: owners, admins and managers of a business can read its documents and ask for a fresh link
-- (zella_document_link_new); nobody else, and no one through a document of another business. Links are opened only
-- through the edge function (server key), rate limited per address and per link.
-- Dependencies: sql/zella_email_must.sql, sql/zella_location_number_billing.sql, sql/zella_location_emails.sql (built,
-- not applied). Version guard (DB-3): each new function absent or this file's. Safe to run twice (DB-2).
-- Verify: tests/email_system/documents.sh, web/tests/businessDocuments.test.mjs, document-link/logic_test.ts.
-- Rollback: sql/rollback/zella_email_documents_rollback.sql (exact; refused once a document exists).
-- Needs the owner's approval before production (NN-4). Nothing is sent from here.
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
declare s text;
  known constant jsonb := '{

  }';
  owned constant jsonb := '{
    "public.zella_document_create(uuid,text,text,jsonb)": "1071761f16ca4a8c447a0509a6bc88de",
    "public.zella_document_email_trg()": "2eed35de4bc1e045acb86e38e8a4e1b5",
    "public.zella_document_link_new(uuid)": "b5c104da9a9995667d53bb8cb86cd18d",
    "public.zella_document_link_url(uuid,uuid)": "f4c3aac23891995b06ccca854f31f13e",
    "public.zella_document_open(uuid,text)": "79459c70c0c306bf5acb88ffa1f049de"
  }';
begin
  if to_regprocedure('public.zella_business_email(uuid,text,text,jsonb,jsonb)') is null or to_regprocedure('public.zella_extra_monthly_total(uuid)') is null then
    raise exception 'VERSION_MISMATCH: apply sql/zella_location_number_billing.sql and sql/zella_email_must.sql first';
  end if;
  for s in select jsonb_object_keys(owned) loop
    if to_regprocedure(s) is not null and md5(pg_get_functiondef(s::regprocedure)) <> owned ->> s then
      raise exception 'VERSION_MISMATCH: % is not the version this file makes', s;
    end if;
  end loop;
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 1. Documents and their links
-- ---------------------------------------------------------------------------------------------------------------
create sequence if not exists public.business_document_ref_seq;
create table if not exists public.business_documents (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null references public.businesses (id) on delete cascade,
  kind text not null check (kind in ('receipt', 'plan_change', 'location_change')),
  ref text not null check (ref ~ '^(RC|PC|LC) [0-9]{4} [0-9]{4,}$'),
  source text not null check (length(source) between 3 and 200),
  facts jsonb not null check (jsonb_typeof(facts) = 'object'),
  created_at timestamptz not null default now(),
  unique (business_id, kind, source),
  unique (id, business_id)
);
comment on table public.business_documents is 'Zella Voice receipts and confirmations behind signed links; facts fixed when made, amounts in cents (sql/zella_email_documents.sql)';
alter table public.business_documents enable row level security;
revoke all on table public.business_documents from public, anon, authenticated;
grant select on table public.business_documents to authenticated;
drop policy if exists business_documents_read on public.business_documents;
create policy business_documents_read on public.business_documents for select to authenticated using (public.zella_has_role(business_id, array['owner', 'admin', 'manager']));
create index if not exists business_documents_business_idx on public.business_documents (business_id, created_at desc);

create table if not exists public.business_document_links (
  id uuid primary key default gen_random_uuid(),
  business_id uuid not null,
  document_id uuid not null,
  token_hash text not null unique check (token_hash ~ '^[0-9a-f]{64}$'),
  expires_at timestamptz not null,
  created_by uuid,
  opened_count integer not null default 0,
  last_opened_at timestamptz,
  created_at timestamptz not null default now(),
  foreign key (document_id, business_id) references public.business_documents (id, business_id) on delete cascade
);
comment on table public.business_document_links is 'Zella Voice signed document links: SHA-256 of the code only, one document of one business, 7 days (sql/zella_email_documents.sql)';
alter table public.business_document_links enable row level security;
revoke all on table public.business_document_links from public, anon, authenticated;
create index if not exists business_document_links_document_idx on public.business_document_links (document_id, business_id);
create index if not exists business_document_links_expiry_idx on public.business_document_links (expires_at);

-- ---------------------------------------------------------------------------------------------------------------
-- 2. Making, linking and opening a document
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_document_create(p_business uuid, p_kind text, p_source text, p_facts jsonb)
returns uuid language plpgsql security definer set search_path = public as $$
declare v uuid; v_year text; v_n text;
begin
  if p_business is null or p_kind not in ('receipt', 'plan_change', 'location_change') or p_facts is null or jsonb_typeof(p_facts) <> 'object' then raise exception 'BAD_INPUT'; end if;
  select id into v from public.business_documents where business_id = p_business and kind = p_kind and source = p_source;
  if v is not null then return v; end if;
  v_year := to_char(now() at time zone coalesce((select z.name from public.businesses b join pg_timezone_names z on z.name = b.timezone where b.id = p_business), 'UTC'), 'YYYY');
  v_n := nextval('public.business_document_ref_seq')::text;   -- at least 4 digits, never cut short (lpad truncates)
  insert into public.business_documents (business_id, kind, ref, source, facts)
  values (p_business, p_kind, case p_kind when 'receipt' then 'RC' when 'plan_change' then 'PC' else 'LC' end || ' ' || v_year || ' '
          || lpad(v_n, greatest(4, length(v_n)), '0'), p_source, p_facts)
  on conflict (business_id, kind, source) do nothing returning id into v;
  return coalesce(v, (select id from public.business_documents where business_id = p_business and kind = p_kind and source = p_source));
end $$;

-- a fresh link for one document: a 64 character random code, of which only its SHA-256 is kept; null while no link
-- address is set (the email then points to Settings > Billing instead)
create or replace function public.zella_document_link_url(p_document uuid, p_by uuid default null)
returns text language plpgsql security definer set search_path = public as $$
declare d public.business_documents; v_code text; v_base text;
begin
  select * into d from public.business_documents where id = p_document;
  if d.id is null then raise exception 'NOT_FOUND'; end if;
  v_base := coalesce(nullif(trim(public.zella_setting('document_link_base_url', '""'::jsonb) #>> '{}'), ''),
                     nullif(rtrim(trim(public.zella_setting('app_base_url', '""'::jsonb) #>> '{}'), '/'), '') || '/documents');
  if v_base is null or v_base !~ '^https://' then return null; end if;
  v_code := replace(gen_random_uuid()::text, '-', '') || replace(gen_random_uuid()::text, '-', '');
  insert into public.business_document_links (business_id, document_id, token_hash, expires_at, created_by)
  values (d.business_id, d.id, encode(sha256(convert_to(v_code, 'UTF8')), 'hex'), now() + interval '7 days', p_by);
  return v_base || '?d=' || d.id || '&t=' || v_code;
end $$;

-- from the app: a fresh link for a document of the caller's own business (owners, admins and managers)
create or replace function public.zella_document_link_new(p_document uuid)
returns text language plpgsql security definer set search_path = public as $$
declare v_biz uuid := (select business_id from public.business_documents where id = p_document);
begin
  if auth.uid() is null or v_biz is null or not public.zella_has_role(v_biz, array['owner', 'admin', 'manager']) then raise exception 'NOT_ALLOWED'; end if;
  return public.zella_document_link_url(p_document, auth.uid());
end $$;

-- the edge function's lookup: the document for a link made for exactly this document, of the same business, not
-- expired. Tampered, unknown, another business's or another document's link: LINK_INVALID (one answer for all).
create or replace function public.zella_document_open(p_document uuid, p_token text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare k public.business_document_links; d public.business_documents; b public.businesses;
begin
  if p_document is null or coalesce(p_token, '') !~ '^[0-9a-f]{64}$' then raise exception 'LINK_INVALID'; end if;
  select * into k from public.business_document_links where token_hash = encode(sha256(convert_to(p_token, 'UTF8')), 'hex') and document_id = p_document;
  if k.id is null then raise exception 'LINK_INVALID'; end if;
  select * into d from public.business_documents where id = k.document_id and business_id = k.business_id;
  if d.id is null then raise exception 'LINK_INVALID'; end if;
  if k.expires_at <= now() then raise exception 'LINK_EXPIRED'; end if;
  update public.business_document_links set opened_count = opened_count + 1, last_opened_at = now() where id = k.id;
  select * into b from public.businesses where id = d.business_id;
  return jsonb_build_object('kind', d.kind, 'ref', d.ref, 'facts', d.facts,
    'business', jsonb_strip_nulls(jsonb_build_object('name', b.name, 'legalName', b.legal_name,
      'address', nullif(concat_ws(', ', nullif(b.address_line_1, ''), nullif(b.address_line_2, ''), nullif(b.city, ''), nullif(concat_ws(' ', nullif(b.state, ''), nullif(b.postal_code, '')), '')), ''),
      'logoUrl', case when b.logo_url ~ '^https://' then b.logo_url end)),
    'linkExpires', public.zella_business_time_text(d.business_id, k.expires_at, true),
    'legalAddress', nullif(trim(public.zella_setting('legal_postal_address', '""'::jsonb) #>> '{}'), ''));
end $$;

-- ---------------------------------------------------------------------------------------------------------------
-- 3. The emails that link a document: made in the event's transaction, just before its email is queued
-- ---------------------------------------------------------------------------------------------------------------
create or replace function public.zella_document_email_trg() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_src text := split_part(new.dedupe_key, ':', 3); v_doc uuid; v_url text; x public.billing_extra_lines; inv public.billing_invoices;
  l public.locations; h record; v_total bigint; v_line bigint; v_holds jsonb;
begin
  if exists (select 1 from public.billing_email_intents where dedupe_key = new.dedupe_key) then return new; end if;
  begin
    if new.code = 'E11' then
      select * into x from public.billing_extra_lines where id = v_src::uuid and business_id = new.business_id;
      if x.id is null or x.status <> 'active' then return new; end if;
      select * into inv from public.billing_invoices where stripe_invoice_id = x.stripe_invoice_id and business_id = new.business_id;
      v_total := public.zella_extra_monthly_total(new.business_id);
      v_doc := public.zella_document_create(new.business_id, 'plan_change', 'extra_line:' || x.id, jsonb_strip_nulls(jsonb_build_object(
        'what', public.zella_extra_line_label(x), 'monthlyCents', x.price_cents, 'monthlyBeforeCents', v_total - x.price_cents, 'monthlyAfterCents', v_total,
        'chargedCents', inv.amount_paid_minor, 'invoice', inv.number, 'currency', 'USD',
        'periodText', case when inv.period_start is not null then public.zella_business_time_text(new.business_id, inv.period_start, false) || ' to ' || public.zella_business_time_text(new.business_id, inv.period_end, false) end,
        'effective', public.zella_business_time_text(new.business_id, x.activated_at, true), 'confirmed', public.zella_business_time_text(new.business_id, x.confirmed_at, true),
        'confirmedBy', case when x.confirmed_by is not null then public.zella_email_person(new.business_id, x.confirmed_by) end,
        'plan', (select initcap(p.tier) from public.business_plans p where p.business_id = new.business_id order by p.version desc limit 1))));
    elsif new.code = 'P7' then
      select * into l from public.locations where id = v_src::uuid and business_id = new.business_id;
      if l.id is null or l.status <> 'closed' then return new; end if;
      -- each held number with its own date, one line per number (the first, soonest to be released, also as phone and holdUntil)
      select n.e164 as phone, k.held_until into h from public.location_number_holds k join public.business_phone_numbers n on n.id = k.number_id
       where k.location_id = l.id and k.status = 'held' order by k.held_until, n.e164 limit 1;
      select jsonb_agg(jsonb_build_object('phone', public.zella_location_phone_text(n.e164), 'holdUntil', public.zella_business_time_text(new.business_id, k.held_until, false))
                       order by k.held_until, n.e164) into v_holds
        from public.location_number_holds k join public.business_phone_numbers n on n.id = k.number_id where k.location_id = l.id and k.status = 'held';
      -- the location's own fee (its extra location line), never an extra number's line at the same location
      select max(e.price_cents) into v_line from public.billing_extra_lines e
       where e.location_id = l.id and e.business_id = l.business_id and e.kind = 'extra_location' and e.status in ('active', 'ending');
      v_doc := public.zella_document_create(new.business_id, 'location_change', 'location_closed:' || l.id, jsonb_strip_nulls(jsonb_build_object(
        'location', l.name, 'change', 'closed', 'effective', public.zella_business_time_text(new.business_id, coalesce(l.closed_at, now()), true),
        'requestedBy', public.zella_email_person(new.business_id, auth.uid()), 'phone', public.zella_location_phone_text(h.phone),
        'holdUntil', public.zella_business_time_text(new.business_id, h.held_until, false), 'holds', v_holds, 'chargedCents', 0, 'currency', 'USD',
        'monthlyEndingCents', v_line)));
    else
      return new;
    end if;
    v_url := public.zella_document_link_url(v_doc);
    if v_url is not null then new.data := new.data || jsonb_build_object('documentUrl', v_url); end if;
  exception when others then perform public.zella_email_failed(new.business_id, new.code || ': error ' || sqlstate);
  end;
  return new;
end $$;
drop trigger if exists zella_document_email on public.billing_email_intents;
create trigger zella_document_email before insert on public.billing_email_intents for each row when (new.code in ('E11', 'P7'))
  execute function public.zella_document_email_trg();

revoke all on function public.zella_document_create(uuid, text, text, jsonb), public.zella_document_link_url(uuid, uuid), public.zella_document_link_new(uuid),
  public.zella_document_open(uuid, text), public.zella_document_email_trg() from public, anon, authenticated;
grant execute on function public.zella_document_link_new(uuid) to authenticated;
grant execute on function public.zella_document_open(uuid, text) to service_role;

commit;
