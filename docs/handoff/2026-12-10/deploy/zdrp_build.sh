#!/usr/bin/env bash
# isolated base equal to production after the 9 Dec deploy: the record worktree's build_live, then the 98 files of
# dp9/max/final.txt in order; fingerprint with its sql/live/fingerprint.sql. Leaves template zdrp_tpl.
set -uo pipefail
S=/tmp/claude-0/-home-user-zella-ai/58823c8d-9af3-5361-a674-6d6aa3bb79c6/scratchpad; R=$S/wt-record-9dec-pm; W=$S/wtdr
export ZPG_HOST=/var/lib/postgresql/zella-sec ZPG_PORT=55433
Q=(psql -X -h $ZPG_HOST -p $ZPG_PORT -U postgres -qtAX)
"${Q[@]}" -d postgres -c "update pg_database set datistemplate = false where datname = 'zdrp_tpl'" > /dev/null; "${Q[@]}" -d postgres -c "drop database if exists zdrp_tpl" > /dev/null
ZPG_TEMPLATE=zdrp_base "$R/tests/lib/build_live.sh" zdrp_tpl > /dev/null 2>&1 || { echo FAILBUILD; exit 1; }
"${Q[@]}" -d postgres -c "select pg_terminate_backend(pid) from pg_stat_activity where datname = 'zdrp_base'" > /dev/null; "${Q[@]}" -d postgres -c "drop database if exists zdrp_base" > /dev/null
n=0; while read -r f; do n=$((n+1)); PGOPTIONS='-c lock_timeout=5s' "${Q[@]}" -d zdrp_tpl -v ON_ERROR_STOP=1 -f "$R/sql/$f.sql" > /dev/null 2>&1 || echo "FAIL $n $f"; done < $S/dp9/max/final.txt
"${Q[@]}" -d zdrp_tpl -f $R/sql/live/fingerprint.sql | awk -F'|' '{n++; s+=$3; l=l (l==""?"":",") $1 " " substr($2,1,8)} END{printf "%d groups %d items ", n, s; printf "%s", l > "/dev/stderr"}' 2> $S/zdrp_fp.tmp; md5sum < $S/zdrp_fp.tmp | cut -c1-32
echo "for_call $("${Q[@]}" -d zdrp_tpl -c "select md5(pg_get_functiondef('public.zella_assistant_for_call(text,text,text)'::regprocedure))")"
# stamp with this branch's build_live inputs so its tests copy it (tests/lib/name_claim.sh zclaim_inputs)
cd $W; inputs=$(bash -c '. tests/lib/name_claim.sh >/dev/null 2>&1; zclaim_inputs' 2>/dev/null)
echo "inputs $inputs"; [ -n "$inputs" ] && "${Q[@]}" -d postgres -c "comment on database zdrp_tpl is '$inputs'" > /dev/null
