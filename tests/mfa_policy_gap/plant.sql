-- a planted fault for tests/lib/plant.sh (isolated copies only): signed in without the code, business_capabilities can be read again
alter policy zella_mfa_required on public.business_capabilities using (true) with check (true);
