-- Fixture sample data (D-134) for the empty base, with a timestamptz value. Fake values only (SEC-4).
-- sample businesses: 5a5a0000-0000-4000-8000-00000000000a 5a5a0000-0000-4000-8000-00000000000b
-- sample rows: public.businesses=2 public.customers=2
-- sample row ids: public.businesses=5a5a0000-0000-4000-8000-00000000000a public.businesses=5a5a0000-0000-4000-8000-00000000000b public.customers=5a5a0000-0000-4000-8000-0000000000a1 public.customers=5a5a0000-0000-4000-8000-0000000000b1
create table public.businesses (id uuid primary key, name text not null);
create table public.customers (id uuid primary key, business_id uuid not null references public.businesses (id), name text, created_at timestamptz not null);
insert into public.businesses values ('5a5a0000-0000-4000-8000-00000000000a', 'Sample A'), ('5a5a0000-0000-4000-8000-00000000000b', 'Sample B');
insert into public.customers values
  ('5a5a0000-0000-4000-8000-0000000000a1', '5a5a0000-0000-4000-8000-00000000000a', 'Ana Sample', '2027-01-09 15:00+00'),
  ('5a5a0000-0000-4000-8000-0000000000b1', '5a5a0000-0000-4000-8000-00000000000b', 'Ben Sample', '2027-01-09 16:00+00');
