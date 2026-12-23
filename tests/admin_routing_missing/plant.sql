-- a planted fault for tests/lib/plant.sh (isolated copies only): any signed in person reads every business's routing gaps
do $$ begin execute replace(pg_get_functiondef('public.zella_admin_routing_missing(integer,integer)'::regprocedure), 'perform public.zella_admin_require(''businesses.view'');', ''); end $$;
