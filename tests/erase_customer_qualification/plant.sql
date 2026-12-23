-- a planted fault for tests/lib/plant.sh (isolated copies only): an erasure keeps the lost reason and the qualification
create function public.zz_keep_personal() returns trigger language plpgsql as $$ begin
  new.lost_reason := old.lost_reason; new.qualification := old.qualification; return new; end $$;
create trigger zzz_keep_personal before update on public.customers for each row execute function public.zz_keep_personal();
