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

// ---------- not in this plan, over the list's limit, and the database's own technical sentences ----------
import vm from "node:vm";
import { authErrorIs } from "../src/authCodes.js";
import { answeredTile } from "../src/business/vitals.js";

test("another meaning has its own words: not in this plan, no business, not available yet", () => {
  const price = src("admin/priceList.js");
  assert.match(price, /const NOT_IN_PLAN = "Not in this plan";/);
  assert.equal(price.match(/return cell\(NOT_IN_PLAN\);/g)?.length, 2);
  assert.doesNotMatch(price, /cell\("Not available"\)/);
  // left as it is on purpose: under "Answered by the AI", "Over 100 calls" would read as the AI answering that many
  assert.deepEqual(answeredTile({ data: { rows: new Array(100).fill({}), total: 240 } }), { label: "Answered by the AI", value: "Not available", note: "Over 100 calls, see AI and phone" });
  assert.match(src("admin/opsKit/Monitoring.jsx"), /: e\.business_id \? "Unknown business" : "No business"\}/);
  assert.match(src("admin/aiphone/NumbersView.jsx"), /value="Carrier checks aren't built" right=\{<Tag>Not available yet<\/Tag>\}/);
  assert.match(src("settings/CallingUsagePanels.jsx"), /\["Used so far", a\.percent_used == null \? EMPTY : `\$\{a\.percent_used\}%`\]/);
});

test("the database's own technical sentence is never shown; Zella Voice's own refusals still are", () => {
  const source = src("BusinessShared.jsx");
  const start = source.indexOf("const NEEDS_UPDATE");
  const end = source.indexOf("return message;\n};", start) + "return message;\n};".length;
  const context = vm.createContext({ authErrorIs });
  vm.runInContext(`${source.slice(start, end).replaceAll("export ", "")}; this.friendly = friendly;`, context);
  const f = context.friendly;
  const plain = /^That didn't work\. Try again, or contact Zella Voice support if it keeps happening\. Reference: /;
  assert.match(f({ code: "PGRST116", message: "JSON object requested, multiple (or no) rows returned" }), plain);
  assert.equal(f({ code: "PGRST116", message: "JSON object requested, multiple (or no) rows returned" }).endsWith("Reference: PGRST116."), true);
  assert.match(f({ code: "23505", message: 'duplicate key value violates unique constraint "customers_pkey"' }), plain);
  // the database refusing this role says so, in the words Settings uses, not a reference number (audit of #1015)
  assert.equal(f({ code: "42501", message: 'new row violates row-level security policy for table "customers"' }), "Your role can't change this. Ask an owner or admin.");
  assert.equal(f({ code: "42501", message: "permission denied for table customers" }), "Your role doesn't allow this. Ask an owner or admin.");
  assert.match(src("settings/crm/settingsApi.js"), /"row-level security": "Your role can't change this\. Ask an owner or admin\."/);
  // a plain raise (P0001) is a sentence written for people, and a code with its detail keeps its own handling
  assert.equal(f({ code: "P0001", message: "Pick a time in the future." }), "Pick a time in the future.");
  assert.equal(f({ code: "22023", message: "BAD_FIELD:Name" }), "BAD_FIELD:Name");
  assert.match(f({ code: "42501", message: "PAYMENT_REQUIRED" }), /^The Zella Voice plan payment failed/);
  // no code at all (a message this app wrote): shown as written
  assert.equal(f({ message: "Choose a customer first." }), "Choose a customer first.");
});
