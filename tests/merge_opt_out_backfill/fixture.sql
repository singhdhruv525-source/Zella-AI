-- Merges made BEFORE sql/zella_merge_keeps_opt_out.sql, with production's own zella_merge_customers (08ab5747), for
-- tests/merge_opt_out_backfill/run.sh. ISOLATED database only; made up data (SEC-4). Each statement is its own
-- transaction, so each merge has its own time. Business A (…a1, owner …e1) and business B (…a2, owner …e2).
--   S1 the dropped record opted out (3 days ago), the kept one opted in later (2 days ago)      -> carry, from D1
--   S2 the kept record opted out (3 days ago), the dropped one opted in later (2 days ago)      -> carry, from K2
--   S3 as S1, then a START recorded for K3 after the merge (a later choice)                     -> nothing
--   S4 both opted in                                                                           -> nothing
--   S5 the dropped record's opt-in dated tomorrow (future-dated), the kept one opted out        -> mark it, no carry
--   S6 as S1, in business B                                                                    -> carry in B only
--   S7 known limit: the dropped record opted out on its number only; production's merge clears that number and K7
--      has its own: nothing is carried (DEPLOY_ORDER.md, the file's KNOWN LIMITS)
--   T  one customer absorbs two records (the backend review of bba58d3e): DC2 opted out (3 days ago), KC1 opted in
--      (2 days ago); DC2 merged into KC1; then DC3 opts in and is merged into KC1 too   -> carry at each merge (from DC2,
--      then from KC1, whose state at the second merge is the first carry); KC1 reads opted out, as #728's merge leaves it
--   V  as T, with DD3's opt-in dated tomorrow (future-dated)                            -> carry from DD2 at the first
--      merge, DD3's opt-in marked at the second; KD1 reads opted out
--   X  a row in business A planted with merged_from naming B's dropped record D6, dated tomorrow -> never touched
\set ON_ERROR_STOP on
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('b7280000-0000-0000-0000-0000000000a1', 'Backfill A', 'UTC', true, 'active'),
  ('b7280000-0000-0000-0000-0000000000a2', 'Backfill B', 'UTC', true, 'active');
insert into auth.users (id, email, email_confirmed_at) values
  ('b7280000-0000-0000-0000-0000000000e1', 'owner-a@backfill.test', now()), ('b7280000-0000-0000-0000-0000000000e2', 'owner-b@backfill.test', now());
insert into public.profiles (id) values ('b7280000-0000-0000-0000-0000000000e1'), ('b7280000-0000-0000-0000-0000000000e2') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values
  ('b7280000-0000-0000-0000-0000000000a1', 'b7280000-0000-0000-0000-0000000000e1', 'owner', 'active'),
  ('b7280000-0000-0000-0000-0000000000a2', 'b7280000-0000-0000-0000-0000000000e2', 'owner', 'active');
-- customers: K<n> = …0<n>1 (kept), D<n> = …0<n>2 (dropped); S6 in business B
insert into public.customers (id, business_id, first_name, status, phone)
select ('b7280000-0000-0000-0000-0000000000' || n || k)::uuid,
       case when n = '6' then 'b7280000-0000-0000-0000-0000000000a2'::uuid else 'b7280000-0000-0000-0000-0000000000a1'::uuid end,
       case k when '1' then 'Kept ' else 'Dropped ' end || n, 'active', '+1555555' || n || k || '00'
  from unnest(array['1','2','3','4','5','6','7']) n cross join unnest(array['1','2']) k;
-- T and V: a kept record and two dropped ones each (KC1, DC2, DC3; KD1, DD2, DD3), in business A
insert into public.customers (id, business_id, first_name, status, phone)
select ('b7280000-0000-0000-0000-0000000000' || n || k)::uuid, 'b7280000-0000-0000-0000-0000000000a1'::uuid,
       case k when '1' then 'Kept ' else 'Dropped ' end || upper(n) || k, 'active', '+1555556' || case n when 'c' then '8' else '9' end || k || '00'
  from unnest(array['c','d']) n cross join unnest(array['1','2','3']) k;
create function pg_temp.c(p_cust text, p_status text, p_at timestamptz) returns void language sql as $$
  insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, recorded_at)
  select x.business_id, x.id, 'sms', 'marketing', p_status, 'staff', p_at from public.customers x where x.id = ('b7280000-0000-0000-0000-0000000000' || p_cust)::uuid
$$;
select pg_temp.c('12', 'opted_out', now() - interval '3 days'), pg_temp.c('11', 'opted_in', now() - interval '2 days');
select pg_temp.c('21', 'opted_out', now() - interval '3 days'), pg_temp.c('22', 'opted_in', now() - interval '2 days');
select pg_temp.c('32', 'opted_out', now() - interval '3 days'), pg_temp.c('31', 'opted_in', now() - interval '2 days');
select pg_temp.c('42', 'opted_in', now() - interval '3 days'), pg_temp.c('41', 'opted_in', now() - interval '2 days');
select pg_temp.c('51', 'opted_out', now() - interval '3 days'), pg_temp.c('52', 'opted_in', now() + interval '1 day');
select pg_temp.c('62', 'opted_out', now() - interval '3 days'), pg_temp.c('61', 'opted_in', now() - interval '2 days');
select pg_temp.c('71', 'opted_in', now() - interval '2 days');
select pg_temp.c('c2', 'opted_out', now() - interval '3 days'), pg_temp.c('c1', 'opted_in', now() - interval '2 days');
select pg_temp.c('d2', 'opted_out', now() - interval '3 days'), pg_temp.c('d1', 'opted_in', now() - interval '2 days');
select pg_temp.c('d3', 'opted_in', now() + interval '1 day');   -- V: DD3's opt-in, dated tomorrow
insert into public.contact_consents (business_id, phone_digits, channel, purpose, status, source, recorded_at)
values ('b7280000-0000-0000-0000-0000000000a1', public.zella_digits('+15555557200'), 'sms', 'marketing', 'opted_out', 'staff', now() - interval '3 days');
create function pg_temp.merge(p_business text, p_user text, p_keep text, p_drop text) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', ('b7280000-0000-0000-0000-0000000000' || p_user), 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  v := public.zella_merge_customers(('b7280000-0000-0000-0000-0000000000' || p_business)::uuid,
                                    ('b7280000-0000-0000-0000-0000000000' || p_keep)::uuid, ('b7280000-0000-0000-0000-0000000000' || p_drop)::uuid);
  execute 'reset role';
  perform set_config('request.jwt.claims', '', true);
  return v;
end $$;
select pg_temp.merge('a1', 'e1', '11', '12');
select pg_temp.merge('a1', 'e1', '21', '22');
select pg_temp.merge('a1', 'e1', '31', '32');
select pg_temp.c('31', 'opted_in', clock_timestamp());   -- S3: a START after the merge
select pg_temp.merge('a1', 'e1', '41', '42');
select pg_temp.merge('a1', 'e1', '51', '52');
select pg_temp.merge('a2', 'e2', '61', '62');
select pg_temp.merge('a1', 'e1', '71', '72');
select pg_temp.merge('a1', 'e1', 'c1', 'c2');                  -- T: DC2 into KC1
select pg_temp.c('c3', 'opted_in', clock_timestamp());          -- T: DC3 opts in after the first merge
select pg_temp.merge('a1', 'e1', 'c1', 'c3');                  -- T: DC3 into KC1
select pg_temp.merge('a1', 'e1', 'd1', 'd2');                  -- V: DD2 into KD1
select pg_temp.merge('a1', 'e1', 'd1', 'd3');                  -- V: DD3 (opted in tomorrow) into KD1
-- X: planted in business A, naming business B's dropped record (D6)
insert into public.contact_consents (business_id, customer_id, channel, purpose, status, source, evidence, recorded_at)
values ('b7280000-0000-0000-0000-0000000000a1', 'b7280000-0000-0000-0000-000000000041', 'email', 'marketing', 'opted_in', 'staff',
        '{"merged_from": "b7280000-0000-0000-0000-000000000062"}', now() + interval '1 day');
select 'FIXTURE OK';
