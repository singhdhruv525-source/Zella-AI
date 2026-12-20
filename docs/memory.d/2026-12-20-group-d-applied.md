# 16 and 20 Dec 2026: group D (Create Business, 12 files) applied to production (owner approved)

**Live now.** In main's deploy order, ahead of the files still waiting for owner decisions (tested: all 12 apply
ahead of their place, and every later file except `zella_payment_stop_writes` still applies after them; see below):
`zella_number_order_assign` (migration log 20261216170339) and `zella_messaging_profiles` (20261216171110) on 16 Dec;
on 20 Dec `zella_photo_id_only` (pasted by the owner into the SQL editor, no log entry), `zella_setup_closures`
(20261220063928), `zella_us_places` (20261220064202), `zella_owner_save_rules` (20261220070603),
`zella_phone_save_rules` (20261220070850), `zella_receptionist_save_rules` (20261220071122),
`zella_number_orders_per_business` (pasted, no log entry), `zella_setup_parts` (20261220071722),
`zella_texting_details` (20261220072016) and `zella_team_save_rules` (20261220074141). The connection files each went
after a read-only check that the text sent hashed exactly as the file from `begin;`. Before and after each file, its
functions, columns, constraints, indexes and triggers were compared read only with an isolated build of the same queue:
all matched. At the end production and that build had the same text for all 1,837 public functions (aggregate
`ebd6efb4...`) and the same fingerprint (7,199 items, lines `80268a04...`). Live switches unchanged
(`payments_live` and `voice_samples_live` on, as before; the other 16 off). Production then had 5 businesses, no number
orders, no phone numbers, no verification documents and 1 team member, so no existing row was rewritten (archive rows
only: 20; the 83 EIN prefixes are a new list). Nothing was sent.

**Not deployed yet.** The `owner-provision-business` edge function that calls these (live version 29, from 9 Dec; main
has about 84 commits to it since) is a separate step that needs its own owner approval. All 151 database functions
main's version calls exist on production now; its deno tests pass (487/0). Until it is deployed, Create Business keeps
running on the 9 Dec function, and the new refusals show the generic message with the code. The web app is not hosted
yet (planned on Cloudflare Pages); setting it up is a separate owner decision.

**Before `zella_payment_stop_writes` (#746).** It refuses after this group until its list classifies the new tables
`business_messaging_profiles`, `texting_registration_details` and `irs_ein_prefixes` (guarded or not during a payment
stop). Fix the file together with the owner's #746 decision.

**What happened on the way.** The owner's first paste of `zella_photo_id_only` changed nothing (read only after: no
change, no lock, nothing running); the second run applied it. The first connection call for `zella_team_save_rules`
timed out on Supabase's unanswered confirmation prompt and changed nothing (read only); the retry applied it once.
Two suites, `photo_id_only` and `us_places`, had fixtures older than guards applied on 15 Dec; fixed in #860 and both
pass (0 failed). On production, new functions without an explicit grant to `service_role` get it from Supabase's
default privileges (for example `zella_number_order_assign_bought`); the isolated build shows `postgres` only.
Signed-in and signed-out users still cannot run them.

**Tests.** The 12 suites on main (with #860): all pass on the isolated local test database. `tests/lib/live_check.sh`:
PASS, 256 of 256 groups, 7,199 items (isolated local test database).
