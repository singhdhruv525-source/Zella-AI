-- a planted fault for tests/lib/plant.sh (isolated copies only): the server can't read the readiness the page shows
revoke execute on function public.zella_business_readiness(uuid) from service_role, public;
