-- a planted fault for tests/lib/plant.sh (isolated copies only): the server can claim a reminder without its envelope again
grant execute on function public.zella_claim_reminders(integer, text) to service_role;
