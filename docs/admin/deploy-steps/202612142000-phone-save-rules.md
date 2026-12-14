## Create Business step 3 checks its phone choices (owner, 14 Dec 2026, D-300)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_phone_save_rules.sql` makes `zella_setup_save_integrations` refuse step 3 choices the screen never offers,
numbers outside the US, a fallback that is the forwarded line, and forwarding without the business's number. No row is
written. `owner-provision-business` puts the refusals in words; deploy it in the same window, after the database file.

1. Before (read only): saved choices any of the file's rules would refuse on their next save. It mirrors every rule
   in `zella_setup_save_integrations` (the choice, the area code, the forwarded number and when, a number set without
   forwarding, the fallback and its line, the transfer number, the calendar, the email and the lead sources), and
   `tests/phone_save_rules/run.sh` runs this exact text against one saved choice of each kind, and US numbers by `zella_us_destination_problem`, as the file does. Expect 0; any other
   count is businesses whose next step 3 save is refused until their choice is corrected, so look at them first:
   `select count(*) from public.businesses b cross join lateral (select b.setup_data->'integrations' as c, coalesce(b.setup_data#>>'{integrations,phone,mode}','') as m, coalesce(b.setup_data#>>'{integrations,phone,forward_from}','') as f, coalesce(b.setup_data#>>'{integrations,phone,forward_when}','') as w, coalesce(b.setup_data#>>'{integrations,fallback_number}','') as fb) x where jsonb_typeof(x.c) = 'object' and (x.m not in ('new_number','call_forwarding') or coalesce(x.c#>>'{phone,area_code}','') !~ '^([2-9][0-9]{2})?$' or (x.m = 'call_forwarding' and (x.f !~ '^\+1[0-9]{10}$' or public.zella_us_destination_problem(x.f) is not null or x.w not in ('always','no_answer','busy_or_no_answer','after_hours'))) or (x.m <> 'call_forwarding' and (x.f <> '' or x.w <> '')) or (x.fb <> '' and (x.fb !~ '^\+1[0-9]{10}$' or public.zella_us_destination_problem(x.fb) is not null or x.fb = x.f)) or (coalesce(x.c->>'transfer_number','') <> '' and (x.c->>'transfer_number' !~ '^\+1[0-9]{10}$' or public.zella_us_destination_problem(x.c->>'transfer_number') is not null)) or coalesce(x.c->>'calendar','') not in ('google','outlook','none') or coalesce(x.c->>'email','') not in ('gmail','outlook','none') or jsonb_typeof(x.c->'lead_sources') is distinct from 'object' or exists (select 1 from jsonb_each(case when jsonb_typeof(x.c->'lead_sources') = 'object' then x.c->'lead_sources' else '{}'::jsonb end) e where e.key not in ('meta','website','google') or jsonb_typeof(e.value) <> 'boolean'));`
2. Apply at read committed. Verify:
   `select md5(pg_get_functiondef('public.zella_setup_save_integrations(uuid, uuid, jsonb, jsonb)'::regprocedure));`
   gives `f76335c0bfb7d446928c4e8f7853ac08`. Then record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612142000-zella_phone_save_rules.txt`, refresh `sql/live/production.fingerprint` read only.
3. Deploy `owner-provision-business` (its own approval), and check the deployed version equals the reviewed source.
4. Rollback if needed: run `sql/rollback/zella_phone_save_rules_rollback.sql`, which restores the save exactly. It
   refuses (`ROLLBACK_DRIFT`) if the save changed since.
