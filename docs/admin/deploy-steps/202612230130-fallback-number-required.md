# Fallback number enforced by the database: deploy steps

## Fallback number enforced by the database (owner decisions D-126 and D-131, 5 Dec 2026)

`sql/zella_fallback_number_required.sql` is built, not applied. Each step needs the owner's approval on its own, with a
backup before and proof after (`NN-4`, `DEC-1`).

1. Before the apply, run this read only query on production (with the owner's approval). It lists the live businesses
   whose default receptionist has no valid fallback number (missing, not E.164, a Zella Voice number of any business in
   any state, paused numbers too (D-273), or the business line that forwards to Zella Voice). The file never blocks them (it checks on write only),
   but each should get a number, through admin call routing, before the payment stop is switched on.

   ```sql
-- fallback-verify-start
select b.id, b.name from public.businesses b
  left join lateral (select public.zella_strict_e164(cfg.escalation_rules ->> 'fallback_number') as n
                       from public.ai_agents ag join public.ai_agent_configs cfg on cfg.agent_id = ag.id
                      where ag.business_id = b.id and ag.is_default limit 1) f on true
 where b.onboarding_status = 'active'
   and (f.n is null or exists (select 1 from public.business_phone_numbers n where n.e164 = f.n or public.zella_strict_e164(n.e164) = f.n)
        or f.n = public.zella_strict_e164(b.setup_data #>> '{integrations,phone,forward_from}'))
 order by b.name;
-- fallback-verify-end
   ```

2. Apply `sql/zella_fallback_number_required.sql` (needs only `sql/zella_call_limits.sql`, applied). From then on sending the
   owner invitation (D-228: the wizard's draft during setup is allowed), any owner invitation on a live business, going live, clearing or invalidating a live business's number, switching its default
   receptionist to one without a number, changing its forwarding line to its fallback number, and registering or
   switching on a Zella Voice number (paused too) that is a live business's fallback number are refused with
   `FALLBACK_NUMBER_REQUIRED` for every writer; saving any business's Zella Voice number (whatever that business's state,
   suspended or frozen for deletion too, and paused numbers too) as a fallback number, on any business, is refused with
   `FALLBACK_LOOPS` (D-273); "Keep my account" lifts only the freeze it recognises by its marker
   (`business_deletion_requests.froze_suspended_at`, filled once for requests frozen before the apply) and never fails:
   over a fallback clash saved before D-273 the business stays paused and a `business_deletion_kept_paused` alert is raised (an owner invitation moved to another business is checked there, and
   sending one, or moving settings onto a live business's default receptionist, waits for a registration of its number in
   progress). Verify: `select count(*) from pg_trigger where tgname = 'zella_fallback_number_guard';` gives 5,
   `select count(*) from pg_trigger where tgname = 'zella_deletion_freeze_mark';` gives 1, and
   `select md5(pg_get_functiondef('<function>'::regprocedure));` gives, for each of the five functions:
   <!-- fallback-md5-start -->
   - `public.zella_fallback_number(uuid,text)`: `2a6a5a660dde0e3347a6be53efd3ce16`
   - `public.zella_fallback_number_guard()`: `b4b7d2661ee45d0aa7f9adc4793f3ea2`
   - `public.zella_owner_invitation_give_back(uuid,timestamptz,timestamptz)`: `5ef531c015fbe104674062ed1e430f1d`
   - `public.zella_deletion_freeze_mark()`: `29e76000605aace39df40a44e1a004e3` (the deletion freeze's marker, reviewer P3 on #681)
   - `public.zella_business_deletion_cancel(uuid)`: `fc7ae93611f6542d32e6e16162c25062` (production's `f3e11179`: lifts its freeze by the marker, with the flag that lets "Keep my account" through, and never fails over a fallback clash, D-273; reviewer P1 and P3 on #681)
   <!-- fallback-md5-end -->
   The file and its rollback refuse (`VERSION_MISMATCH`, `ROLLBACK_DRIFT`) a `zella_fallback_number_guard` trigger that
   was changed since, rather than replace or drop it. The trigger DDL waits at most 2 seconds for each table's lock (AI-12): if a busy table stops it, nothing changed; run
   it again. `tests/fallback_number_required/run.sh` checks these pins against what it applied.

Rollback: `sql/rollback/zella_fallback_number_required_rollback.sql` (drops the six triggers and four functions, waiting at most 2 seconds for each lock, puts production's
`zella_business_deletion_cancel` back exactly, and drops `business_deletion_requests.froze_suspended_at`; no other row changes).
