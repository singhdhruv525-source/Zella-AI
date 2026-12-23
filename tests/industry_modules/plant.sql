-- a planted fault for tests/lib/plant.sh (isolated copies only): the server can't read which businesses use a module
revoke select on public.business_modules from service_role;
