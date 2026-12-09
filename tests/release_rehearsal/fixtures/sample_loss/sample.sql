-- Fixture sample data (D-134) for the empty base: its own two tables, two businesses' rows. Fake values only (SEC-4).
-- sample businesses: 5a5a0000-0000-4000-8000-00000000000a 5a5a0000-0000-4000-8000-00000000000b
-- sample rows: public.businesses=2 public.customers=2
-- sample row ids: public.businesses=5a5a0000-0000-4000-8000-00000000000a public.businesses=5a5a0000-0000-4000-8000-00000000000b public.customers=5a5a0000-0000-4000-8000-0000000000a1 public.customers=5a5a0000-0000-4000-8000-0000000000b1
create table public.businesses (id uuid primary key, name text not null);
create table public.customers (id uuid primary key, business_id uuid not null references public.businesses (id), phone text, name text);
insert into public.businesses values ('5a5a0000-0000-4000-8000-00000000000a', 'Sample A'), ('5a5a0000-0000-4000-8000-00000000000b', 'Sample B');
insert into public.customers values
  ('5a5a0000-0000-4000-8000-0000000000a1', '5a5a0000-0000-4000-8000-00000000000a', '+15555550111', 'Ana Sample'),
  ('5a5a0000-0000-4000-8000-0000000000b1', '5a5a0000-0000-4000-8000-00000000000b', '+15555550121', 'Ben Sample');
