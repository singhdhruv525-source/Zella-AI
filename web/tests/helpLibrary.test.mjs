// The help library the Zella Voice assistant answers from (docs/help, D-341): bundled and current, and holding only
// public facts written for businesses: no internal or admin material, no secrets, no prices, no ids, no model names.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { HELP_DIR, OUT, buildLibrary, helpFiles } from "../scripts/build-help-library.mjs";

test("the bundle in the edge function is current", () => {
  assert.equal(readFileSync(OUT, "utf8"), buildLibrary());
});

test("the library has the topics the assistant needs", () => {
  const text = buildLibrary();
  for (const topic of ["What Zella Voice does", "The plans", "Signing up", "The card hold", "Billing", "Privacy and safety"]) {
    assert.ok(text.includes(`# ${topic}`), topic);
  }
});

const FORBIDDEN = [
  [/\$\s?\d|\d+\s?(usd|dollars)/i, "a price (prices come only from the Plan step)"],
  [/\b(sk|pk|rk)_(live|test)_|whsec_|api[_ ]?key|secret|password:/i, "a key or secret"],
  [/\bzella_[a-z_]+|platform_admins|service_role|row level security|supabase|postgres/i, "internal names"],
  [/ARCHITECTURE|DECISIONS|MEMORY\.md|\bNN-\d|\bD-\d{2,}|\bREQ-|admin dashboard|platform admin/i, "internal documents"],
  [/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i, "an id"],
  [/\+1\d{10}|\(\d{3}\)\s?\d{3}/, "a phone number"],
  [/@[a-z0-9-]+\.[a-z]/i, "an email address"],
  [/claude|gpt|gemini|llama|sonnet|opus|haiku|anthropic|openai/i, "a model or AI provider name"],
  [/\bZella\b(?! Voice)/, "the brand not in full"],
  [/ - |\u2014/, "a dash in the text"],
];

for (const f of helpFiles()) {
  test(`${f} holds only public facts`, () => {
    const text = readFileSync(join(HELP_DIR, f), "utf8");
    for (const [re, what] of FORBIDDEN) assert.ok(!re.test(text), `${f} has ${what}: ${text.match(re)?.[0]}`);
  });
}
