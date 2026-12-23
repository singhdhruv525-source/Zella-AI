-- a planted fault for tests/lib/plant.sh (isolated copies only): a seat can be set to any state
alter table public.business_members drop constraint business_members_status_check;
