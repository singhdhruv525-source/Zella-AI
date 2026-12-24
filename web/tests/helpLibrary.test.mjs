// The help library the Zella Voice assistant answers from (docs/help, D-343): bundled and seeded from the same files,
// organized by topic with a source note each, and holding only public facts written for businesses: no internal or
// admin material, no secrets, no prices, no ids, no model names, no other business.
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createHash } from "node:crypto";
import { OUT, SEED, articles, buildLibrary, parseArticle } from "../scripts/build-help-library.mjs";
import { RECEPTIONIST } from "../src/receptionistName.js";

test("the bundle is current, and the first published version stays as it was applied", () => {
  assert.equal(readFileSync(OUT, "utf8"), buildLibrary());
  assert.equal(createHash("md5").update(readFileSync(SEED)).digest("hex"), "8ffe98daf93682d32cd3f6ceb6eeb8b1");
});

test("the library covers how Zella Voice works, by topic", () => {
  const all = articles();
  const topics = new Set(all.map((a) => a.topic));
  for (const t of ["product", "ava", "crm", "plans", "phone", "integrations", "billing", "signup", "privacy", "account", "app", "support"]) assert.ok(topics.has(t), t);
  const titles = all.map((a) => a.title);
  for (const t of [`What ${RECEPTIONIST} does on a call`, "Texts and email", "The CRM", "Plans and add ons", "Phone numbers", "Texting registration", "Integrations",
    "Billing", "Signing up", "The card hold", "Privacy and recording", "Signing in and two step sign in", "Your team and their access", "The Zella Voice app", "Getting help"]) {
    assert.ok(titles.includes(t), t);
  }
  assert.equal(new Set(all.map((a) => a.slug)).size, all.length, "slugs are unique");
  for (const a of all) assert.ok(a.source.length > 3, `${a.slug} has a source note`);
});

test("a file without its comment line is refused", () => {
  assert.throws(() => parseArticle("# Title\nbody", "x.md"));
});

const FORBIDDEN = [
  [/\$\s?\d|\d+\s?(usd|dollars)/i, "a price (prices come only from the Plan step)"],
  [/\b(sk|pk|rk)_(live|test)_|whsec_|api[_ ]?key|secret|password:/i, "a key or secret"],
  [/\bzella_[a-z_]+|platform_admins|service_role|row level security|supabase|postgres|n8n|vapi|telnyx|resend/i, "internal names"],
  [/ARCHITECTURE|DECISIONS|MEMORY\.md|\bNN-\d|\bD-\d{2,}|\bREQ-|admin dashboard|platform admin/i, "internal documents"],
  [/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/i, "an id"],
  [/\+1\d{10}|\(\d{3}\)\s?\d{3}/, "a phone number"],
  [/@[a-z0-9-]+\.[a-z]/i, "an email address"],
  [/claude|gpt|gemini|llama|sonnet|opus|haiku|anthropic|openai/i, "a model or AI provider name"],
  [/\bZella\b(?! Voice)/, "the brand not in full"],
  [/ - |\u2014/, "a dash in the text"],
];
for (const a of articles()) {
  test(`${a.slug} holds only public facts`, () => {
    const text = `${a.title}\n${a.body}`;
    for (const [re, what] of FORBIDDEN) assert.ok(!re.test(text), `${a.slug} has ${what}: ${text.match(re)?.[0]}`);
  });
}
