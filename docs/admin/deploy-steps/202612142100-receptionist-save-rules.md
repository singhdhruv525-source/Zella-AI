## Create Business step 4 checks the receptionist's choices (owner, 14 Dec 2026, D-301)

Not run. Each step needs the owner's approval of that exact step (`NN-4`, `DEC-1`). Never through the Supabase MCP.

`sql/zella_receptionist_save_rules.sql` makes `zella_setup_save_receptionist` refuse a bad name, choices the screen
never offers, and "Reply to text messages" newly turned on. No row is written. `owner-provision-business` puts the
refusals in words and adds the greeting preview to `setup_load`; deploy it in the same window, after the database file.

1. Before (read only): each business's receptionist (the one the save updates: `agent_type` receptionist, the default
   first) whose saved choices the new rules would refuse on its next save, one count per refusal: the name empty or over
   80 characters (`RECEPTIONIST_NAME_INVALID`); a tone, ability or hand over reason the screen never offers, or no tone
   saved (`INVALID_INPUT`). "Reply to text messages" saved before is kept while it stays on, so saved data can't give
   `CAPABILITY_NOT_AVAILABLE`:
   `with r as ( select distinct on (a.business_id) a.business_id, a.name, c.personality, c.capabilities, c.escalation_rules -> 'triggers' as triggers from public.ai_agents a left join public.ai_agent_configs c on c.agent_id = a.id where a.agent_type = 'receptionist' order by a.business_id, a.is_default desc nulls last, a.created_at) select count(*) filter (where coalesce(btrim(name), '') = '' or length(btrim(name)) > 80) as name_invalid, count(*) filter (where coalesce(personality, '') not in ('professional','friendly','warm','casual','premium')) as personality_invalid, count(*) filter (where case when jsonb_typeof(coalesce(capabilities, '[]'::jsonb)) <> 'array' then true else exists (select 1 from jsonb_array_elements(capabilities) x(v) where jsonb_typeof(x.v) <> 'string' or x.v #>> '{}' not in ('answer_questions','answer_calls','handle_sms','send_emails','book_appointments','reschedule_appointments','cancel_appointments','collect_customer_info','follow_up_leads','take_messages')) end) as capabilities_invalid, count(*) filter (where case when jsonb_typeof(coalesce(triggers, '[]'::jsonb)) <> 'array' then true else exists (select 1 from jsonb_array_elements(triggers) x(v) where jsonb_typeof(x.v) <> 'string' or x.v #>> '{}' not in ('customer_requests_human','unknown_answer','upset_customer','emergency','sensitive_issue','complex_request','billing_question')) end) as triggers_invalid from r;`
   The earlier tone only query gave 0 on 14 Dec 2026; this full query has not been run on production (checked only on
   the local isolated copy, where it runs and gives 0, 0, 0, 0).
2. Apply at read committed. Verify:
   `select md5(pg_get_functiondef('public.zella_setup_save_receptionist(uuid, uuid, jsonb, jsonb)'::regprocedure));`
   gives `6149bb30edd2741db54425a83354cae9`. Then record it in `sql/MANIFEST`, remove
   `docs/admin/deploy-order.d/202612142100-zella_receptionist_save_rules.txt`, refresh `sql/live/production.fingerprint` read only.
3. Deploy `owner-provision-business` (its own approval), and check the deployed version equals the reviewed source.
4. Rollback if needed: run `sql/rollback/zella_receptionist_save_rules_rollback.sql`, which restores the save exactly.
   It refuses (`ROLLBACK_DRIFT`) if the save changed since.
