# Sourced by a suite's run.sh (needs REPO, ZPG_HOST, ZPG_PORT, DB, and the suite's ok and bad).
# A rollback must never look done while its migration is still in place: with the archive table gone, or with this
# migration's rows gone from it, and the migration's function still the migrated version, it refuses
# (ROLLBACK_ARCHIVE_MISSING) and undoes nothing (CodeAnt 4921304038).
# Usage: rollback_archive_missing_checks <rollback file> <migration> <function signature>
rollback_archive_missing_checks() {
  local rb=$1 mig=$2 sig=$3 want out zq
  zq=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
  want=$("${zq[@]}" -c "select md5(pg_get_functiondef('$sig'::regprocedure))")
  # the archive table is gone
  "${zq[@]}" -c "alter table public.zella_function_archive rename to zella_function_archive_hidden_by_test" > /dev/null \
    || { bad "$mig: the test could not hide the archive table"; return; }
  out=$("$REPO/sql/rollback/run.sh" "$rb" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
  "${zq[@]}" -c "alter table public.zella_function_archive_hidden_by_test rename to zella_function_archive" > /dev/null \
    || bad "$mig: the test could not put the archive table back"
  if [[ "$out" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$("${zq[@]}" -c "select md5(pg_get_functiondef('$sig'::regprocedure))")" = "$want" ]; then
    ok "$mig: with no archive table the rollback refuses (ROLLBACK_ARCHIVE_MISSING) and undoes nothing"
  else
    bad "$mig: with no archive table the rollback refuses (got: $(echo "$out" | grep -m1 -E "ERROR|ROLLBACK_" | cut -c1-200))"
  fi
  # the archive table is there, without this migration's rows
  "${zq[@]}" -c "create table public.zz_archive_hold_by_test as select * from public.zella_function_archive where migration = '$mig';
                 delete from public.zella_function_archive where migration = '$mig'" > /dev/null \
    || { bad "$mig: the test could not hold the archive rows"; return; }
  out=$("$REPO/sql/rollback/run.sh" "$rb" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
  "${zq[@]}" -c "insert into public.zella_function_archive select * from public.zz_archive_hold_by_test where true
                 on conflict (migration, signature) do nothing;
                 drop table public.zz_archive_hold_by_test" > /dev/null \
    || bad "$mig: the test could not put the archive rows back"
  if [[ "$out" == *ROLLBACK_ARCHIVE_MISSING* ]] && [ "$("${zq[@]}" -c "select md5(pg_get_functiondef('$sig'::regprocedure))")" = "$want" ]; then
    ok "$mig: with its archive rows gone the rollback refuses (ROLLBACK_ARCHIVE_MISSING) and undoes nothing"
  else
    bad "$mig: with its archive rows gone the rollback refuses (got: $(echo "$out" | grep -m1 -E "ERROR|ROLLBACK_" | cut -c1-200))"
  fi
}

# An archived definition changed since it was archived (its md5 no longer the stored one) is never executed as the
# restored function: the rollback refuses (ROLLBACK_ARCHIVE_CHANGED) and undoes nothing (CodeAnt 4921390861).
# Usage: rollback_archive_changed_check <rollback file> <migration> <function signature>
rollback_archive_changed_check() {
  local rb=$1 mig=$2 sig=$3 want out zq
  zq=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
  want=$("${zq[@]}" -c "select md5(pg_get_functiondef('$sig'::regprocedure))")
  "${zq[@]}" -c "create table public.zz_archive_hold_by_test as select * from public.zella_function_archive where migration = '$mig';
                 update public.zella_function_archive set definition = definition || E'\n-- changed by the test'
                  where migration = '$mig' and signature like 'public.%(%)'" > /dev/null \
    || { bad "$mig: the test could not change the archive"; return; }
  out=$("$REPO/sql/rollback/run.sh" "$rb" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
  "${zq[@]}" -c "delete from public.zella_function_archive where migration = '$mig';
                 insert into public.zella_function_archive select * from public.zz_archive_hold_by_test where true;
                 drop table public.zz_archive_hold_by_test" > /dev/null \
    || bad "$mig: the test could not put the archive back"
  if [[ "$out" == *ROLLBACK_ARCHIVE_CHANGED* ]] && [ "$("${zq[@]}" -c "select md5(pg_get_functiondef('$sig'::regprocedure))")" = "$want" ]; then
    ok "$mig: a changed archived definition is refused (ROLLBACK_ARCHIVE_CHANGED), nothing undone"
  else
    bad "$mig: a changed archived definition is refused (got: $(echo "$out" | grep -m1 -E "ERROR|ROLLBACK_" | cut -c1-200))"
  fi
}

# One archived function's row gone, the others there: the rollback refuses (ROLLBACK_ARCHIVE_MISSING, naming it)
# before it restores or drops anything, never restoring the rest around it (CodeAnt 4921774385).
# Usage: rollback_archive_row_missing_check <rollback file> <migration> <signature as archived> <another archived signature>
rollback_archive_row_missing_check() {
  local rb=$1 mig=$2 gone=$3 other=$4 want out zq
  zq=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
  want=$("${zq[@]}" -c "select md5(pg_get_functiondef('$gone'::regprocedure)) || md5(pg_get_functiondef('$other'::regprocedure))")
  "${zq[@]}" -c "create table public.zz_archive_hold_by_test as select * from public.zella_function_archive where migration = '$mig' and signature = '$gone';
                 delete from public.zella_function_archive where migration = '$mig' and signature = '$gone'" > /dev/null \
    || { bad "$mig: the test could not hold the archive row"; return; }
  out=$("$REPO/sql/rollback/run.sh" "$rb" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
  "${zq[@]}" -c "insert into public.zella_function_archive select * from public.zz_archive_hold_by_test where true on conflict (migration, signature) do nothing;
                 drop table public.zz_archive_hold_by_test" > /dev/null \
    || bad "$mig: the test could not put the archive row back"
  if [[ "$out" == *ROLLBACK_ARCHIVE_MISSING*"$gone"* ]] \
     && [ "$("${zq[@]}" -c "select md5(pg_get_functiondef('$gone'::regprocedure)) || md5(pg_get_functiondef('$other'::regprocedure))")" = "$want" ]; then
    ok "$mig: one archived function missing ($gone): refused before anything is restored or dropped"
  else
    bad "$mig: one archived function missing ($gone) is refused (got: $(echo "$out" | grep -m1 -E "ERROR|ROLLBACK_" | cut -c1-200))"
  fi
}

# A function on the file's list changed since to a third version (neither the file's nor the one before it), with its
# archive row gone: the rollback refuses (ROLLBACK_DRIFT) and changes nothing, never returns as done
# (CodeAnt 4922103340, 4922103760).
# Usage: rollback_drift_without_archive_check <rollback file> <migration> <signature as archived>
rollback_drift_without_archive_check() {
  local rb=$1 mig=$2 sig=$3 orig third out zq f
  zq=(psql -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -qtAX -v ON_ERROR_STOP=1 -d "$DB")
  f=$(mktemp); "${zq[@]}" -c "select pg_get_functiondef('$sig'::regprocedure)" > "$f"
  orig=$("${zq[@]}" -c "select md5(pg_get_functiondef('$sig'::regprocedure))")
  "${zq[@]}" -v sig="$sig" -v mig="$mig" > /dev/null <<'SQL' || { bad "$mig: the test could not make a third version"; rm -f "$f"; return; }
create table public.zz_archive_hold_by_test as select * from public.zella_function_archive where migration = :'mig' and signature = :'sig';
delete from public.zella_function_archive where migration = :'mig' and signature = :'sig';
select set_config('zz.sig', :'sig', false);
do $$ begin
  execute regexp_replace(pg_get_functiondef(current_setting('zz.sig')::regprocedure), '\$function\$\s*$', E'-- a third version, made by the test\n$function$');
end $$;
SQL
  third=$("${zq[@]}" -c "select md5(pg_get_functiondef('$sig'::regprocedure))")
  out=$("$REPO/sql/rollback/run.sh" "$rb" -h "$ZPG_HOST" -p "$ZPG_PORT" -U postgres -d "$DB" -q 2>&1)
  if [[ "$out" == *ROLLBACK_DRIFT* ]] && [ "$third" != "$orig" ] && [ "$("${zq[@]}" -c "select md5(pg_get_functiondef('$sig'::regprocedure))")" = "$third" ]; then
    ok "$mig: a third version of $sig with no archive row is refused (ROLLBACK_DRIFT), nothing changed"
  else
    bad "$mig: a third version of $sig with no archive row is refused (got: $(echo "$out" | grep -m1 -E "ERROR|ROLLBACK_" | cut -c1-200))"
  fi
  # put back the file's version (CREATE OR REPLACE keeps the grants) and its archive row
  "${zq[@]}" -f "$f" > /dev/null && "${zq[@]}" -c "insert into public.zella_function_archive select * from public.zz_archive_hold_by_test where true on conflict (migration, signature) do nothing;
                 drop table public.zz_archive_hold_by_test" > /dev/null || bad "$mig: the test could not put the function back"
  rm -f "$f"
  [ "$("${zq[@]}" -c "select md5(pg_get_functiondef('$sig'::regprocedure))")" = "$orig" ] || bad "$mig: the test put back a different $sig"
}
