import { readFileSync } from "node:fs";
import { test } from "node:test";
import assert from "node:assert/strict";
import { canEndSupportAccess, endedMessage, loadProblem, nextCheckIn, sortGrants, stateLabel, supportAccessError } from "./supportAccess.js";

// M14 "End it now" (D-93): owners and admins end Zella Voice support access. The words must never say it ended unless
// the server said it changed, and a failed load must never read as "no access".
test("owners and admins may end support access; nobody else is offered the button", () => {
  assert.equal(canEndSupportAccess("owner"), true);
  assert.equal(canEndSupportAccess("admin"), true);
  for (const r of ["manager", "staff", "viewer", "", null, undefined, "superuser"]) assert.equal(canEndSupportAccess(r), false);
});
test("open grants come first, then the newest", () => {
  const rows = [
    { id: "a", state: "closed", opened_at: "2026-12-04T10:00:00Z" },
    { id: "b", state: "open", opened_at: "2026-12-03T10:00:00Z" },
    { id: "c", state: "expired", opened_at: "2026-12-05T10:00:00Z" },
    { id: "d", state: "open", opened_at: "2026-12-04T12:00:00Z" },
  ];
  assert.deepEqual(sortGrants(rows).map((r) => r.id), ["d", "b", "c", "a"]);
  assert.deepEqual(sortGrants(null), []);
});
test("every state has a word (UX-14); an unknown state is never shown as open", () => {
  assert.equal(stateLabel("open"), "Open now");
  assert.equal(stateLabel("closed"), "Ended");
  assert.equal(stateLabel("expired"), "Ended by itself");
  assert.equal(stateLabel("weird"), "Unknown");
});
test("success words follow what the server changed (UX-2, NN-11)", () => {
  assert.equal(endedMessage({ changed: true }), "Support access ended. Zella Voice support can't open anything more in your account.");
  assert.equal(endedMessage({ changed: false }), "Support access had already ended. Nothing changed.");
  assert.throws(() => endedMessage(null));
  assert.throws(() => endedMessage({}));
});
test("refusals say what happened and that nothing changed (UX-10)", () => {
  assert.match(supportAccessError({ message: "NOT_ALLOWED" }), /owner or admin.*Nothing changed/);
  assert.match(supportAccessError({ message: "MFA_REQUIRED" }), /authenticator app.*Nothing changed/);
  assert.match(supportAccessError({ message: "NOT_FOUND" }), /couldn't find.*Nothing changed/);
  assert.match(supportAccessError({ message: "Failed to fetch" }), /couldn't reach Zella Voice.*don't know whether support access ended/i);
});
test("a failed load is never an empty list", () => {
  assert.equal(loadProblem({ code: "PGRST202", message: "Could not find the function public.zella_support_access_list" }).kind, "not_applied");
  assert.equal(loadProblem({ message: "MFA_REQUIRED" }).kind, "mfa");
  assert.equal(loadProblem({ message: "NOT_ALLOWED" }).kind, "not_allowed");
  assert.equal(loadProblem({ message: "Failed to fetch" }).kind, "error");
  for (const p of [loadProblem({ code: "PGRST202" }), loadProblem({ message: "MFA_REQUIRED" }), loadProblem({ message: "x" })]) assert.ok(p.text.length > 10);
});

// CodeAnt (PR #274, two rounds): the list is read once, so a grant that ends by itself while the page stays open must not
// keep saying "Open now" (UX-1); and the device clock never decides it, because it can be ahead of the database. The
// server's state stands: the page asks the server again when the next open grant should end, and again every 30
// seconds while the server still says open after that time.
test("the server's state stands; the page asks the server again when an open grant should end", () => {
  const now = Date.parse("2026-12-05T12:00:00Z");
  const rows = [
    { id: "a", state: "open", opened_at: "2026-12-05T09:59:00Z", expires_at: "2026-12-05T11:59:00Z" },
    { id: "b", state: "open", opened_at: "2026-12-05T11:00:00Z", expires_at: "2026-12-05T13:00:00Z" },
    { id: "c", state: "closed", opened_at: "2026-12-05T08:00:00Z", expires_at: "2026-12-05T10:00:00Z" },
  ];
  // a is past its end on this device's clock, but the server said open: it stays open, with End it now
  assert.deepEqual(sortGrants(rows).map((r) => `${r.id}:${r.state}`), ["b:open", "a:open", "c:closed"]);
  assert.equal(rows[0].state, "open", "the loaded rows are not changed");
  assert.equal(nextCheckIn(rows, now), 30_000, "past its end here but open on the server: ask again in 30 seconds");
  assert.equal(nextCheckIn([rows[1], rows[2]], now), 60 * 60 * 1000 + 1000, "one second after the next end time");
  assert.equal(nextCheckIn([rows[2]], now), null, "nothing open: nothing to ask");
  assert.equal(nextCheckIn(null, now), null);
  assert.equal(nextCheckIn([{ id: "d", state: "open", opened_at: "2026-12-05T11:00:00Z", expires_at: null }], now), null);
});

// The action is a 44 px touch target (UX-19, D-82) whatever order the stylesheets load in: the shared .zs-btn rules
// (styles/components.css, settings/settings.css) set a smaller min-height with one class, so the 44 px rule needs two
// (CodeAnt nitpick, PR #275).
test("the zs-access-action button keeps its 44 px height over the shared button rules", () => {
  const css = readFileSync(new URL("./settings/settings.css", import.meta.url), "utf8");
  assert.match(css, /\.zs-btn\.zs-access-action\s*\{[^}]*min-height:\s*44px/);
});

// A failed refresh keeps the last rows (useAsync), so the expiry check is armed again when the refresh fails, not only
// when the rows change: a short network error doesn't stop the page asking the server (CodeAnt, PR #274).
test("the expiry check is armed again after a failed refresh", () => {
  const src = readFileSync(new URL("./settings/SupportAccessPanel.jsx", import.meta.url), "utf8");
  const effect = src.match(/const wait = nextCheckIn\(data\);[\s\S]*?\}, \[([^\]]*)\]\);/);
  assert.ok(effect, "the expiry check effect is there");
  assert.deepEqual(effect[1].split(",").map((s) => s.trim()).sort(), ["data", "error", "reload"]);
});
