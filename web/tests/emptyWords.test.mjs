// What a screen says when there is nothing to show (owner, 25 Dec 2026; docs/WRITING.md, D-317): nothing yet is 0 or a
// plain "No ... yet"; an empty value is the lone en dash; something that needs setting up first is "Not set up"; and
// "Not available" is only for a number the app couldn't read. A read that hasn't answered yet shows "…".
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { billView, costRows } from "../src/business/billingTab.js";
import { balanceFacts } from "../src/admin/providers.js";
import { providerWord } from "../src/admin/aiphone/kitWords.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");
const Z = "America/New_York";

test("needs setting up first: Not set up, and Not available stays for what couldn't be read", () => {
  // no plan saved: the monthly total needs the plan first
  assert.equal(billView({ plan: null, lines: [], monthly_total_minor: null }, Z).total, "Not set up");
  // a plan is saved and the total still didn't come: that is a read that failed
  assert.equal(billView({ plan: { tier: "nova", price_minor: 49900 }, lines: [], monthly_total_minor: null }, Z).total, "Not available");
  assert.equal(billView({ plan: null, lines: [], monthly_total_minor: 0 }, Z).total, "$0.00");
  const period = { from: "2026-11-01T04:00:00Z", to: "2026-12-01T05:00:00Z", paid_minor: 50860 };
  // a unit cost isn't entered: the cost is setup still to do, and the margin that needs it is an empty value
  const unset = costRows({ missing_costs: ["sms_part"], periods: [{ ...period, cost_minor: null, margin_minor: null, margin_percent: null }] }, Z);
  assert.deepEqual([unset.rows[0].cost, unset.rows[0].margin], ["Not set up", "–"]);
  assert.match(unset.note, /texts/);
  // nothing is named as missing and the cost still didn't come: not read
  const unread = costRows({ missing_costs: [], periods: [{ ...period, cost_minor: null, margin_minor: null, margin_percent: null }] }, Z);
  assert.deepEqual([unread.rows[0].cost, unread.rows[0].margin], ["Not available", "Not available"]);
  assert.equal(balanceFacts("telnyx", { telnyx: { available: false, reason: "key not added" } })[0][1], "Not set up");
  assert.equal(balanceFacts("telnyx", {})[0][1], "Not available");
  assert.deepEqual(providerWord({}, true), ["Not checked yet", "grey"]);
});

test("nothing yet: a sentence that says what is missing, never Not available", () => {
  const reports = src("BusinessMore.jsx");
  assert.match(reports, /value=\{r\.avg \? clock\(r\.avg\) : !r\.calls \? "No calls yet" : r\.answered \? EMPTY : "No answered calls yet"\}/);
  assert.match(reports, /value=\{r\.noShowRate == null \? `No finished \$\{term\("appointments"\)\.toLowerCase\(\)\} yet` : `\$\{r\.noShowRate\}%`\}/);
  assert.match(src("ReviewsPage.jsx"), /counts\.average \?\? "No ratings yet"/);
  const health = src("admin/opsKit/HealthTab.jsx");
  // only when the runs were read (o.workflows): a part that didn't come still says Not available
  assert.match(health, /note=\{o\.workflows && o\.success_rate == null \? "No finished runs yet" : `Success rate \$\{pct\(o\.success_rate\)\}`\}/);
  assert.match(health, /value=\{o\.workflows && o\.workflows\.avg_seconds == null \? "No finished runs yet" : durationText\(o\.workflows\?\.avg_seconds\)\}/);
});

test("an empty value is the lone en dash", () => {
  assert.match(src("admin/BillingRecords.jsx"), /: <EmptyValue label="No PDF" \/>; \}\],/);
  assert.match(src("settings/BillingPanels.jsx"), /if \(type === "ours"\) return EMPTY;[^\n]*: EMPTY; \}\],/);
  assert.match(src("settings/panels/SecurityRefusals.jsx"), /<td>\{r\.ip \?\? EMPTY\}<\/td>/);
});

test("still loading shows …, not Not available", () => {
  const card = src("admin/overview/AiShareCard.jsx");
  assert.match(card, /\(known \? "No calls yet" : loading \? "…" : "Not available"\)/);
  assert.match(card, /typeof answering === "number" \? answering\.toLocaleString\(\) : loading \? "…" : "Not available"/);
  const o = src("OwnerOverview.jsx");
  assert.match(o, /show=\{show\} loading=\{r\.status === "loading"\} \/>/);
  assert.match(o, /: r\.status === "loading" \? "…" : "Answering not available"\}/);
  const integ = src("admin/opsKit/IntegrationsTab.jsx");
  assert.equal(integ.match(/state\.status === "loading" \? "…" : "(Answering not|Not) available"/g)?.length, 2);
  assert.match(src("admin/opsKit/HealthTab.jsx"), /\{answers\.loading \? "…" : "Not available"\}/);
});

test("a count that couldn't be read is never sent as 0", () => {
  const fn = readFileSync(new URL("../supabase/functions/owner-provision-business/settings.ts", import.meta.url), "utf8");
  const quality = fn.slice(fn.indexOf("data_quality: async"), fn.indexOf("legal_list: async"));
  assert.doesNotMatch(quality, /\?\? 0/);
  assert.equal(quality.match(/qualityCount\(/g)?.length, 5);
  assert.match(fn, /return res\.error \|\| typeof res\.count !== "number" \? null : res\.count;/);
});
