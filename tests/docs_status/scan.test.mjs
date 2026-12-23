// Unit tests for the applied status check. Run: node --test tests/docs_status/scan.test.mjs
import { test } from "node:test";
import assert from "node:assert/strict";
import { appliedDates, claims } from "./scan.mjs";
import { check } from "./applied_test.mjs";

const MANIFEST = `# heading zella_not_a_line
zella_first
zella_a        # 20 Dec 2026, migration log 20261220094858 (owner approved)
zella_b        # max 15, b2_part1; same send
zella_c        # held set 12 Dec, part 1 (5 of 16); SQL editor, no log row
zella_d        # log 20261207185529 (#727)
`;
const MIG = ["zella_first", "zella_a", "zella_b", "zella_c", "zella_d", "zella_pending"];
const bad = (text) => check([["docs/X.md", text]], MANIFEST, MIG, []);

test("the day each file was applied, from every way sql/MANIFEST writes it", () => {
  assert.deepEqual([...appliedDates(MANIFEST)], [["zella_first", "by 30 Nov 2026"], ["zella_a", "20 Dec 2026"], ["zella_b", "9 Dec 2026"], ["zella_c", "12 Dec 2026"], ["zella_d", "7 Dec 2026"]]);
});

test("the wordings it catches", () => {
  for (const t of [
    "Refused by the database (`sql/zella_a.sql`, built, not applied).",
    "A guard (built, not applied: `sql/zella_a.sql`) does it.",
    "Its fix is built, not applied (`sql/zella_a.sql`).",
    "**Built switched off, not applied or deployed** (`sql/zella_a.sql`, billing-api).",
    "Built in `sql/zella_a.sql`, not applied yet.",
    "The file `sql/zella_a.sql` isn't applied.",
    "`sql/zella_a.sql` has not been applied.",
    "This extends the unapplied `sql/zella_a.sql`.",
    "Built in `sql/zella_a.sql`,\nbuilt, not\napplied; more later.",
    "| `zella_a.sql` | a table; needs `zella_pending.sql`; **built, not applied** | No |",
    "| D-1 | 1 Dec 2026 | Decided (built, not applied) | Some rule | `sql/zella_a.sql` |",
  ]) assert.equal(bad(t).length, 1, t);
  assert.match(bad("One.\n\nTwo (`sql/zella_a.sql`, not applied).")[0], /^docs\/X\.md:3: says "not applied" about zella_a \(applied 20 Dec 2026\)$/);
});

test("the wordings it leaves alone", () => {
  for (const t of [
    "Refused by the database (`sql/zella_pending.sql`, built, not applied).",
    "Refused (`sql/zella_a.sql`, applied 20 Dec 2026; its switch is off).",
    "It was changed in place, because `sql/zella_a.sql` was not applied anywhere.",
    "It extended the then unapplied `sql/zella_a.sql`.",
    "`sql/zella_a.sql` was merged and not applied then.",
    "Built, not applied.",                                     // names nothing: never guessed at
    "`sql/zella_a.sql` (applied 20 Dec 2026) and `sql/zella_pending.sql` (not applied).",
    "`sql/zella_a.sql` is live. A later file is not applied.",
    "| `zella_pending.sql` | needs `zella_a.sql`; **built, not applied** | No |",
    "- `sql/zella_a.sql` makes the table.\n- The next part is not applied.",
    "```\nsql/zella_a.sql not applied\n```",
  ]) assert.deepEqual(bad(t), [], t);
});

test("two files in one sentence: each claim goes to its own", () => {
  const c = claims("The queue (`sql/zella_a.sql`, not applied) and the job (`sql/zella_pending.sql`, not applied).", MIG);
  assert.deepEqual(c.map((x) => x.names), [["zella_a"], ["zella_pending"]]);
});

test("an exception holds for its own file and migration only, and is a problem once nothing needs it", () => {
  const w = [{ file: "R.md", migration: "zella_a", why: "x" }];
  const line = "Rule (`sql/zella_a.sql`, built, not applied yet).";
  assert.deepEqual(check([["R.md", line]], MANIFEST, MIG, w), []);
  assert.equal(check([["R.md", line], ["O.md", line]], MANIFEST, MIG, w).length, 1);
  assert.match(check([["R.md", "Rule (`sql/zella_a.sql`, applied 20 Dec 2026)."]], MANIFEST, MIG, w)[0], /no longer needed/);
});
