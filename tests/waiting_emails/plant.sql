-- a planted fault for tests/lib/plant.sh (isolated copies only): an ownership transfer, support access and the rest queue no email
create function public.zz_no_intent() returns trigger language plpgsql as $$ begin if new.code in ('M12', 'M13') then return null; end if; return new; end $$;
create trigger zz_no_intent before insert on public.billing_email_intents for each row execute function public.zz_no_intent();
