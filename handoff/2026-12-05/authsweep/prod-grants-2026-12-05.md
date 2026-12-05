# Production grant read (read only, owner approved 5 Dec 2026). One query in a read-only transaction.

## Functions anon can execute (30)
zella_appointment_holds_time, zella_b3_like, zella_brain_tool_defs, zella_capability_catalog, zella_channel_supported, zella_currency_exponent, zella_digits, zella_escalation_trigger_keys, zella_language_catalog, zella_legal_current, zella_mfa_satisfied, zella_minor_to_amount, zella_offer_channel_requires, zella_offer_reason_text, zella_offer_rule_requires, zella_offer_rule_results, zella_offer_summary, zella_offer_terms, zella_offer_type_requires, zella_platform_public_info, zella_pre_request, zella_public_status, zella_record_due, zella_slot_say, zella_stripe_event_types, zella_subscription_transition_ok, zella_unsubscribe_email, zella_unsubscribe_lookup, zella_usd_text, zella_valid_email

## create_zella_ai_agent
ACL is {postgres=X/postgres}: only postgres can execute it. U2 is closed.

## Default ACLs
- postgres in public, functions: postgres and service_role only.
- supabase_admin in public, functions: anon, authenticated and service_role.

## SECURITY DEFINER functions authenticated can execute
422 functions. The full list is in the main session transcript (the execute_sql result).
Includes, among others: zella_payments_live, zella_charge_balance, zella_credit_add, zella_record_charge_payment, zella_ai_tool_log, zella_owner_billing_checkout_start, zella_brain_run_evals, zella_module_on.
