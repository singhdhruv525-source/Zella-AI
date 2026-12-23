-- a planted fault for tests/lib/plant.sh (isolated copies only): Nova gets a pack limit again and Core's is gone
set session_replication_role = replica;
update public.pricing_plan_limits set unlimited = false, value = 1500 where catalog_version = 'v12' and plan_code = 'plan_nova' and limit_key = 'pack_minutes_per_month_max';
update public.pricing_plan_limits set unlimited = true, value = null where catalog_version = 'v12' and plan_code = 'plan_core' and limit_key = 'pack_minutes_per_month_max';
