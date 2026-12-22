#!/usr/bin/env bash
# Zella Voice: sourced by a suite whose own file is already applied (in sql/MANIFEST). A suite that builds production now
# and applies its file again tests nothing: the file refuses, or finds itself already there. So each run has two parts:
#   1. the state just before the file (build_live.sh --until), for before, apply, after and rollback, as when it was built
#   2. production now (NOW=1), where only the "after" checks run, with nothing applied: later files may have replaced the
#      same functions, and what production does today is what counts (QA-5)
# Usage, before the database is built:   . "$REPO/tests/lib/own_state.sh" <file without .sql> [<state>]
#   zown_until   the name for --until, or empty when production now is wanted (NOW=1); also set as AIPHONE_UNTIL.
#                <state> is given when the checks need an earlier state than just before the file
#   zown_now     true in part 2; wrap what applies, re-applies or rolls the file back in: if ! zown_now; then ... fi
#   zown_again   run at the end of part 1: runs the same suite again as part 2; its result
# Isolated databases only (QA-1): what builds the database checks that.
zown_file=${1:?own_state.sh <file> [<state>]}; zown_until=${2:-$zown_file}
zown_now() { [ "${NOW:-0}" = 1 ]; }
for zown_n in "$zown_file" "$zown_until"; do
  grep -qxF -- "$zown_n" <<< "$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST")" \
    || { echo "FAIL own_state: sql/$zown_n.sql is not in sql/MANIFEST, so there is no state before it to build" >&2; exit 1; }
done
if zown_now; then zown_until=""; unset AIPHONE_UNTIL; else export AIPHONE_UNTIL=$zown_until; fi
zown_again() {   # a fresh process with its own names: this run still holds the claims on its database and template
  [ "${BEFORE:-0}" != 1 ] || return 0   # BEFORE=1 is the failing run without the file: nothing to say about production
  echo "---- the same checks on production now (every file of sql/MANIFEST), nothing applied"
  env -u DB -u AIPHONE_UNTIL -u ZELLA_NAME_CLAIMED -u ZELLA_NAME_CLAIM_PID -u ZELLA_NAME_CLAIM_APP -u ZELLA_NAME_CLAIM_OIDS -u ZELLA_NAME_KEEP_TEMPLATE \
    ${ZPG_TEMPLATE:+-u ZPG_TEMPLATE} NOW=1 bash "${1:-$0}"; }
