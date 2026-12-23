-- a planted fault for tests/lib/plant.sh (isolated copies only): any signed in person reads every business's customers
create policy zz_planted on public.customers for select to authenticated using (true);
