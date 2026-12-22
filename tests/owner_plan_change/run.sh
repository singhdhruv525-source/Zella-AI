#!/usr/bin/env bash
# sql/zella_owner_plan_change.sql on an ISOLATED copy of production's schema (never production). Test data only.
# Apply cycle; only the owner changes the plan (staff, manager, the business's admin and another business's owner are
# refused; staff and viewers see no amounts); Custom refused; payments off is a dry run; the owner pays the amount seen,
# can refresh a stale preview and cancel only before paying. By phone: the code goes only to the owner's email or phone
# on file (texts only with the owner's own choice on), is stored hashed, is never readable by an admin or by the business
# after it is sent, used, locked or expired; 3 tries then locked and the owner told; expiry; rate limits; the verified
# start is audited with the admin's name; the link only while waiting for the owner; cancel only before the owner paid.
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
. "$REPO/tests/lib/own_state.sh" zella_owner_plan_change   # applied (sql/MANIFEST): the state before it, then production now
. "$HERE/lib.sh"
OPC_DB=${OPC_DB:-zopc_t_owner_$$}
opc_build "$OPC_DB"   # zella_plan_change_on_effect, which this file needs, is applied before it
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
zown_now || zf_cycle zella_owner_plan_change zella_owner_plan_change_rollback 'public.zella_admin_plan_change_code_send(uuid,uuid,text,boolean)'

read -r b v <<< "$(opc_biz "Owner One" O1)"; u=$(owner_of "$b")
q "insert into public.profiles (id, first_name, last_name, phone) values ('$u', 'Maria', 'Rossi', '+15555550177') on conflict (id) do update set first_name = 'Maria', last_name = 'Rossi', phone = '+15555550177'" > /dev/null
oemail=$(q "select email from auth.users where id = '$u'")
read -r b2 v2 <<< "$(opc_biz "Owner Two" O2)"; u2=$(owner_of "$b2")
adm=f7000000-0000-0000-0000-000000000001; mgr=f7000000-0000-0000-0000-000000000002; stf=f7000000-0000-0000-0000-000000000003; vwr=f7000000-0000-0000-0000-000000000004
opc_member "$b" admin "$adm" admin@owner.test; opc_member "$b" manager "$mgr" manager@owner.test; opc_member "$b" staff "$stf" staff@owner.test; opc_member "$b" viewer "$vwr" viewer@owner.test
za=f7000000-0000-0000-0000-000000000011; za2=f7000000-0000-0000-0000-000000000012; zro=f7000000-0000-0000-0000-000000000013
zf_person "$za" za@example.test; zf_person "$za2" za2@example.test; zf_person "$zro" zro@example.test
q "insert into public.platform_admins (user_id, role) values ('$za', 'zella_owner'), ('$za2', 'zella_owner'), ('$zro', 'read_only_admin');
   insert into public.profiles (id, first_name, last_name) values ('$za', 'Sam', 'Lee') on conflict (id) do update set first_name = 'Sam', last_name = 'Lee'" > /dev/null

# ---- the owner, in Settings ----------------------------------------------------------------------------------------
[ "$(as_user "$u" aal2 "select (o -> 'plans' -> 0 ->> 'price_cents') || ',' || (o ->> 'can_change') from public.zella_owner_plan_options('$b') o")" = "$(opc_price core),true" ] \
  && ok "the owner sees the price list's prices and can change" || bad "owner options"
[ "$(as_user "$mgr" aal2 "select (o -> 'plans' -> 0 ->> 'price_cents') || ',' || (o ->> 'can_change') from public.zella_owner_plan_options('$b') o")" = "$(opc_price core),false" ] \
  && ok "a manager sees the prices but can't change" || bad "manager options"
[ "$(as_user "$stf" aal2 "select coalesce(o -> 'plans' -> 0 ->> 'price_cents', 'none') || ',' || (o ->> 'can_change') from public.zella_owner_plan_options('$b') o")" = "none,false" ] \
  && [ "$(as_user "$vwr" aal2 "select coalesce(o -> 'plans' -> 0 ->> 'price_cents', 'none') from public.zella_owner_plan_options('$b') o")" = "none" ] \
  && ok "staff and viewers see the plans without amounts (TEN-9)" || bad "staff options"
[ "$(as_user_e "$u2" aal2 "select public.zella_owner_plan_options('$b')")" = "NOT_ALLOWED" ] && ok "another business's owner can't read them (TEN-7)" || bad "cross options"
[ "$(as_user "$u" aal2 "select count(*) from jsonb_array_elements(public.zella_owner_plan_options('$b') -> 'plans') x where x ->> 'tier' = 'custom'")" = "0" ] && ok "Custom is never offered as a plan to pick" || bad "custom listed"
# CodeAnt on #811: a business with no active subscription is told up front, never offered a start that only fails
nb=$(zf_business "No Subscription"); nu=$(owner_of "$nb")
[ "$(as_user "$u" aal2 "select (o ->> 'subscription_active') || ',' || (o ->> 'change_available') from public.zella_owner_plan_options('$b') o")" = "true,true" ] \
  && [ "$(as_user "$nu" aal2 "select (o ->> 'subscription_active') || ',' || (o ->> 'change_available') from public.zella_owner_plan_options('$nb') o")" = "false,false" ] \
  && ok "the plans read says whether a change can start (an active subscription)" || bad "change_available: $(as_user "$nu" aal2 "select public.zella_owner_plan_options('$nb')")"
[ "$(as_user_e "$nu" aal2 "select public.zella_owner_plan_change_start('$nb', 'apex')")" = "NO_PLAN" ] || [ "$(as_user_e "$nu" aal2 "select public.zella_owner_plan_change_start('$nb', 'apex')")" = "NO_ACTIVE_SUBSCRIPTION" ] \
  && ok "and the start refuses it, as the read said" || bad "start without subscription"
q "update public.platform_settings set value = 'false' where key = 'payments_live'" > /dev/null
[ "$(as_user "$nu" aal2 "select public.zella_owner_plan_options('$nb') ->> 'change_available'")" = "true" ] && ok "payments off: available (a recorded dry run)" || bad "available when off"
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
[ "$(as_user "$za" aal2 "select public.zella_admin_plan_change_caller('$nb') ->> 'change_available'")" = "false" ] \
  && [ "$(as_user "$za" aal2 "select public.zella_admin_plan_change_caller('$b') ->> 'change_available'")" = "true" ] && ok "the phone dialog's read says the same" || bad "caller change_available"
for who in "$adm:admin" "$mgr:manager" "$stf:staff" "$vwr:viewer" "$u2:another business's owner" "$za:a Zella Voice admin"; do
  [ "$(as_user_e "${who%%:*}" aal2 "select public.zella_owner_plan_change_start('$b', 'apex')")" = "NOT_ALLOWED" ] && ok "the ${who#*:} can't start a change" || bad "start ${who#*:}"
done
[ "$(as_user_e "$u" aal1 "select public.zella_owner_plan_change_start('$b', 'apex')")" = "MFA_REQUIRED" ] && ok "the owner needs a code verified session" || bad "aal1"
[ "$(as_user_e "$u" aal2 "select public.zella_owner_plan_change_start('$b', 'custom')")" = "CUSTOM_IS_QUOTED" ] && ok "Custom is refused" || bad "custom"
q "update public.platform_settings set value = 'false' where key = 'payments_live'" > /dev/null
[ "$(as_user "$u" aal2 "select public.zella_owner_plan_change_start('$b', 'apex') ->> 'status'")" = "dry_run" ] && [ "$(q "select count(*) from public.billing_plan_changes where business_id = '$b'")" = "0" ] \
  && ok "payments off: the owner's change is a dry run, nothing changes" || bad "dry"
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
c=$(as_user "$u" aal2 "select public.zella_owner_plan_change_start('$b', 'apex') ->> 'change_id'")
[ "$(as_user "$u" aal2 "select public.zella_owner_plan_change_start('$b', 'apex') ->> 'change_id'")" = "$c" ] && [ "$(q "select count(*) from public.billing_plan_changes where business_id = '$b'")" = "1" ] \
  && ok "asked twice: the same change" || bad "twice"
zf_sent "$b" price_O1A "{\"unit_amount\":$(opc_price apex)}" > /dev/null; zf_sent "$b" upcoming_O1 '{"total":36774}' > /dev/null
[ "$(as_user "$u" aal2 "select (o -> 'open' ->> 'amount_today_minor') from public.zella_owner_plan_options('$b') o")" = "36774" ] && ok "the owner sees Stripe's own prorated amount" || bad "amount seen"
[ "$(as_user_e "$u" aal2 "select public.zella_owner_plan_change_pay('$b', '$c', 36000)")" = "AMOUNT_CHANGED" ] && ok "paying an amount other than the one shown is refused" || bad "amount changed"
# CodeAnt on #811 (race): the amount is checked under the change's lock. Another transaction holds the row while it
# replaces the preview (as a fresh preview does); the owner's pay with the amount they saw must wait for it, then be
# refused, never confirm at the new amount
( "${P[@]}" -d "$DB" -c "begin; update public.billing_plan_changes set preview_total_minor = 99999 where id = '$c'; select pg_sleep(2); commit;" > /dev/null 2>&1 ) &
sleep 0.5
race=$(as_user_e "$u" aal2 "select public.zella_owner_plan_change_pay('$b', '$c', 36774)"); wait
[ "$race" = "AMOUNT_CHANGED" ] && [ "$(q "select status from public.billing_plan_changes where id = '$c'")" = "previewed" ] \
  && ok "a preview replaced while the owner pays: refused (AMOUNT_CHANGED), never charged at an amount the owner didn't see" || bad "race: '$race' $(q "select status, preview_total_minor from public.billing_plan_changes where id = '$c'")"
q "update public.billing_plan_changes set preview_total_minor = 36774 where id = '$c'" > /dev/null
q "update public.billing_plan_changes set preview_expires_at = now() - interval '1 second' where id = '$c'" > /dev/null
sleep 1.1   # a fresh preview's proration time is a new second (as it is after 15 real minutes)
[ "$(as_user_e "$u" aal2 "select public.zella_owner_plan_change_pay('$b', '$c', 36774)")" = "PREVIEW_EXPIRED" ] && ok "after 15 minutes the amount must be worked out again" || bad "expired pay"
[ "$(as_user "$u" aal2 "select public.zella_owner_plan_change_refresh('$b', '$c') ->> 'status'")" = "preparing" ] \
  && [ -n "$(q "select id from public.billing_outbox where kind = 'preview' and local_id = '$c' and status = 'pending'")" ] && ok "refresh asks Stripe for a fresh preview on the same change" || bad "refresh"
zf_sent "$b" upcoming_O1b '{"total":36500}' > /dev/null
[ "$(as_user "$u" aal2 "select public.zella_owner_plan_change_pay('$b', '$c', 36500) ->> 'status'")" = "confirmed" ] && ok "Pay: confirmed at the fresh amount, charged to the saved card" || bad "pay"
[ "$(as_user_e "$u" aal2 "select public.zella_owner_plan_change_cancel('$b', '$c')")" = "PAYMENT_IN_PROGRESS" ] && ok "after paying, cancel is refused: the payment is being taken" || bad "cancel after pay"
[ "$(as_user_e "$u2" aal2 "select public.zella_owner_plan_change_cancel('$b2', '$c')")" = "NOT_FOUND" ] && ok "another owner can't touch it through their own business" || bad "cross cancel"
# owner cancel before paying: nothing was sent to Stripe
c2=$(as_user "$u2" aal2 "select public.zella_owner_plan_change_start('$b2', 'apex') ->> 'change_id'")
[ "$(as_user "$u2" aal2 "select public.zella_owner_plan_change_cancel('$b2', '$c2') ->> 'status'")" = "cancelled" ] && [ -z "$(q "select id from public.billing_outbox where idempotency_key = 'upgrade:$c2'")" ] \
  && ok "the owner cancels before paying: cancelled, nothing sent to Stripe" || bad "owner cancel"
[ "$(q "select count(*) from public.audit_logs where action = 'billing.plan_change_cancelled' and entity_id = '$c2'")" = "1" ] && ok "audited" || bad "cancel audit"

# ---- by phone: verify the caller --------------------------------------------------------------------------------------
[ "$(as_user_e "$zro" aal2 "select public.zella_admin_plan_change_caller('$b2')")" = "NOT_ALLOWED" ] && ok "an admin without billing.manage can't open the phone change" || bad "ro caller"
[ "$(as_user_e "$u2" aal2 "select public.zella_admin_plan_change_caller('$b2')")" = "NOT_ALLOWED" ] && ok "a business owner can't either" || bad "owner caller"
read -r b3 v3 <<< "$(opc_biz "Phone Three" P3)"; u3=$(owner_of "$b3")
q "insert into public.profiles (id, first_name, last_name, phone) values ('$u3', 'Ana', 'Diaz', '+15555550188') on conflict (id) do update set first_name = 'Ana', last_name = 'Diaz', phone = '+15555550188'" > /dev/null
e3=$(q "select email from auth.users where id = '$u3'")
q "update public.business_members set sms_alerts = false where business_id = '$b3' and user_id = '$u3'" > /dev/null   # this owner turned texts from Zella Voice off
cl=$(as_user "$za" aal2 "select public.zella_admin_plan_change_caller('$b3')")
[ "$(echo "$cl" | python3 -c "import json,sys; o=json.load(sys.stdin)['owners'][0]; print(o['name'], o['phone_masked'], o['texts_allowed'], '@' in o['email_masked'] and '…' in o['email_masked'])")" = "Ana Diaz None False True" ] \
  && ok "the admin sees the owner's full name, the email masked, and no phone while texts aren't allowed" || bad "caller: $cl"
[[ "$cl" != *"$e3"* && "$cl" != *"5555550188"* ]] && ok "the full email and phone never reach the admin" || bad "caller leak"
[ "$(as_user_e "$za" aal2 "select public.zella_admin_plan_change_code_send('$b3', '$u3', 'email', false)")" = "NAME_NOT_CONFIRMED" ] && ok "the name must be confirmed first" || bad "name"
[ "$(as_user_e "$za" aal2 "select public.zella_admin_plan_change_code_send('$b3', '$u3', 'text', true)")" = "TEXT_NOT_ALLOWED" ] && ok "no text to an owner who doesn't allow texts" || bad "text not allowed"
[ "$(as_user_e "$za" aal2 "select public.zella_admin_plan_change_code_send('$b3', '$stf', 'email', true)")" = "NOT_FOUND" ] && ok "only the owner on file gets a code (not another member)" || bad "not owner"
[ "$(as_user_e "$za" aal2 "select public.zella_admin_plan_change_code_send('$b3', '$u', 'email', true)")" = "NOT_FOUND" ] && ok "never another business's owner" || bad "cross owner"
ver=$(as_user "$za" aal2 "select public.zella_admin_plan_change_code_send('$b3', '$u3', 'email', true) ->> 'verification_id'")
[ -n "$ver" ] && ok "a code is sent by email" || bad "send"
[ "$(q "select to_email = '$e3' and user_id = '$u3' from public.platform_emails where dedupe_key = 'email:V1:$ver'")" = "t" ] && ok "to the owner's email on file, nowhere else" || bad "target"
code=$(q "select substring(text_body from '([0-9]{6})') from public.platform_emails where dedupe_key = 'email:V1:$ver'")
[ "$(q "select code_hash = encode(sha256(convert_to(id::text || ':' || '$code', 'UTF8')), 'hex') and position('$code' in row_to_json(v)::text) = 0 from public.plan_change_verifications v where id = '$ver'")" = "t" ] \
  && ok "the code is stored only as a hash" || bad "hash"
[ "$(q "select count(*) from public.audit_logs where business_id = '$b3' and position('$code' in coalesce(new_data::text, '')) > 0")" = "0" ] && ok "never in the audit log" || bad "code in audit"
eid=$(q "select id from public.platform_emails where dedupe_key = 'email:V1:$ver'")
det=$(as_user "$za" aal2 "select public.zella_admin_platform_email_detail('$eid')")
[[ "$det" != *"$code"* && "$det" == *"••••••"* ]] && ok "an admin opening the queued email sees the code masked" || bad "admin detail"
[ "$(as_user "$u3" aal2 "select count(*) from public.platform_emails where code = 'V1'")" = "0" ] && [ "$(as_user "$adm" aal2 "select count(*) from public.platform_emails where code = 'V1'")" = "0" ] \
  && ok "the business's own readers (owner, admin) can't read code emails" || bad "rls"
[ "$(as_user_e "$za" aal2 "select public.zella_admin_plan_change_code_send('$b3', '$u3', 'email', true)")" = "TOO_SOON" ] && ok "one code a minute" || bad "too soon"
[ "$(as_user_e "$za2" aal2 "select public.zella_admin_plan_change_code_check('$ver', '$code')")" = "NOT_FOUND" ] && ok "only the admin on the call checks it" || bad "other admin"
wrong=$(printf '%06d' $(( (10#$code + 1) % 1000000 )))
[ "$(as_user "$za" aal2 "select public.zella_admin_plan_change_code_check('$ver', '$wrong') ->> 'result'")" = "wrong" ] && ok "a wrong code: 2 tries left" || bad "wrong 1"
as_user "$za" aal2 "select public.zella_admin_plan_change_code_check('$ver', '$wrong')" > /dev/null
[ "$(as_user "$za" aal2 "select public.zella_admin_plan_change_code_check('$ver', '$wrong') ->> 'result'")" = "locked" ] && ok "the third wrong code locks it" || bad "lock"
[ "$(as_user "$za" aal2 "select public.zella_admin_plan_change_code_check('$ver', '$code') ->> 'result'")" = "locked" ] && ok "after that even the right code does nothing" || bad "locked right"
[ "$(as_user_e "$za" aal2 "select public.zella_admin_phone_plan_change_start('$ver', 'apex')")" = "VERIFICATION_REQUIRED" ] && ok "and no change can start" || bad "locked start"
[ "$(q "select count(*) from public.staff_notifications where business_id = '$b3' and user_id = '$u3' and kind = 'plan_change_stopped'")" = "1" ] \
  && [ "$(q "select count(*) from public.platform_emails where dedupe_key = 'email:V2:$ver' and to_email = '$e3'")" = "1" ] && ok "the owner is told, in the app and by email" || bad "owner told"
[ "$(q "select status || ':' || (position('$code' in text_body || html) = 0) from public.platform_emails where dedupe_key = 'email:V1:$ver'")" = "suppressed:true" ] \
  && ok "the locked code's email is masked and no longer sent" || bad "wiped on lock"
# expiry (a new code: the minute limit is moved back in this test only)
q "update public.plan_change_verifications set created_at = created_at - interval '2 minutes' where business_id = '$b3'" > /dev/null
ver2=$(as_user "$za" aal2 "select public.zella_admin_plan_change_code_send('$b3', '$u3', 'email', true) ->> 'verification_id'")
code2=$(q "select substring(text_body from '([0-9]{6})') from public.platform_emails where dedupe_key = 'email:V1:$ver2'")
q "update public.plan_change_verifications set expires_at = now() - interval '1 second' where id = '$ver2'" > /dev/null
[ "$(as_user "$za" aal2 "select public.zella_admin_plan_change_code_check('$ver2', '$code2') ->> 'result'")" = "expired" ] && ok "after 10 minutes the code has expired" || bad "expired"
[ "$(q "select position('$code2' in text_body || html) = 0 from public.platform_emails where dedupe_key = 'email:V1:$ver2'")" = "t" ] && ok "and its words are wiped" || bad "wiped on expiry"
# by text, with the owner's own choice on: the stored text and notification are masked once sent
q "update public.business_members set sms_alerts = true where business_id = '$b3' and user_id = '$u3';
   update public.plan_change_verifications set created_at = created_at - interval '2 minutes' where business_id = '$b3'" > /dev/null
if zown_now; then
  # production now: a text while texts are off is a dry run at once (sql/zella_staff_sms_dry_run.sql; its check is at the
  # end), so texts are on before the code is asked for; the sender number changes only by a Zella Voice owner, with a
  # reason (sql/zella_sender_setting_rules.sql): the old direct write is refused
  [ "$(qe "insert into public.platform_settings (key, value) values ('sms_from_number', '\"+15555550100\"') on conflict (key) do update set value = excluded.value")" = SENDER_CHANGE_NEEDS_REASON: ] \
    && ok "the sender number can't be written directly (SENDER_CHANGE_NEEDS_REASON)" || bad "direct sender write"
  q "select public.zella_admin_sender_setting_save('$za', 'sms_from_number', '+15555550100', 'Test sender number')" > /dev/null || bad "sender setting"
  q "insert into public.platform_settings (key, value) values ('sms_live', 'true') on conflict (key) do update set value = excluded.value" > /dev/null || bad "texts on"
  WANT3=queued
else WANT3=dry_run; fi
ver3=$(as_user "$za" aal2 "select public.zella_admin_plan_change_code_send('$b3', '$u3', 'text', true) ->> 'verification_id'")
[ "$(q "select count(*) from public.staff_notifications where entity_id = '$ver3' and user_id = '$u3' and sms_status = 'pending'")" = "1" ] \
  && [ "$(q "select new_data ->> 'delivery' from public.audit_logs where entity_id = '$ver3' and action = 'billing.plan_change_code_sent'")" = "$WANT3" ] && ok "texts allowed: a code text waits for the owner's phone only (reported as a dry run while texts are off)" || bad "text queued"
zown_now || q "insert into public.platform_settings (key, value) values ('sms_from_number', '\"+15555550100\"') on conflict (key) do update set value = excluded.value;
   update public.platform_settings set value = 'true' where key = 'sms_live'" > /dev/null
q "insert into public.platform_settings (key, value) select 'sms_live', 'true' where not exists (select 1 from public.platform_settings where key = 'sms_live')" > /dev/null
claim=$(q "select public.zella_claim_staff_sms(10)")
code3=$(echo "$claim" | python3 -c "import json,sys,re; d=json.load(sys.stdin); print(next((re.search(r'[0-9]{6}', x['text']).group(0) for x in d if x['to']=='+15555550188'), ''))")
[ -n "$code3" ] && ok "the sender gets the words to send to +1 555 555 0188 (the owner's phone on file)" || bad "claim: $claim"
[ "$(q "select count(*) from public.sms_messages where business_id = '$b3' and position('$code3' in message_body) > 0")" = "0" ] \
  && [ "$(q "select count(*) from public.staff_notifications where entity_id = '$ver3' and position('$code3' in body) > 0")" = "0" ] && ok "the stored text and notification never keep the code" || bad "sms stored"
q "update public.platform_settings set value = 'false' where key = 'sms_live'" > /dev/null
[ "$(as_user "$za" aal2 "select public.zella_admin_plan_change_code_check('$ver3', '$code3') ->> 'result'")" = "verified" ] && ok "the owner reads it back: verified" || bad "verified"
# email off: the queued code email finishes as a dry run, masked
q "select * from public.zella_claim_platform_emails(50)" > /dev/null
[ "$(q "select count(*) from public.platform_emails where code = 'V1' and business_id = '$b3' and (text_body ~ '[0-9]{6}' or html ~ '[0-9]{6}')")" = "0" ] && ok "no code email keeps a readable code" || bad "dry masked"

# ---- by phone: choose, link, cancel ------------------------------------------------------------------------------------
[ "$(as_user_e "$za" aal2 "select public.zella_admin_phone_plan_change_start('$ver3', 'custom')")" = "CUSTOM_IS_QUOTED" ] && ok "Custom is never offered by phone" || bad "phone custom"
r=$(as_user "$za" aal2 "select public.zella_admin_phone_plan_change_start('$ver3', 'apex')")
pc=$(echo "$r" | python3 -c "import json,sys; print(json.load(sys.stdin)['change_id'])")
[ "$(q "select origin || ':' || verification_id from public.billing_plan_changes where id = '$pc'")" = "phone:$ver3" ] && ok "the change starts for the verified owner" || bad "phone start"
[ "$(q "select (new_data ->> 'says') || ' / ' || (new_data ->> 'admin_name') from public.audit_logs where action = 'billing.plan_change_by_phone' and entity_id = '$ver3'")" = "Owner asked by phone, verified by text code / Sam Lee" ] \
  && ok "audited: \"Owner asked by phone, verified by text code\", with the admin's name" || bad "phone audit"
[ "$(as_user_e "$za" aal2 "select public.zella_admin_phone_plan_change_start('$ver3', 'core')")" = "VERIFICATION_REQUIRED" ] && ok "one verification, one change" || bad "reuse"
[ "$(as_user_e "$za" aal2 "select public.zella_admin_plan_change_send_link('$pc')")" = "APP_URL_MISSING" ] && ok "no link without the app's address" || bad "app url"
q "insert into public.platform_settings (key, value) values ('app_base_url', '\"https://app.example.test\"') on conflict (key) do update set value = excluded.value" > /dev/null
lk=$(as_user "$za" aal2 "select public.zella_admin_plan_change_send_link('$pc')")
[ "$(echo "$lk" | python3 -c "import json,sys; print(json.load(sys.stdin)['links_sent'])")" = "1" ] && ok "the link is sent" || bad "link: $lk"
# CodeAnt on #811 (NN-11): with email and texts switched off, nothing is said as sent: the answer and the audit list the
# channels queued for sending (none) apart from those recorded as a dry run
[ "$(echo "$lk" | python3 -c "import json,sys; d=json.load(sys.stdin); print(d['by'], sorted(d['not_sent']))")" = "[] ['email', 'text']" ] \
  && [ "$(q "select (new_data -> 'by')::text || ' ' || (new_data -> 'not_sent')::text from public.audit_logs where action = 'billing.plan_change_link_sent' and entity_id = '$pc'")" = '[] ["email", "text"]' ] \
  && ok "switched off: no channel is said to be sent; email and text are recorded as not sent" || bad "honest channels: $lk"
[ "$(q "select to_email = '$e3' and text_body like '%https://app.example.test/app/settings/billing/changes?change=$pc%' and position('$code3' in text_body || html) = 0 from public.platform_emails where dedupe_key = 'email:V3:$pc:1'")" = "t" ] \
  && ok "it goes to the owner's own confirm page, with no code" || bad "link email"
[ "$(as_user_e "$za" aal2 "select public.zella_admin_plan_change_send_link('$pc')")" = "TOO_SOON" ] && ok "send again waits a minute" || bad "link soon"
[ "$(as_user_e "$zro" aal2 "select public.zella_admin_plan_change_waiting('$b3')")" = "NOT_ALLOWED" ] \
  && [ "$(as_user "$za" aal2 "select (w ->> 'can_send_again') || ',' || (w ->> 'can_cancel') || ',' || (w ->> 'link_sent_by') from public.zella_admin_plan_change_waiting('$b3') w")" = "false,true,Sam Lee" ] \
  && ok "the waiting card: within the minute, send again is off (the same rule TOO_SOON enforces); others without billing access see nothing" || bad "waiting: $(as_user "$za" aal2 "select public.zella_admin_plan_change_waiting('$b3')")"
q "update public.billing_plan_changes set link_sent_at = link_sent_at - interval '2 minutes' where id = '$pc'" > /dev/null
[ "$(as_user "$za" aal2 "select public.zella_admin_plan_change_waiting('$b3') ->> 'can_send_again'")" = "true" ] \
  && ok "a minute later, send again is on" || bad "send again later"
q "update public.billing_plan_changes set link_sent_at = now() where id = '$pc'" > /dev/null
zf_sent "$b3" price_P3A "{\"unit_amount\":$(opc_price apex)}" > /dev/null; zf_sent "$b3" upcoming_P3 '{"total":36774}' > /dev/null
[ "$(as_user "$u3" aal2 "select public.zella_owner_plan_change_pay('$b3', '$pc', 36774) ->> 'status'")" = "confirmed" ] && ok "the owner opens the link and pays on their own page" || bad "owner pays phone"
[ "$(as_user_e "$za" aal2 "select public.zella_admin_plan_change_send_link('$pc')")" = "LINK_NOT_AVAILABLE" ] && ok "once paid, no link again" || bad "link after"
[ "$(as_user_e "$za" aal2 "select public.zella_admin_phone_plan_change_cancel('$pc', 'Owner changed their mind')")" = "PAYMENT_IN_PROGRESS" ] && ok "and no cancel: the payment is being taken" || bad "cancel after"
[ "$(as_user "$za" aal2 "select (w ->> 'payment_taking') || ',' || (w ->> 'can_cancel') from public.zella_admin_plan_change_waiting('$b3') w")" = "true,false" ] && ok "the card says the payment is being taken" || bad "taking"
# a phone change cancelled before the owner paid
read -r b4 v4 <<< "$(opc_biz "Phone Four" P4)"; u4=$(owner_of "$b4")
v4c=$(as_user "$za" aal2 "select public.zella_admin_plan_change_code_send('$b4', '$u4', 'email', true) ->> 'verification_id'")
k4=$(q "select substring(text_body from '([0-9]{6})') from public.platform_emails where dedupe_key = 'email:V1:$v4c'")
as_user "$za" aal2 "select public.zella_admin_plan_change_code_check('$v4c', '$k4')" > /dev/null
pc4=$(as_user "$za" aal2 "select public.zella_admin_phone_plan_change_start('$v4c', 'apex') ->> 'change_id'")
[ "$(as_user_e "$za" aal2 "select public.zella_admin_phone_plan_change_cancel('$pc4', 'no')")" = "REASON_REQUIRED" ] && ok "cancel needs a reason" || bad "reason"
[ "$(as_user "$za" aal2 "select public.zella_admin_phone_plan_change_cancel('$pc4', 'Owner changed their mind') ->> 'status'")" = "cancelled" ] \
  && [ "$(q "select count(*) from public.staff_notifications where business_id = '$b4' and user_id = '$u4' and title = 'Your plan change was cancelled'")" = "1" ] \
  && ok "cancelled before the owner paid, and the owner is told" || bad "phone cancel"
# rate limit: 5 codes an hour per business
q "update public.plan_change_verifications set created_at = now() - interval '30 minutes' where business_id = '$b4';
   insert into public.plan_change_verifications (business_id, owner_user_id, admin_user_id, channel, destination_masked, name_confirmed, code_hash, expires_at, status, created_at)
   select '$b4', '$u4', '$za', 'email', 'x…@y', true, repeat('0', 64), now(), 'expired', now() - interval '10 minutes' from generate_series(1, 4)" > /dev/null
[ "$(as_user_e "$za" aal2 "select public.zella_admin_plan_change_code_send('$b4', '$u4', 'email', true)")" = "TOO_MANY_CODES" ] && ok "at most 5 codes an hour per business" || bad "hourly"
# payments off: the verified phone start is a dry run
q "update public.platform_settings set value = 'false' where key = 'payments_live'" > /dev/null
read -r b5 v5 <<< "$(opc_biz "Phone Five" P5)"; u5=$(owner_of "$b5")
v5c=$(as_user "$za" aal2 "select public.zella_admin_plan_change_code_send('$b5', '$u5', 'email', true) ->> 'verification_id'")
k5=$(q "select substring(text_body from '([0-9]{6})') from public.platform_emails where dedupe_key = 'email:V1:$v5c'")
as_user "$za" aal2 "select public.zella_admin_plan_change_code_check('$v5c', '$k5')" > /dev/null
[ "$(as_user "$za" aal2 "select public.zella_admin_phone_plan_change_start('$v5c', 'core') ->> 'status'")" = "dry_run" ] && [ "$(q "select count(*) from public.billing_plan_changes where business_id = '$b5'")" = "0" ] \
  && ok "payments off: the phone change is a dry run" || bad "phone dry"
# CodeAnt on #811: a downgrade still being set up can be cancelled, and Stripe's schedule is never left switching plans
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null   # the test above switched it off
read -r b8 v8 <<< "$(opc_biz "Cancel Down" CD)"; u8=$(owner_of "$b8")
d1=$(as_user "$u8" aal2 "select public.zella_owner_plan_change_start('$b8', 'core') ->> 'change_id'")
zf_sent "$b8" price_CDC "{\"unit_amount\":$(opc_price core)}" > /dev/null
[ "$(q "select status from public.billing_outbox where idempotency_key = 'downgrade:$d1'")" = "pending" ] || bad "setup: schedule not queued"
[ "$(as_user "$u8" aal2 "select public.zella_owner_plan_change_cancel('$b8', '$d1') ->> 'status'")" = "cancelled" ] \
  && [ "$(q "select status from public.billing_outbox where idempotency_key = 'downgrade:$d1'")" = "cancelled" ] \
  && ok "its schedule request still queued: the change is cancelled and the request never goes to Stripe" || bad "cancel queued downgrade: $(as_user_e "$u8" aal2 "select 1")"
d2=$(as_user "$u8" aal2 "select public.zella_owner_plan_change_start('$b8', 'core') ->> 'change_id'")
zf_sent "$b8" price_CDC2 "{\"unit_amount\":$(opc_price core)}" > /dev/null
zf_sent "$b8" sub_sched_CD2 > /dev/null   # Stripe made the schedule; its phases are queued
[ "$(as_user "$u8" aal2 "select public.zella_owner_plan_change_cancel('$b8', '$d2') ->> 'status'")" = "cancelled" ] \
  && [ "$(q "select status from public.billing_outbox where idempotency_key = 'downgrade:$d2:phases'")" = "cancelled" ] \
  && [ "$(q "select path from public.billing_outbox where idempotency_key = 'release:$d2'")" = "/v1/subscription_schedules/sub_sched_CD2/release" ] \
  && ok "the schedule already made: its phases are dropped and Stripe is asked to release it" || bad "cancel made schedule: $(q "select idempotency_key, status from public.billing_outbox where local_id = '$d2'")"
zf_sent "$b8" sub_sched_CD2 '{"status":"released","object":"subscription_schedule"}' > /dev/null   # Stripe releases it
[ "$(q "select status from public.billing_plan_changes where id = '$d2'")" = "cancelled" ] && [ "$(q "select count(*) from public.business_plans where business_id = '$b8'")" = "1" ] \
  && ok "released: the change stays cancelled, no plan version" || bad "after release"
d3=$(as_user "$u8" aal2 "select public.zella_owner_plan_change_start('$b8', 'core') ->> 'change_id'")
zf_sent "$b8" price_CDC3 "{\"unit_amount\":$(opc_price core)}" > /dev/null
r3=$(q "select id from public.billing_outbox where idempotency_key = 'downgrade:$d3'"); q "select id from public.zella_billing_outbox_claim(1, '$r3')" > /dev/null   # in flight to Stripe
[ "$(as_user "$u8" aal2 "select public.zella_owner_plan_change_cancel('$b8', '$d3') ->> 'status'")" = "cancelled" ] || bad "cancel in flight"
q "select public.zella_billing_outbox_result('$r3', true, 'sub_sched_CD3', '{\"id\":\"sub_sched_CD3\",\"object\":\"subscription_schedule\",\"livemode\":false}', null, false, false, 1)" > /dev/null
[ -z "$(q "select id from public.billing_outbox where idempotency_key = 'downgrade:$d3:phases'")" ] \
  && [ "$(q "select path from public.billing_outbox where idempotency_key = 'release:$d3'")" = "/v1/subscription_schedules/sub_sched_CD3/release" ] \
  && [ "$(q "select status from public.billing_plan_changes where id = '$d3'")" = "cancelled" ] && [ "$(q "select count(*) from public.business_plans where business_id = '$b8'")" = "1" ] \
  && ok "cancelled while Stripe made the schedule: no phases are set, the schedule is released, no plan version written" || bad "in flight: $(q "select idempotency_key, status from public.billing_outbox where local_id = '$d3'")"
# CodeAnt on #811: the per-admin limit (20 codes an hour) holds across businesses at the same moment
read -r b9 v9 <<< "$(opc_biz "Limit Nine" L9)"; u9=$(owner_of "$b9"); read -r b10 v10 <<< "$(opc_biz "Limit Ten" L10)"; u10=$(owner_of "$b10")
za3=f7000000-0000-0000-0000-000000000014; zf_person "$za3" za3@example.test; q "insert into public.platform_admins (user_id, role) values ('$za3', 'zella_owner')" > /dev/null
q "insert into public.plan_change_verifications (business_id, owner_user_id, admin_user_id, channel, destination_masked, name_confirmed, code_hash, expires_at, status, created_at)
   select '$b4', '$u4', '$za3', 'email', 'x…@y', true, repeat('0', 64), now(), 'expired', now() - interval '50 minutes' from generate_series(1, 19)" > /dev/null
( as_user_e "$za3" aal2 "begin; select public.zella_admin_plan_change_code_send('$b9', '$u9', 'email', true); select pg_sleep(2); commit;" > /dev/null ) &
sleep 0.5
lim=$(as_user_e "$za3" aal2 "select public.zella_admin_plan_change_code_send('$b10', '$u10', 'email', true)"); wait
[ "$lim" = "TOO_MANY_CODES" ] && [ "$(q "select count(*) from public.plan_change_verifications where admin_user_id = '$za3' and created_at > now() - interval '1 hour'")" = "20" ] \
  && ok "two codes at the same moment for two businesses: the 21st is refused" || bad "admin limit race: '$lim', $(q "select count(*) from public.plan_change_verifications where admin_user_id = '$za3' and created_at > now() - interval '1 hour'")"
# CodeAnt on #811 (D-290, only the owner changes the plan): an owner-started change is the owner's to cancel. Admins see
# no Cancel for it and are refused (NOT_ALLOWED); the business's own admin is refused; the owner still cancels
read -r b11 v11 <<< "$(opc_biz "Owner Eleven" O11)"; u11=$(owner_of "$b11")
ba=f7000000-0000-0000-0000-000000000021; opc_member "$b11" admin "$ba" bizadmin@owner11.test
oc=$(as_user "$u11" aal2 "select public.zella_owner_plan_change_start('$b11', 'apex') ->> 'change_id'")
[ "$(as_user "$za" aal2 "select public.zella_admin_plan_change_waiting('$b11') ->> 'can_cancel'")" = "false" ] && ok "an owner's change: no Cancel for Zella Voice admins" || bad "can_cancel owner change"
[ "$(as_user_e "$za" aal2 "select public.zella_admin_phone_plan_change_cancel('$oc', 'Admin wants to cancel it')")" = "NOT_ALLOWED" ] \
  && [ "$(q "select status from public.billing_plan_changes where id = '$oc'")" = "preparing" ] && ok "and an admin's cancel is refused (NOT_ALLOWED), nothing changed" || bad "admin cancels owner change"
[ "$(as_user_e "$ba" aal2 "select public.zella_admin_phone_plan_change_cancel('$oc', 'Business admin tries it')")" = "NOT_ALLOWED" ] \
  && [ "$(as_user_e "$ba" aal2 "select public.zella_owner_plan_change_cancel('$b11', '$oc')")" = "NOT_ALLOWED" ] && ok "the business's own admin is refused both ways" || bad "business admin cancel"
[ "$(as_user_e "$u2" aal2 "select public.zella_owner_plan_change_cancel('$b11', '$oc')")" = "NOT_ALLOWED" ] && ok "another business's owner is refused" || bad "other owner cancel"
[ "$(as_user "$u11" aal2 "select public.zella_owner_plan_change_cancel('$b11', '$oc') ->> 'status'")" = "cancelled" ] && ok "the owner still cancels it" || bad "owner cancel own"
# with the pending texting dry run applied (sql/zella_staff_sms_dry_run.sql): a code text while texts are off is a dry
# run at once, and its stored words are masked at once
q "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
read -r b6 v6 <<< "$(opc_biz "Phone Six" P6)"; u6=$(owner_of "$b6")
q "update public.profiles set phone = '+15555550199' where id = '$u6'; insert into public.profiles (id, phone) select '$u6', '+15555550199' where not exists (select 1 from public.profiles where id = '$u6')" > /dev/null
if "${P[@]}" -d "$DB" -f "$ZF_REPO/sql/zella_staff_sms_dry_run.sql" > /dev/null 2>&1; then
  r6=$(as_user "$za" aal2 "select public.zella_admin_plan_change_code_send('$b6', '$u6', 'text', true)")
  v6c=$(echo "$r6" | python3 -c "import json,sys; print(json.load(sys.stdin)['verification_id'])")
  [ "$(echo "$r6" | python3 -c "import json,sys; print(json.load(sys.stdin)['delivery'])")" = "dry_run" ] \
    && [ "$(q "select sms_status || ':' || (body !~ '[0-9]{6}') from public.staff_notifications where entity_id = '$v6c'")" = "dry_run:true" ] \
    && ok "texts off (with the texting dry run file): the code text is a dry run, its words masked at once" || bad "sms dry run: $r6 $(q "select sms_status, body from public.staff_notifications where entity_id = '$v6c'")"
else
  echo "NOTE sql/zella_staff_sms_dry_run.sql does not apply on this copy alone; its case is covered by the release rehearsal only"
fi
if ! zown_now; then
# CodeAnt on #811: an owner's tier change with no phone verification must stop this rollback too, at its start, so
# the release is never left half rolled back (the next rollback, zella_plan_change_on_effect's, refuses it)
"${P[@]}" -d postgres -c "set client_min_messages = warning" -c "drop database if exists ${OPC_DB}_rb" -c "create database ${OPC_DB}_rb template $OPC_TEMPLATE" > /dev/null
RB=${OPC_DB}_rb; qrb() { "${P[@]}" -d "$RB" -c "$1"; }
for f in zella_plan_change_on_effect zella_owner_plan_change; do "${P[@]}" -d "$RB" -f "$ZF_REPO/sql/$f.sql" > /dev/null 2>&1; done
qrb "update public.platform_settings set value = 'true' where key = 'payments_live'" > /dev/null
SAVEDB=$DB; DB=$RB; read -r b7 v7 <<< "$(opc_biz "Rollback Seven" R7)"; u7=$(owner_of "$b7"); DB=$SAVEDB
[ -n "$(qrb "select public.zella_plan_change_begin('$b7', 'apex', 'owner', 'Owner chose it in Settings', '$u7') ->> 'change_id'")" ] || bad "rollback setup"
fp7() { qrb "select md5(string_agg(p.oid::regprocedure::text || md5(pg_get_functiondef(p.oid)), ',' order by p.oid::regprocedure::text)) || ':' || (select count(*) from information_schema.columns where table_schema = 'public') || ':' || (to_regclass('public.plan_change_verifications') is not null) from pg_proc p join pg_namespace n on n.oid = p.pronamespace where n.nspname = 'public'"; }
before7=$(fp7)
# CodeAnt on #811: an archived definition that isn't production's exact text is never run (each half of the check)
qrb "update public.zella_function_archive set definition = definition || ' ' where migration = 'zella_owner_plan_change'" > /dev/null
qrb "delete from public.billing_plan_changes; delete from public.audit_logs where entity_type = 'billing_plan_change'" > /dev/null 2>&1
out=$("${P[@]}" -d "$RB" -f "$ZF_REPO/sql/rollback/zella_owner_plan_change_rollback.sql" 2>&1)
[[ "$out" == *ROLLBACK_ARCHIVE_MISMATCH* ]] && [ "$(fp7)" = "$before7" ] && ok "an archived text that doesn't match its md5: the rollback refuses, nothing changed" || bad "archive md5: $(echo "$out" | grep -m1 ERROR)"
qrb "update public.zella_function_archive set definition = rtrim(definition), definition_md5 = md5(rtrim(definition)) || '' where migration = 'zella_owner_plan_change';
     update public.zella_function_archive set definition = definition || ' -- edited', definition_md5 = md5(definition || ' -- edited') where migration = 'zella_owner_plan_change'" > /dev/null
out=$("${P[@]}" -d "$RB" -f "$ZF_REPO/sql/rollback/zella_owner_plan_change_rollback.sql" 2>&1)
[[ "$out" == *ROLLBACK_ARCHIVE_MISMATCH* ]] && [ "$(fp7)" = "$before7" ] && ok "an archived text with a matching md5 that isn't production's version: refused too" || bad "archive version: $(echo "$out" | grep -m1 ERROR)"
qrb "update public.zella_function_archive set definition = left(definition, length(definition) - length(' -- edited')) where migration = 'zella_owner_plan_change';
     update public.zella_function_archive set definition_md5 = md5(definition) where migration = 'zella_owner_plan_change'" > /dev/null
SAVEDB=$DB; DB=$RB; c7=$(q "select public.zella_plan_change_begin('$b7', 'apex', 'owner', 'Owner chose it in Settings', '$u7') ->> 'change_id'"); DB=$SAVEDB
before7=$(fp7)
out=$("${P[@]}" -d "$RB" -f "$ZF_REPO/sql/rollback/zella_owner_plan_change_rollback.sql" 2>&1)
[[ "$out" == *ROLLBACK_HAS_DATA* ]] && [ "$(fp7)" = "$before7" ] \
  && ok "an owner's tier change (no verification) stops this rollback at its start, nothing changed" || bad "rollback with a tier change: $(echo "$out" | grep -m1 ERROR)"
"${P[@]}" -d postgres -c "drop database $RB" > /dev/null
out=$("${P[@]}" -d "$DB" -f "$ZF_REPO/sql/rollback/zella_owner_plan_change_rollback.sql" 2>&1); [[ "$out" == *ROLLBACK_HAS_DATA* ]] && ok "the rollback refuses while verifications exist" || bad "rollback data"
fi
"${P[@]}" -d postgres -c "drop database if exists $OPC_DB" > /dev/null 2>&1
echo "$fails failed"; rc=0; [ "$fails" = 0 ] || rc=1
zown_now || zown_again "$HERE/run.sh" || rc=1
exit $rc
