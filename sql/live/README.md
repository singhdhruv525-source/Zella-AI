# sql/live: proof that the repository rebuilds production

- `fingerprint.sql`: one read-only query that fingerprints the structure the app owns (functions, columns, triggers,
  policies, indexes in `public`, plus storage policies), in 256 groups.
- `production.fingerprint`: its result on production, captured read only. 9 Dec 2026 pm, after the maximum safe deploy set: 256 groups, 6,530 items.
- `../MANIFEST`: the apply order after `../baseline`.
- `production_text.sql`: test builds only (`tests/lib/build_live.sh` runs it after the manifest; never production).
  The fingerprint ignores comments, but md5 version guards don't: production holds 11 functions with their comments
  removed (checked read only on 12 Dec 2026; same logic, only comments differ), so this swaps in production's exact
  text for them. After it, every public function's md5 equals production's (1,711 functions, aggregate `eee7dc86`:
  `md5(string_agg(signature || '|' || md5(pg_get_functiondef), E'\n' order by signature collate "C"))`).
  When a later apply leaves another function differing only in comments, add it here.

Check: `tests/lib/live_check.sh` (isolated Postgres only). It builds `sql/baseline` plus `sql/MANIFEST` and must print
`PASS the repository rebuilds production`.

After every production apply, in the same pull request:
1. append the file to `sql/MANIFEST`;
2. run `fingerprint.sql` read only on production and replace `production.fingerprint` (group and first 8 characters of
   each hash);
3. run `tests/lib/live_check.sh` and include its PASS line in the pull request.

A FAIL names the groups that differ. To see which items, run the item list of `fingerprint.sql` for those groups on
both sides (read only on production) and compare.
