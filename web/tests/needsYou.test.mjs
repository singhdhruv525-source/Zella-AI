// The admin Overview's "Needs you" list (src/admin/needsYou.js) against the database function that decides it.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { NEEDS_YOU, attentionAnswer, needsYouRows, needsYouTotal } from "../src/admin/needsYou.js";

const sql = readFileSync(new URL("../../sql/zella_admin_attention.sql", import.meta.url), "utf8");
const body = sql.slice(sql.indexOf("create or replace function public.zella_admin_attention"));
const sqlKinds = [...body.matchAll(/select \d+, '([a-z_]+)'/g)].map((m) => m[1]);
const dash = readFileSync(new URL("../src/OwnerDashboard.jsx", import.meta.url), "utf8");
const nav = dash.slice(dash.indexOf("const NAVIGATION = ["), dash.indexOf("];", dash.indexOf("const NAVIGATION = [")));
const navPaths = Object.fromEntries([...nav.matchAll(/label: "([^"]+)"[^}]*path: "([^"]+)"/g)].map((m) => [m[1], m[2]]));

test("every kind the database returns has words and a page, and nothing extra", () => {
  assert.equal(sqlKinds.length, 15);
  assert.deepEqual([...sqlKinds].sort(), Object.keys(NEEDS_YOU).sort());
});

test("every link goes to a real admin page, at that page's address", () => {
  for (const [kind, k] of Object.entries(NEEDS_YOU)) {
    assert.ok(navPaths[k.page], `${kind}: ${k.page} is not an admin page`);
    assert.ok(k.path === navPaths[k.page] || k.path.startsWith(navPaths[k.page] + "/"), `${kind}: ${k.path} is not under ${navPaths[k.page]}`);
  }
});

test("keeps the database's order and puts blocked businesses right after the urgent kinds", () => {
  const rows = needsYouRows([
    { kind: "alert_urgent", count: 2, oldest_at: "2026-11-30T10:00:00Z" },
    { kind: "incident_open", count: 1 },
    { kind: "refund_requested", count: 3 },
  ], 4);
  assert.deepEqual(rows.map((r) => r.kind), ["alert_urgent", "incident_open", "blocked", "refund_requested"]);
  assert.equal(rows[0].label, "Alerts not acknowledged");
  assert.equal(rows[0].path, "/operations");
  assert.equal(rows[0].oldestAt, "2026-11-30T10:00:00Z");
  assert.equal(rows[2].path, null);
});

test("blocked businesses come first when nothing is urgent, and last when everything is", () => {
  assert.deepEqual(needsYouRows([{ kind: "dead_letter", count: 1 }], 2).map((r) => r.kind), ["blocked", "dead_letter"]);
  assert.deepEqual(needsYouRows([{ kind: "alert_urgent", count: 1 }], 2).map((r) => r.kind), ["alert_urgent", "blocked"]);
  assert.deepEqual(needsYouRows([], 1).map((r) => r.kind), ["blocked"]);
});

test("an unknown kind still shows, in words, without a link; zero, negative and broken rows don't", () => {
  const rows = needsYouRows([{ kind: "new_thing_here", count: 1 }, { kind: "dead_letter", count: 0 }, { kind: "x", count: -1 }, null, { count: 3 }], 0);
  assert.deepEqual(rows, [{ kind: "new_thing_here", label: "Other: new thing here", count: 1, oldestAt: null, path: null, page: null }]);
});

test("the total is a real count or null, never a made-up zero", () => {
  assert.equal(needsYouTotal([{ kind: "dead_letter", count: 2 }], 3), 5);
  assert.equal(needsYouTotal([], 0), 0);
  assert.equal(needsYouTotal(null, null), null);
  assert.equal(needsYouTotal(null, 2), 2);
});

test("an attention answer that isn't a list is a failed read, never an empty Needs you", () => {
  for (const bad of [null, undefined, {}, "[]", 0]) assert.throws(() => attentionAnswer(bad), /couldn't be read/);
  assert.deepEqual(attentionAnswer([]), []);
  const rows = [{ kind: "alert_urgent", count: 1, oldest_at: null }];
  assert.equal(attentionAnswer(rows), rows);
});
