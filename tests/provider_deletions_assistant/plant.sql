-- a planted fault for tests/lib/plant.sh (isolated copies only): the deletion queue takes calls only again
alter table public.provider_deletions drop constraint provider_deletions_object_kind_check;
alter table public.provider_deletions add constraint provider_deletions_object_kind_check check (object_kind = 'call') not valid;
