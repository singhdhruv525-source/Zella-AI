# A location's fallback number is never a Zella Voice number (D-273): deploy steps

Each step needs the owner's approval on its own, with a backup before and proof after (`NN-4`).

1. After `sql/zella_fallback_number_required.sql`. Before the apply, run this read only query (with the owner's approval). It
   lists locations whose own fallback number is already a Zella Voice number. The file never changes or blocks them, but each
   needs another number (Locations, Edit transfers):

   ```sql
-- location-fallback-start
select b.name, l.name, l.status from public.location_settings s
  join public.locations l on l.id = s.location_id join public.businesses b on b.id = s.business_id
 where s.setting_key = 'transfers' and exists (select 1 from public.business_phone_numbers n
         where public.zella_strict_e164(n.e164) = public.zella_strict_e164(s.value ->> 'fallback_number'))
 order by b.name, l.name;
-- location-fallback-end
   ```

2. Apply `sql/zella_location_fallback_number.sql`. Each trigger waits at most 2 seconds for its table; if it stops, nothing changed:
   run it again. Verify:
   `select count(*) from pg_trigger where tgname in ('zella_location_fallback_guard', 'zella_location_fallback_number_guard');` gives 2.
3. Deploy the web app: the Locations screen says in words why a number was refused.

Rollback: `sql/rollback/zella_location_fallback_number_rollback.sql` (exact; no row changes), before
`sql/rollback/zella_fallback_number_required_rollback.sql`.
