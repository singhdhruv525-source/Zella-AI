#!/bin/bash
# M9 and M10 (sql/zella_email_texting_registration.sql) apply on top of main's own files, in the apply order of
# docs/BUSINESS_EMAILS.md: the email stack ending with zella_email_must, then main's sql/zella_texting_registration.sql,
# then the email file. Main's zella_admin_set_texting_registration (cced591a…, no submission date for an approval or a
# rejection recorded without a submission) is the version the email file accepts; the older version that filled the
# date with now() (b82b84cf…) is refused with VERSION_MISMATCH and nothing changes (DB-3). Apply, again, exact rollback,
# rollback again, apply again (DB-2, DB-4); both files run only at read committed (DEPLOY_ORDER, "One schema change at
# a time"). The source's rollback refuses while the email file is applied (it would drop the empty table and the
# trigger with it) and runs only at read committed under the same lock. Isolated server only (QA-1); fake businesses, people and numbers (SEC-4).
#   tests/texting_registration_email/run.sh        (template ZPG_TEMPLATE, default ztxreg_live; database ztxreg_email)
set -u
export ZPG_TEMPLATE=${ZPG_TEMPLATE:-ztxreg_live}
. "$(dirname "$0")/../locations/lib.sh"
SIG="public.zella_admin_set_texting_registration(uuid,text,text,text,text)"
md5of() { q "select md5(pg_get_functiondef('$SIG'::regprocedure))"; }

loc_build ${ZT_DB:-ztxreg_email}
loc_people
BA=$(mkbiz 'Test Acme Salons' 'America/Chicago'); BB=$(mkbiz 'Test Other Diner' 'America/Denver')
member "$BA" "${U}01" owner > /dev/null; member "$BA" "${U}02" admin > /dev/null; member "$BB" "${U}06" owner > /dev/null
q "insert into public.business_phone_numbers (business_id, e164, status) values ('$BA', '+15555550199', 'active')" > /dev/null

# ---- main's files, in order
for f in "${LOC_FILES[@]}" zella_location_number_billing zella_email_intents_one_queue zella_billing_email_fixes zella_email_must zella_texting_registration; do
  apply $f || { bad "needs $f: $(apply_err $f)"; loc_done; exit 1; }
done
[ "$(md5of)" = cced591ac6007dddb26ec1ca02f9e0b2 ] && ok "main's zella_texting_registration.sql leaves the registration function at cced591a" || bad "md5 $(md5of)"

# ---- the email file runs only at read committed, before any check or change
S0=$(snapshot)
e=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$REPO/sql/zella_email_texting_registration.sql" 2>&1)
grep -q ISOLATION_REQUIRED <<< "$e" && [ "$(snapshot)" = "$S0" ] && ok "refuses outside read committed and changes nothing" || bad "isolation: $(grep -m1 ERROR <<< "$e")"

# ---- the older version (submission date filled with now()) is refused, nothing changes
OLD="else coalesce(o.submitted_at, now()) end"; NEW="else o.submitted_at end"
q "do \$\$ begin execute replace(pg_get_functiondef('$SIG'::regprocedure), '$NEW', '$OLD'); end \$\$" > /dev/null
[ "$(md5of)" = b82b84cf59ce7ed4452505ab06bbdd7a ] && ok "the older registration function is exactly b82b84cf" || bad "old md5 $(md5of)"
S1=$(snapshot); apply zella_email_texting_registration
grep -q "VERSION_MISMATCH: $SIG" "$ZLOG/apply_zella_email_texting_registration" && [ "$(snapshot)" = "$S1" ] \
  && ok "the email file refuses the older version (VERSION_MISMATCH) and changes nothing" || bad "old version: $(apply_err zella_email_texting_registration)"
q "do \$\$ begin execute replace(pg_get_functiondef('$SIG'::regprocedure), '$OLD', '$NEW'); end \$\$" > /dev/null
[ "$(md5of)" = cced591ac6007dddb26ec1ca02f9e0b2 ] && [ "$(snapshot)" = "$S0" ] && ok "main's version restored for the rest of the test" || bad "restore md5 $(md5of)"

# ---- on main's version: apply, again, exact rollback, rollback again, apply again
apply_cycle zella_email_texting_registration
S2=$(snapshot)
e=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$REPO/sql/rollback/zella_email_texting_registration_rollback.sql" 2>&1)
grep -q ISOLATION_REQUIRED <<< "$e" && [ "$(snapshot)" = "$S2" ] && ok "the rollback refuses outside read committed and changes nothing" || bad "rollback isolation: $(grep -m1 ERROR <<< "$e")"

# ---- the source's rollback never removes the email trigger under it (it would drop the empty table, and the trigger with
# it): it runs only at read committed under the same zella_schema_change lock, and refuses while the email file is applied
trg() { q "select count(*) from pg_trigger where tgrelid = to_regclass('public.texting_registrations') and tgfoid = to_regprocedure('public.zella_email_texting_registration_trg()')"; }
[ "$(q "select count(*) from public.texting_registrations")" = 0 ] && [ "$(trg)" = 1 ] || bad "fixture: an empty table with the email trigger"
S3=$(snapshot)
e=$(PGOPTIONS='-c default_transaction_isolation=repeatable\ read' "${P[@]}" -f "$REPO/sql/rollback/zella_texting_registration_rollback.sql" 2>&1)
grep -q ISOLATION_REQUIRED <<< "$e" && [ "$(snapshot)" = "$S3" ] && ok "the source's rollback refuses outside read committed and changes nothing" || bad "source rollback isolation: $(grep -m1 ERROR <<< "$e")"
[ "$(rollback_try zella_texting_registration)" = ROLLBACK_DRIFT ] && grep -q "zella_email_texting_registration" "$ZLOG/rollback_zella_texting_registration" \
  && [ "$(snapshot)" = "$S3" ] && [ "$(trg)" = 1 ] \
  && ok "the source's rollback refuses while the email file is applied (names it), and the table and trigger stay" || bad "source rollback under the email file: $(rollback_err zella_texting_registration), trigger $(trg)"
grep -q "pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0))" "$REPO/sql/rollback/zella_texting_registration_rollback.sql" \
  && ok "the source's rollback takes the zella_schema_change lock, so it can't run between the email file's checks and its trigger" || bad "source rollback lock"

# ---- main's behavior is kept: an approval or rejection without a submission records no submission date
n() { q "select count(*) from public.billing_email_intents where code = '$1'${2:+ and business_id = '$2'}"; }
reg() { as "${U}07" "select public.zella_admin_set_texting_registration('$1', '$2', 'Carrier result recorded', 'camp_1', ${3:-null}) ->> 'status'" aal2; }
[ "$(reg "$BA" approved)/$(n M9 "$BA")/$(n M9)" = "approved/1/1" ] && ok "M9: an approval queues one email, for that business only" || bad "M9 $(n M9 "$BA")/$(n M9)"
[ "$(q "select (submitted_at is null) || ',' || (approved_at is not null) from public.texting_registrations where business_id = '$BA'")" = "true,true" ] \
  && ok "an approval recorded without a submission leaves the submission date empty (main's rule)" || bad "submitted_at after approval"
[ "$(reg "$BB" rejected "'Name mismatch'")/$(n M10 "$BB")/$(n M10)" = "rejected/1/1" ] && ok "M10: a rejection queues one email, for that business only" || bad "M10 $(n M10 "$BB")/$(n M10)"
[ "$(q "select (submitted_at is null) from public.texting_registrations where business_id = '$BB'")" = t ] \
  && ok "a rejection recorded without a submission leaves the submission date empty (main's rule)" || bad "submitted_at after rejection"

loc_done
