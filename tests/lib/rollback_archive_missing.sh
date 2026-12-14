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
