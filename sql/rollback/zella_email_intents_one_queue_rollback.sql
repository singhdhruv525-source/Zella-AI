-- Rollback of sql/zella_email_intents_one_queue.sql: location_email_intents comes back exactly as
-- sql/zella_location_emails.sql made it, the named intents (people set) move back into it with their status, the
-- billing queue's checks and claim are restored exactly, and the location claim and done functions come back from the
-- archive. Refuses (ROLLBACK_DRIFT) if a function that file made has changed since. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this rollback at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
-- businesses carries the voice and call path: wait at most 2 seconds for a lock on it, then stop, changing
-- nothing (AI-12, REL-1); run it again at a quiet moment
set local lock_timeout = '2s';

do $$
declare s text;
  mine constant jsonb := '{
    "public.zella_billing_email_claim(integer)": "35e78a1eb480b1b820a4a96a829fdbb8",
    "public.zella_location_email(uuid,text,text,jsonb,jsonb)": "2f762f4fbd32d782fb34bd9ab2c394ea",
    "public.zella_location_email_people_trg()": "0753c49b8ec2419d08543e22ff394b70",
    "public.zella_location_email_requeue(uuid,uuid,text)": "334c35a0ee5efa7c3aef9b21d19eb8c4"
  }';
begin
  if not exists (select 1 from public.zella_function_archive where migration = 'zella_email_intents_one_queue') then return; end if;   -- already rolled back
  for s in select jsonb_object_keys(mine) loop
    if md5(pg_get_functiondef(s::regprocedure)) <> mine ->> s then raise exception 'ROLLBACK_DRIFT: % has changed since zella_email_intents_one_queue.sql', s; end if;
  end loop;
  lock table public.billing_email_intents in access exclusive mode;
  create table public.location_email_intents (
    id uuid primary key default gen_random_uuid(),
    business_id uuid not null references public.businesses (id) on delete cascade,
    code text not null check (code ~ '^(P[0-9]{1,2}|S7)$'),
    dedupe_key text not null check (dedupe_key ~ '^email:(P[0-9]{1,2}|S7):.+' and length(dedupe_key) <= 250),
    data jsonb not null default '{}'::jsonb,
    people jsonb not null check (jsonb_typeof(people) = 'array' and jsonb_array_length(people) between 1 and 50),
    status text not null default 'pending' check (status in ('pending', 'claimed', 'queued', 'held')),
    error text check (error is null or length(error) <= 300),
    claimed_at timestamptz,
    queued_at timestamptz,
    created_at timestamptz not null default now(),
    unique (business_id, dedupe_key)
  );
  comment on table public.location_email_intents is 'Zella Voice location and number emails waiting to be written into the platform outbox (sql/zella_location_emails.sql)';
  create index location_email_intents_due_idx on public.location_email_intents (created_at) where status in ('pending', 'claimed');
  alter table public.location_email_intents enable row level security;
  revoke all on table public.location_email_intents from public, anon, authenticated;
  insert into public.location_email_intents (id, business_id, code, dedupe_key, data, people, status, error, claimed_at, queued_at, created_at)
  select id, business_id, code, dedupe_key, data, people, status, left(error, 300), claimed_at, queued_at, created_at from public.billing_email_intents where people is not null;
  delete from public.billing_email_intents where people is not null;
  alter table public.billing_email_intents drop constraint billing_email_intents_people_check;
  alter table public.billing_email_intents drop column people;
  alter table public.billing_email_intents drop constraint billing_email_intents_code_check;
  alter table public.billing_email_intents add constraint billing_email_intents_code_check check (code ~ '^[A-I][0-9]{1,2}$');
  alter table public.billing_email_intents drop constraint billing_email_intents_dedupe_key_check;
  alter table public.billing_email_intents add constraint billing_email_intents_dedupe_key_check check (dedupe_key ~ '^email:[A-I][0-9]{1,2}:');
  drop function public.zella_billing_email_claim(integer);
  for s in select signature from public.zella_function_archive where migration = 'zella_email_intents_one_queue' order by signature loop
    execute (select definition from public.zella_function_archive where migration = 'zella_email_intents_one_queue' and signature = s);
  end loop;
  revoke execute on function public.zella_billing_email_claim(integer) from public, anon, authenticated;
  grant execute on function public.zella_billing_email_claim(integer) to service_role;
  revoke all on function public.zella_location_email_claim(integer), public.zella_location_email_done(uuid, text, text) from public, anon, authenticated;
  grant execute on function public.zella_location_email_claim(integer), public.zella_location_email_done(uuid, text, text) to service_role;
  delete from public.zella_function_archive where migration = 'zella_email_intents_one_queue';
end $$;
commit;
