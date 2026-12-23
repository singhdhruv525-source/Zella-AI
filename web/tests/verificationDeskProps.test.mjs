// The Verification desk opens a business, never the setup wizard (CodeAnt on #812): it takes onOpenBusiness only, so a
// caller passing onOpenSetup would be a dead path that looks like it works.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("the Verification desk takes onOpenBusiness only", () => {
  assert.match(src("admin/VerificationDesk.jsx"), /export default function VerificationDesk\(\{ onOpenBusiness \}\)/);
});

test("no caller passes the Verification desk a setup action it never uses", () => {
  const uses = src("OwnerDashboard.jsx").match(/<VerificationDesk[^>]*\/>/g) ?? [];
  assert.ok(uses.length > 0, "OwnerDashboard renders the desk");
  for (const u of uses) assert.doesNotMatch(u, /onOpenSetup/, u);
});
