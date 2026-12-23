#!/usr/bin/env bash
# sql/zella_fk_indexes_2.sql (DB-15) and sql/zella_review_brand_name.sql (NN-12) on isolated copies of production
# (tests/lib/build_live.sh), never production. Test data only; nothing is sent. Two parts (tests/lib/own_state.sh): production just before
# the two files, then production now, where every check of what they leave runs with nothing applied.
#   tests/db_index_brand_fixes/run.sh              both parts
#   PENDING=1 tests/db_index_brand_fixes/run.sh    the first part also with every file applied after them and every pending file of this
#                                                  tree (docs/admin/deploy-order.d), these two applied last and then first
set -uo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"; REPO="$(cd "$HERE/../.." && pwd)"
export ZPG_HOST=${ZPG_HOST:-/var/lib/postgresql/zella-sec} ZPG_PORT=${ZPG_PORT:-55433} ZPG_COLLATION=${ZPG_COLLATION:-icu:und}
. "$REPO/tests/lib/own_state.sh" zella_fk_indexes_2 zella_review_brand_name
DB=${DB:-zdbix_$$}; DB2=${DB}_p; DB0=${DB}_s; export ZPG_TEMPLATE=${ZPG_TEMPLATE:-zdbix_live_tpl}
. "$REPO/tests/lib/isolated_guard.sh"; for d in "$DB" "$DB2" "$DB0"; do zella_require_isolated "$ZPG_HOST" "$ZPG_PORT" "$d" || exit 1; done
A=(psql -X -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1)
trap '"${A[@]}" -d postgres -c "drop database if exists \"$DB\" with (force)" -c "drop database if exists \"$DB2\" with (force)" -c "drop database if exists \"$DB0\" with (force)" > /dev/null 2>&1' EXIT
fails=0; n=0; ok() { echo "PASS $*"; n=$((n + 1)); }; bad() { echo "FAIL $*"; fails=$((fails + 1)); }
t() { [ "$2" = "$3" ] && ok "$1" || bad "$1: got '$2', expected '$3'"; }
q() { "${A[@]}" -d "${2:-$DB}" -c "$1" 2>&1; }
IX=sql/zella_fk_indexes_2.sql; BR=sql/zella_review_brand_name.sql
run() { "${A[@]}" -d "${2:-$DB}" -f "$REPO/$1" 2>&1; }
back() { "$REPO/sql/rollback/run.sh" "$REPO/sql/rollback/$1_rollback.sql" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "${2:-$DB}" -q 2>&1; }
# the app's structure (sql/live/fingerprint.sql) and what that leaves out: exact function text, grants, index and constraint
# definitions, comments on indexes, and what the archive holds. A read that fails gives no fingerprint, never an equal one
WIDE="select x from (
    select 'f ' || oid::regprocedure || md5(pg_get_functiondef(oid)) || coalesce(proacl::text, '') x from pg_proc where pronamespace = 'public'::regnamespace and prokind in ('f', 'p')
    union all select 'r ' || relname || relkind::text || relrowsecurity::text || coalesce(relacl::text, '') from pg_class where relnamespace = 'public'::regnamespace and relkind in ('r', 'p', 'v', 'S')
    union all select 'i ' || pg_get_indexdef(indexrelid) || indisvalid::text || coalesce(obj_description(indexrelid, 'pg_class'), '') from pg_index i join pg_class c on c.oid = i.indexrelid where c.relnamespace = 'public'::regnamespace
    union all select 'k ' || conrelid::regclass || conname || pg_get_constraintdef(oid) from pg_constraint where connamespace = 'public'::regnamespace
    union all select 'a ' || migration || signature || definition_md5 || md5(definition) from public.zella_function_archive) s order by x collate \"C\""
fp() { local a b; a=$("${A[@]}" -d "${1:-$DB}" -f "$REPO/sql/live/fingerprint.sql") && b=$("${A[@]}" -d "${1:-$DB}" -c "$WIDE") && [ -n "$a" ] && [ -n "$b" ] || { echo "no fingerprint $RANDOM$RANDOM"; return 1; }; md5sum <<< "$a$b" | cut -c1-32; }
bare_keys() { "${A[@]}" -d "${1:-$DB}" -f "$HERE/unindexed.sql"; }
MARKED="select count(*) from pg_class where obj_description(oid, 'pg_class') = 'created by sql/zella_fk_indexes_2.sql'"
# two indexes one of these files' tables has on the same leading columns in the same order, one of them made here and no longer than the other
TWICE="select coalesce(string_agg(a.indexrelid::regclass || ' = ' || b.indexrelid::regclass, ', '), '') from pg_index a join pg_index b on b.indrelid = a.indrelid and b.indexrelid <> a.indexrelid
  where obj_description(a.indexrelid, 'pg_class') = 'created by sql/zella_fk_indexes_2.sql' and b.indisvalid and (b.indpred is null or pg_get_expr(b.indpred, b.indrelid) = pg_get_expr(a.indpred, a.indrelid))
    and ((b.indkey::int2[])[0:a.indnkeyatts - 1] = a.indkey::int2[] or (b.indnkeyatts = a.indnkeyatts and b.indkey::int2[] @> a.indkey::int2[] and b.indkey::int2[] <@ a.indkey::int2[]))"
# functions whose code (comments left out) names the brand as "Zella" alone; zella_brand_name_pairs is the retired list of old and new phrases
BRAND="select coalesce(string_agg(proname, ',' order by proname), '') from pg_proc p where p.pronamespace = 'public'::regnamespace and p.prokind in ('f', 'p')
  and regexp_replace(pg_get_functiondef(p.oid), '--[^\n]*', '', 'g') ~ '(^|[^A-Za-z_-])Zella(\$|[^A-Za-z_ -]| [^V])' and proname <> 'zella_brand_name_pairs'"
# the lookup Postgres makes for a key when a parent row goes, as a generic plan with table scans priced out: it must search an index by the key
PLANS="create or replace function pg_temp.scans() returns setof text language plpgsql as \$f\$
  declare k record; l text; p text; v_types text;
  begin
    set local enable_seqscan = off; set local plan_cache_mode = force_generic_plan;
    for k in select c.oid, c.conname, c.conrelid, c.conkey from pg_constraint c join pg_class t on t.oid = c.conrelid
              where c.contype = 'f' and t.relnamespace = 'public'::regnamespace and t.relkind = 'r' loop
      select string_agg(format('\$%s = %I', x.ord, a.attname), ' and ' order by x.ord), string_agg(format_type(a.atttypid, a.atttypmod), ', ' order by x.ord) into p, v_types
        from unnest(k.conkey) with ordinality x(num, ord) join pg_attribute a on a.attrelid = k.conrelid and a.attnum = x.num;
      execute format('prepare zz_ri (%s) as select 1 from only %s x where %s for key share of x', v_types, k.conrelid::regclass, p);
      p := '';
      for l in execute 'explain (costs off) execute zz_ri (' || (select string_agg('null', ', ') from unnest(k.conkey)) || ')' loop p := p || l || E'\n'; end loop;
      deallocate zz_ri;
      if p !~ 'Index Cond' or p ~ 'Seq Scan' then return next k.conrelid::regclass || '.' || k.conname; end if;
    end loop;
  end \$f\$; select coalesce(string_agg(s, ', ' order by s), 'none') from pg_temp.scans() s"

"$REPO/tests/lib/build_live.sh" "$DB" ${zown_until:+--until "$zown_until"} > /dev/null || { echo "FAIL build"; exit 1; }
before=$(fp); bare=$(bare_keys)

# before
if ! zown_now; then
t "before: 21 foreign keys have no index that serves them" "$(grep -vc '_fkey_same_biz$' <<< "$bare")" 21
t "before: nor have 9 links on the business and the id together (sql/zella_tenant_server_links.sql, applied the same day just before)" "$(grep -c '_fkey_same_biz$' <<< "$bare")" 9
t "before: the 3 keys served by a partial index on their own column aren't among them" \
  "$(grep -cE '(restore_plan_id_fkey|support_chats_application_id_fkey|support_chats_business_id_fkey)$' <<< "$bare")" 0
o=$(q "$PLANS"); grep -q "help_articles.help_articles_updated_by_fkey" <<< "$o" && ! grep -qE "restore_plan_id_fkey|support_chats_(application|business)_id_fkey" <<< "$o" \
  && ok "before: a lookup by such a key reads the whole table, and by the 3 others searches their index" || bad "plans before: $o"
t "before: two functions say \"Zella\" alone" "$(q "$BRAND")" "zella_review_ingest,zella_review_post_result"
fi

# the rule itself: only "this column is not null" counts, never another condition
q "create table public.zz_p (id uuid primary key); create table public.zz_c (a uuid constraint zz_c_a_fkey references public.zz_p, s text)" > /dev/null
rule() { q "drop index if exists public.zz_i; create index zz_i on public.zz_c $1" > /dev/null; bare_keys | grep -c '^zz_c\.'; }
t "the check: a full index serves a key" "$(rule '(a)')" 0
t "the check: so does one limited to the key's own column not being empty" "$(rule '(a) where a is not null')" 0
t "the check: one limited to a status doesn't" "$(rule "(a) where s = 'open'")" 1
t "the check: nor one limited to another column" "$(rule '(a) where s is not null')" 1
t "the check: nor one that starts with another column" "$(rule '(s, a)')" 1
t "the check: nor one limited to its column and a status together" "$(rule "(a) where a is not null and s = 'open'")" 1
q "drop table public.zz_c, public.zz_p" > /dev/null
t "the check left nothing behind" "$(fp)" "$before"

# guards
if ! zown_now; then
g=$( { echo 'begin isolation level repeatable read;'; sed 's/^begin;$//' "$REPO/$IX"; } | "${A[@]}" -d "$DB" 2>&1); grep -q ISOLATION_REQUIRED <<< "$g" && ok "the indexes file refuses another isolation level" || bad "isolation: $g"
q "create index help_articles_updated_by_fkx on public.help_articles (topic)" > /dev/null; o=$(run $IX)
grep -q "VERSION_MISMATCH: help_articles_updated_by_fkx" <<< "$o" && [ "$(q "$MARKED")" = 0 ] && ok "its name on another index stops it, nothing made" || bad "name guard: $o"
q "drop index public.help_articles_updated_by_fkx; alter table public.help_articles rename updated_by to zz_updated_by" > /dev/null; o=$(run $IX)
grep -q "VERSION_MISMATCH: help_articles(updated_by) is missing" <<< "$o" && [ "$(q "$MARKED")" = 0 ] && ok "a missing column stops it, nothing made" || bad "column guard: $o"
q "alter table public.help_articles rename zz_updated_by to updated_by" > /dev/null
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_review_post_result(uuid,integer)'::regprocedure), 'tried 5 times', 'tried five times'); end \$\$" > /dev/null
o=$(run $BR); grep -q "VERSION_MISMATCH: public.zella_review_post_result" <<< "$o" && [ "$(q "select count(*) from public.zella_function_archive where migration = 'zella_review_brand_name'")" = 0 ] \
  && [ "$(q "$BRAND")" = "zella_review_ingest,zella_review_post_result" ] && ok "a changed function stops the brand file, and the other one isn't changed either" || bad "brand guard: $o"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_review_post_result(uuid,integer)'::regprocedure), 'tried five times', 'tried 5 times'); end \$\$" > /dev/null
t "after the guards production's structure is as it was" "$(fp)" "$before"
# a lock someone else holds: it gives up after 3 seconds and changes nothing
"${A[@]}" -d "$DB" -c "begin; lock table public.support_chats in row exclusive mode; select pg_sleep(8)" > /dev/null 2>&1 & holder=$!
for i in $(seq 50); do [ "$(q "select count(*) from pg_locks where relation = 'public.support_chats'::regclass and mode = 'RowExclusiveLock' and granted")" = 1 ] && break; sleep 0.1; done
o=$(run $IX); grep -q "lock timeout" <<< "$o" && [ "$(q "$MARKED")" = 0 ] && ok "a table in use: it gives up after 3 seconds and nothing is made" || bad "lock limit: $o"
wait "$holder"

# apply
GRANTS="select md5(string_agg(oid::regprocedure::text || coalesce(proacl::text, ''), ',' order by oid::regprocedure::text collate \"C\")) from pg_proc where pronamespace = 'public'::regnamespace"
OTHER="select md5(string_agg(md5(pg_get_functiondef(oid)), ',' order by oid)) from pg_proc where pronamespace = 'public'::regnamespace and prokind in ('f', 'p') and proname not in ('zella_review_ingest', 'zella_review_post_result')"
g0=$(q "$GRANTS"); o0=$(q "$OTHER")
o=$(run $IX && run $IX && run $BR && run $BR) && ok "both files apply twice" || bad "apply: $o"
fi
t "23 indexes made" "$(q "$MARKED")" 23
t "every foreign key has an index that serves it" "$(bare_keys)" ""
t "none repeats another index" "$(q "$TWICE")" ""
t "Postgres searches an index for every key's lookup, the partial ones included" "$(q "$PLANS")" none
t "no function says \"Zella\" alone" "$(q "$BRAND")" ""
zown_now || t "every other function and every grant is unchanged" "$(q "$OTHER") $(q "$GRANTS")" "$o0 $g0"

# what an owner reads
B=b1290000-0000-4000-8000-000000000001; U=b1290000-0000-4000-8000-000000000002
words=$(q "begin;
  insert into auth.users (id, email) values ('$U', 'owner@example.com');
  insert into public.businesses (id, name) values ('$B', 'Test Reviews');
  insert into public.business_members (business_id, user_id, role, status) values ('$B', '$U', 'owner', 'active');
  insert into public.review_sources (business_id, account_id, location_id, consecutive_failures) values ('$B', '1', '1', 4);
  insert into public.reviews (business_id, provider, external_id, rating, status, post_attempts, reviewed_at) values ('$B', 'google', 'zz1', 5, 'posting', 5, now());
  do \$\$ begin perform public.zella_review_ingest('$B', 500, '[]'); perform public.zella_review_post_result((select id from public.reviews where external_id = 'zz1'), 500); end \$\$;
  select kind || ': ' || body from public.staff_notifications where business_id = '$B' and kind in ('reviews_disconnected', 'review_reply_failed') order by kind desc; rollback;")
t "the two notices as an owner reads them" "$words" "reviews_disconnected: Zella Voice could not read your Google reviews 5 times in a row. Check that Zella Voice is still a manager of your Google Business Profile.
review_reply_failed: Zella Voice tried 5 times to post your approved reply on Google. Open Reviews to try again or post it yourself."

if zown_now; then echo; echo "$n passed, $fails failed"; [ $fails = 0 ]; exit; fi
# rollback
after=$(fp)
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_review_post_result(uuid,integer)'::regprocedure), 'tried 5 times', 'tried five times'); end \$\$" > /dev/null
o=$(back zella_review_brand_name); grep -q ROLLBACK_DRIFT <<< "$o" && ok "the brand rollback refuses a function changed since" || bad "drift: $o"
q "do \$\$ begin execute replace(pg_get_functiondef('public.zella_review_post_result(uuid,integer)'::regprocedure), 'tried five times', 'tried 5 times'); end \$\$" > /dev/null
q "create table public.zz_keep as select * from public.zella_function_archive where migration = 'zella_review_brand_name'; delete from public.zella_function_archive where migration = 'zella_review_brand_name'" > /dev/null
o=$(back zella_review_brand_name); grep -q ROLLBACK_ARCHIVE <<< "$o" && ok "and a missing archive" || bad "archive: $o"
o=$(q "with x as (insert into public.zella_function_archive select * from public.zz_keep returning 1) select count(*) from x"); t "the archive is put back for the next check" "$o" 2
o=$(q "drop table public.zz_keep") || bad "drop the kept copy: $o"
t "the refusals changed nothing" "$(fp)" "$after"
o=$(back zella_review_brand_name && back zella_review_brand_name && back zella_fk_indexes_2 && back zella_fk_indexes_2) || bad "rollback: $o"
t "both rollbacks (twice) restore production's structure exactly" "$(fp)" "$before"
t "and leave no archive rows" "$(q "select count(*) from public.zella_function_archive where migration = 'zella_review_brand_name'")" 0
q "create index zz_mine on public.help_articles (updated_by)" > /dev/null; run $IX > /dev/null
t "an index someone else already made is kept, and not made again" "$(q "$MARKED") $(q "$TWICE")" "22 "
back zella_fk_indexes_2 > /dev/null; t "and the rollback leaves it" "$(q "select count(*) from pg_indexes where indexname = 'zz_mine'")" 1

if [ "${PENDING:-0}" = 1 ]; then
  # production was built just before these two: the files applied after them, in their order, then the pending ones
  since=$(sed -e 's/#.*//' -e 's/[[:space:]]//g' "$REPO/sql/MANIFEST" | grep -v '^$' | sed "1,/^$zown_until\$/d")
  order=$(cd "$REPO" && node scripts/deploy_order.mjs) || { echo "FAIL deploy order"; exit 1; }
  others=$({ echo "$since"; grep -v ' skip:' <<< "$order" | awk '{print $1}'; } | grep -vxE 'zella_fk_indexes_2|zella_review_brand_name')
  apply_others() { local f o; for f in $others; do o=$(run "sql/$f.sql" "$DB2") || { bad "$f: $(grep -m1 ERROR <<< "$o")"; return 1; }; done; }
  # built once and copied, so both orders start from the same rows (a build archives an index with a value of its own)
  "$REPO/tests/lib/build_live.sh" "$DB0" --until "$zown_until" > /dev/null || bad "build"
  for way in last first; do
    "${A[@]}" -d postgres -c "create database \"$DB2\" template \"$DB0\"" > /dev/null || { bad "build"; break; }
    [ $way = last ] && { apply_others || break; mid=$(fp "$DB2"); }
    o=$(run $IX "$DB2" && run $BR "$DB2") && ok "with $(wc -w <<< "$others") other pending files, these two $way: they apply" || bad "$way: $o"
    [ $way = first ] && { apply_others && ok "and every other file applies after them" || break; }
    t "$way: 23 indexes made, none repeats another" "$(q "$MARKED" "$DB2") $(q "$TWICE" "$DB2")" "23 "
    t "$way: every foreign key, the new ones included, has an index that serves it" "$(bare_keys "$DB2")" ""
    t "$way: Postgres searches an index for every key's lookup" "$(q "$PLANS" "$DB2")" none
    t "$way: no function says \"Zella\" alone" "$(q "$BRAND" "$DB2")" ""
    all=$(fp "$DB2"); [ $way = last ] && end=$all || t "the structure is the same in either order" "$all" "$end"
    o=$(back zella_review_brand_name "$DB2" && back zella_fk_indexes_2 "$DB2") || bad "$way rollback: $o"
    t "$way: the rollbacks restore exactly what the other files left" "$(fp "$DB2")" "$mid"
    "${A[@]}" -d postgres -c "drop database if exists \"$DB2\" with (force)" > /dev/null
  done
fi
echo; echo "$n passed, $fails failed"; [ $fails = 0 ]
