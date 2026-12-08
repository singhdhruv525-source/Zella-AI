-- Zella Voice: the go live checklist's payment row says what really happened (admin dashboard review, 30 Nov 2026;
-- owner decision: "Not needed yet"). Before: while payments are off, zella_activation_checks marked the row
-- "First payment confirmed" as done although no payment happened (BIZ-5, NN-11); sql/zella_stripe_payment_gate.sql
-- had promised that "nothing pretends a payment happened".
-- Now: the row's label is
--   "First payment confirmed"                               when a bound payment (or a paid checkout) was recorded;
--   "First payment: not needed until payments are live"   while payments are off and nothing was paid;
--   "First payment: step passed before payments were live" when the owner passed the payment step while payments
--                                                           were off and payments are on now;
-- and a row passed without a payment carries "not_needed": true, so screens show it as neutral, never as a payment.
-- The gate itself is unchanged: ok is still zella_onboarding_payment_passed, so no business's go live changes.
-- One function, changed by exact text replacement on the version sql/zella_stripe_payment_gate.sql made (checked by md5
-- first, archived for the rollback). Safe to run twice. Needs the owner's approval before it is applied to production.
-- Rollback: sql/rollback/zella_go_live_payment_wording_rollback.sql. Tests: tests/go_live_payment_wording/run.sh.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time")
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));

do $$
declare s text; d text; r jsonb;
  -- signature: [this file's input md5, this file's output md5, [text to find, text to put instead]...]
  known constant jsonb := '{
    "public.zella_activation_checks(uuid)": ["04c12adfc77e83f79483eb4ceb038742", "695095b914c7022f1ce4c965dccd4662",
      ["(''payment'', ''First payment confirmed'', public.zella_onboarding_payment_passed(p_business_id))",
       "(''payment'', case when public.zella_onboarding_payment_confirmed_at(p_business_id) is not null then ''First payment confirmed''\n        when public.zella_onboarding_rules() ->> ''first_payment'' = ''not_until_payments_live'' then ''First payment: not needed until payments are live''\n        when public.zella_onboarding_payment_passed(p_business_id) then ''First payment: step passed before payments were live''\n        else ''First payment confirmed'' end, public.zella_onboarding_payment_passed(p_business_id))"],
      ["jsonb_build_object(''key'', r.key, ''label'', r.label, ''ok'', r.ok)",
       "jsonb_build_object(''key'', r.key, ''label'', r.label, ''ok'', r.ok)\n      || case when r.key = ''payment'' and r.ok and public.zella_onboarding_payment_confirmed_at(p_business_id) is null then jsonb_build_object(''not_needed'', true) else ''{}''::jsonb end"]]
  }';
begin
  for s in select jsonb_object_keys(known) loop
    d := pg_get_functiondef(s::regprocedure);
    if md5(d) = known -> s ->> 1 then continue; end if;   -- already this file's version
    if md5(d) <> known -> s ->> 0 then raise exception 'VERSION_MISMATCH: % is not a version this file was written for', s; end if;
    insert into public.zella_function_archive (migration, signature, definition, definition_md5) values ('zella_go_live_payment_wording', s, d, md5(d)) on conflict (migration, signature) do nothing;
    for r in select value from jsonb_array_elements(known -> s) with ordinality x(value, n) where n > 2 loop
      if position(r ->> 0 in d) = 0 then raise exception 'VERSION_MISMATCH: % lacks the text this file changes', s; end if;
      d := replace(d, r ->> 0, r ->> 1);
    end loop;
    execute d;
  end loop;
end $$;

commit;
