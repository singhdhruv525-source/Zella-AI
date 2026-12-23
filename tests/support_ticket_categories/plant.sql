-- a planted fault for tests/lib/plant.sh (isolated copies only): any category is taken
alter table public.support_tickets drop constraint support_tickets_category_check;
