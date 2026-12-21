// Admin Settings on the owner's UI Kit settings page (owner, 20 Dec 2026): six sections in a side menu, only what is
// platform wide, System in words, roles on Users and access, bills and usage rules on Plans and offers, numbers on
// Overview.   cd web && node --test tests/settingsKit.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { SECTIONS, sectionFrom, sectionPath } from "../src/settings/kit/settingsNav.js";
import { RULE_GROUPS, asText, hourLabel } from "../src/settings/kit/rules.js";
import { LEGAL_KINDS, LEGAL_LABELS, LEGAL_STEPS, NEXT_STEPS, legalAcceptanceText, legalSummary } from "../src/settings/kit/legal.js";
import { EVENT_SOURCES, KEY_WORDS, environmentWords, keyGroups, switchName, switchRows } from "../src/settings/kit/system.js";
import { monthLabel, qualityRows } from "../src/admin/overview/platformNumbers.js";

const src = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("the side menu: six sections, /settings opens Platform, an unknown section opens Platform", () => {
  assert.deepEqual(SECTIONS.map(([k]) => k), ["platform", "rules", "data", "legal", "system", "account"]);
  assert.deepEqual(SECTIONS.map(([, t]) => t), ["Platform", "Rules", "Data and privacy", "Legal", "System", "Your account"]);
  assert.equal(sectionFrom(undefined), "platform");
  assert.equal(sectionFrom("rules"), "rules");
  assert.equal(sectionFrom("constructor"), "platform");
  assert.equal(sectionPath("platform"), "/settings");
  assert.equal(sectionPath("legal"), "/settings/legal");
});

test("the kit parts: Reset and Save stay off until something changes, the active item scrolls into view", () => {
  const parts = src("settings/kit/SettingsParts.jsx");
  assert.match(parts, /disabled=\{!form\.dirty \|\| form\.busy\} onClick=\{form\.cancel\}>Reset</);
  assert.match(parts, /disabled=\{!form\.dirty \|\| form\.busy \|\| disabled\} onClick=\{onSave\}/);
  assert.match(parts, /form\.dirty \? "You have unsaved changes\."/);
  assert.match(parts, /scrollIntoView\?\.\(\{ block: "nearest", inline: "nearest" \}\)/);
  assert.match(parts, /aria-current=\{active === k \? "page" : undefined\}/);
  assert.match(parts, /tw:lg:sticky tw:lg:top-16 tw:lg:w-48/);
  assert.match(parts, /tw:max-w-5xl/);
  // a refusal shows in words and nothing reads as saved
  assert.match(parts, /form\.status\.error \? <span role="alert"/);
});

test("Rules: the same settings and units as the server checks, the hour as a US time", () => {
  const keys = RULE_GROUPS.flatMap(([, , rows]) => rows.map(([k]) => k));
  const edge = readFileSync(new URL("../supabase/functions/owner-provision-business/index.ts", import.meta.url), "utf8");
  const editable = edge.slice(edge.indexOf("const EDITABLE_SETTINGS"), edge.indexOf("function intList"));
  for (const k of keys) assert.match(editable, new RegExp(`\\b${k}: \\{`), `${k} is checked by the server`);
  assert.equal(hourLabel(0), "12:00 AM");
  assert.equal(hourLabel(8), "8:00 AM");
  assert.equal(hourLabel(12), "12:00 PM");
  assert.equal(hourLabel(23), "11:00 PM");
  assert.equal(asText([24, 72]), "24, 72");
  assert.equal(asText(null), "");
  // unpaid bills and calling usage rules are not on Rules any more (owner, 20 Dec 2026)
  assert.doesNotMatch(src("settings/kit/RulesSection.jsx") + src("settings/kit/rules.js"), /payment_grace_days|payment_suspend_after_days|call_usage/);
  assert.match(src("settings/kit/RulesSection.jsx"), /readOnly=\{!owner\}/);
});

test("Legal: every document kind, the steps in order, and the next step the server allows", () => {
  assert.deepEqual(LEGAL_KINDS, Object.keys(LEGAL_LABELS));
  assert.deepEqual(LEGAL_STEPS.map(([k]) => k), ["draft", "in_review", "published", "retired"]);
  assert.deepEqual(NEXT_STEPS.draft, [["in_review", "Send for review"]]);
  assert.equal(NEXT_STEPS.retired, undefined);
  assert.deepEqual(legalSummary([{ status: "draft" }, { status: "in_review" }, { status: "published" }, { status: "retired" }]), { published: 1, waiting: 2 });
  assert.deepEqual(legalSummary(null), { published: 0, waiting: 0 });
  const s = src("settings/kit/LegalSection.jsx");
  assert.match(s, /word=\{move\.to === "published" \? "PUBLISH" : undefined\}/);
  assert.match(s, /confirmReviewed: move\.to === "published"/);
  assert.match(s, /const manage = can\(me, "legal\.manage"\);/);
});

test("System in words: keys as a vendor and its role, never the key's name or a project id", () => {
  const groups = keyGroups([{ key: "TELNYX_API_KEY", label: "x", set: true, required: false, group: "providers" },
    { key: "ZELLA_APP_URL", label: "x", set: false, required: true, group: "core" }, { key: "NEW_THING", label: "A new key", set: false, required: false, group: "odd" }]);
  const json = JSON.stringify(groups);
  assert.doesNotMatch(json, /TELNYX_API_KEY|ZELLA_APP_URL|NEW_THING/);
  assert.match(json, /Telnyx, the phone carrier/);
  assert.match(json, /Missing, needed/);
  assert.match(json, /A new key/);
  for (const [k, w] of Object.entries(KEY_WORDS)) assert.doesNotMatch(w, new RegExp(k), k);
  assert.equal(switchName("sms_live"), "Texts");
  assert.equal(switchName("payments_live"), "Payments");
  assert.doesNotMatch(switchName("brand_new_live"), /_/);
  assert.deepEqual(switchRows([{ key: "sms_live", on: true }, { key: "email_live", on: "yes" }]).map((r) => [r.name, r.on]), [["Emails", false], ["Texts", true]]);
  assert.equal(environmentWords({ projectRef: "abc" }), "Production");
  assert.ok(EVENT_SOURCES.every(([n]) => !/\/webhook|functions\/v1/.test(n)), "no endpoint addresses on screen");
  const page = src("settings/kit/SystemSection.jsx");
  assert.doesNotMatch(page, /<code>|c\.key|f\.key|projectRef/);
});

test("roles, permissions and the sign in policy are on Users and access, in kit cards, without permission keys", () => {
  const roles = src("admin/RolesAccess.jsx");
  assert.match(src("UsersAccess.jsx"), /<RolesAccess me=\{me\} onAsked=\{\(\) => setRequestsKey\(\(k\) => k \+ 1\)\} \/>/);
  assert.match(roles, /canEdit=\{d\.canEdit && can\(me, "roles\.manage"\)\}/);
  assert.doesNotMatch(roles, /\{perm\}<|admins\.manage, roles\.manage/, "no permission key on screen");
  assert.match(roles, /SignInPolicy/);
});

test("Plans and offers: unpaid bills and calling usage rules, saved only through the server's checked settings", () => {
  const b = src("admin/plansKit/BillingRules.jsx");
  assert.match(b, /callOwnerFunction\("platform_setting_save", \{ key: k, value: v\[k\] \}\)/);
  assert.match(b, /readOnly=\{!isOwner\}/);
  assert.doesNotMatch(b, /payment_auto_suspend", value/, "automatic suspension is not changed here");
  const page = src("admin/plansKit/PlansOffersPage.jsx");
  assert.match(page, /<UnpaidBillsCard isOwner=\{isOwner\} \/><CallingUsageRules \/>/);
  assert.match(page, /<CallingUsageLedger \/>/);
  assert.doesNotMatch(src("settings/CallingUsagePanels.jsx"), /provider_call_id|x\.user_id/, "no raw ids on the usage ledger");
});

test("Overview: the platform numbers, in words, for admins who may see them", () => {
  assert.equal(monthLabel("2026-12"), "Dec 2026");
  assert.equal(monthLabel("2026-01"), "Jan 2026");
  assert.equal(monthLabel("bad"), "bad");
  const rows = qualityRows({ duplicatesOpen: 2, onboardingStalled: 5 }, { integrations: { failing: 0, total: 0 } });
  assert.deepEqual(rows.find(([l]) => l === "Businesses in setup for over 7 days"), ["Businesses in setup for over 7 days", "5"]);
  assert.deepEqual(rows.find(([l]) => l === "Team members without a business"), ["Team members without a business", "Not available"], "unknown is never 0");
  assert.match(src("OwnerOverview.jsx"), /\{showNumbers && <PlatformNumbers \/>\}/);
  assert.equal((src("OwnerDashboard.jsx").match(/<OwnerOverview showNumbers=\{can\("analytics\.view"\)\}/g) ?? []).length, 2);
});

test("Business onboarding (Delete draft, retries) moved to the Businesses page, not lost", () => {
  // one element for both Businesses lists, the phone's and the computer's (settingsKitFollowups.test.mjs)
  assert.match(src("OwnerDashboard.jsx"), /const onboardingAfter = <div className="tw:mt-6"><Onboarding me=\{me\}/);
  assert.match(src("BusinessesPage.jsx"), /\{after\}/);
});

test("the maintenance notice says what it does: nothing is blocked", () => {
  const p = src("settings/kit/PlatformSection.jsx");
  assert.match(p, /Calls are still answered, and nothing is blocked\./);
  assert.doesNotMatch(p, /pages are read only/);
  assert.match(p, /allowed=\{isPlatformOwner\(me\) \|\| me\?\.role === "super_admin"\}/);
});

// CodeAnt on #883 (4993579098, 4993581716): the card says the published version's acceptance rule, never the first
// (newest) version's, which may be a draft with another rule
test("a legal card's acceptance words come from its published version", () => {
  const docs = [
    { kind: "terms", status: "draft", requires_acceptance: false },
    { kind: "terms", status: "published", requires_acceptance: true },
    { kind: "privacy", status: "draft", requires_acceptance: true },
    { kind: "privacy", status: "published", requires_acceptance: false },
    { kind: "dpa", status: "in_review", requires_acceptance: true },
  ];
  assert.equal(legalAcceptanceText(docs, "terms"), "Business owners must accept the published version.");
  assert.equal(legalAcceptanceText(docs, "privacy"), "Business owners don't need to accept the published version.");
  assert.equal(legalAcceptanceText(docs, "dpa"), "No version is published yet.");
  assert.equal(legalAcceptanceText(null, "terms"), "No version is published yet.");
  assert.match(src("settings/kit/LegalSection.jsx"), /description=\{legalAcceptanceText\(d\.docs, kind\)\}/);
});

// CodeAnt on #883 (4993580809): the logo upload is reachable by keyboard, with a visible focus ring on its label
test("the logo upload can be reached and seen by keyboard", () => {
  const s = src("settings/kit/PlatformSection.jsx");
  assert.doesNotMatch(s, /type="file" hidden/);
  assert.match(s, /<input type="file" className="tw:sr-only"/);
  assert.match(s, /tw:focus-within:ring-2/);
});
