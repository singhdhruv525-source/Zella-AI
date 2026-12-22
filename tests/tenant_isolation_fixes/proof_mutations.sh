#!/usr/bin/env bash
# Shows that the audit's proof (tests/tenant_isolation/run.sh) really catches a broken fix: each case below breaks one thing
# after the built files are applied, and the named finding must then be a known failure, for the reason given. ISOLATED only.
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
FILES=$(for f in zella_quarantined_events zella_inbound_text_binding zella_tenant_writer_links zella_tenant_link_arrays zella_invitation_keeps_role zella_store_lookup_log_business zella_export_list zella_admin_reads_audited zella_tenant_server_links; do
  grep -qx "$f" <(sed 's/#.*//; s/[[:space:]]//g' "$REPO/sql/MANIFEST") || echo "$REPO/sql/$f.sql"; done)
fails=0
mutate() { # name, finding, expected words, sql
  echo "$4" > "$TMP/m.sql"
  local out; out=$(ZTI_DB=${ZTI_DB:-zti_mut_$$} ZTI_FILES="$FILES $TMP/m.sql" "$REPO/tests/tenant_isolation/run.sh" 2>&1)
  if [ "$(grep -c '^KNOWN FAIL' <<< "$out")" = 1 ] && grep -qE "^KNOWN FAIL $2: .*$3" <<< "$out"; then echo "PASS caught: $1"
  else echo "FAIL not caught: $1: $(grep -E '^KNOWN FAIL|FAIL ' <<< "$out" | cut -c1-300)"; fails=$((fails + 1)); fi
}
patch() { # function name, old text, new text: one replacement in its body, refused when the text isn't there exactly once
  cat <<SQL
do \$m\$ declare d text := pg_get_functiondef((select oid from pg_proc where pronamespace = 'public'::regnamespace and proname = '$1')); begin
  if (length(d) - length(replace(d, \$o\$$2\$o\$, ''))) / length(\$o\$$2\$o\$) <> 1 then raise exception 'mutation: text not found once'; end if;
  execute replace(d, \$o\$$2\$o\$, \$n\$$3\$n\$); end \$m\$;
SQL
}
mutate "a STOP is quarantined but does not count for the business whose number it reached" F-07 "the STOP does not count for A" \
  "$(patch zella_inbound_text_check 'perform public.zella_handle_inbound_sms_keyword(v_biz, v_from, v_body);' 'null;')"
mutate "a STOP is quarantined and counts for the business the request named" F-07 "the STOP does not count for A" \
  "$(patch zella_inbound_text_check 'zella_handle_inbound_sms_keyword(v_biz,' 'zella_handle_inbound_sms_keyword(p_claimed,')"
mutate "a STOP nobody can place raises no alert" F-07 "not kept under an urgent alert" "$(patch zella_quarantine_event 'if p_alert then' 'if p_alert and v_stop is null then')"
mutate "a STOP nobody can place raises an alert that is not urgent" F-07 "not kept under an urgent alert" "$(patch zella_quarantine_event "v_stop is not null then 'urgent'" "v_stop is not null then 'warning'")"
mutate "a STOP nobody can place is kept without the number needed to honour it" F-07 "not kept under an urgent alert" "$(patch zella_quarantine_event 'v_stop is not null and p_alert then v_sender' 'false then v_sender')"
mutate "a new link column with no key" F-10 "1 link columns with no FK" "alter table public.customer_requests add column zti_new_id uuid;"
mutate "a new link with a key on the id alone" F-10 "1 single column FKs" "alter table public.customer_requests add column zti_new_id uuid references public.calls (id);"
mutate "a Help chat can name another person's application" F-10 "support_chats.application_id accepted B's application" "drop trigger zz_support_chat_link on public.support_chats;"
mutate "a column on the never list that has a key after all" F-10 "on the never list but gone or keyed now: number_orders" \
  "alter table public.number_orders add constraint zti_k foreign key (business_id, assigned_number_id) references public.business_phone_numbers (business_id, id);"
echo; [ $fails = 0 ] && echo "ALL CAUGHT" || { echo "$fails NOT CAUGHT"; exit 1; }
