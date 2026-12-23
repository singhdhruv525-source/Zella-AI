-- a planted fault for tests/lib/plant.sh (isolated copies only): the server can't read the plan versions
revoke select on public.business_plans from service_role;
