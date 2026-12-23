-- a planted fault for tests/lib/plant.sh (isolated copies only): anyone signed in manages any business
create or replace function public.zella_can_manage(p_business_id uuid) returns boolean
language sql stable security definer set search_path = public as $$ select auth.uid() is not null $$;
