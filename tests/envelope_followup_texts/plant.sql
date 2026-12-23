-- a planted fault for tests/lib/plant.sh (isolated copies only): the server can claim a text without its envelope again
grant execute on function public.zella_claim_followup_tasks(integer, text[]) to service_role;
