// Signups under Businesses (D-348 layout; owner, 21 Dec 2026: "there be a new Signups option that should be part of
// Business; whoever tries to signup comes there, then it will automatically show in business list"; the mock-ups
// signups2-* approved the same day): the list's status tabs and words, one signup's tabs (the business page's look),
// the old addresses, the sidebar's sub items and the Businesses list's "Came from". The rules are the database's
// (sql/zella_signup_drafts.sql zella_admin_signups, sql/zella_admin_businesses_signups.sql); these say them in words.
// node --test web/tests/signupsUnderBusiness.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import {
  STATUS_TABS, SIGNUP_TABS, beforeSubmit, bucketBadge, bucketOf, holdWords, listEmpty, signupHeader, signupLegacyTarget, signupPath, signupTabOf, stageWords, statusTabOf,
  stepsForTab, whereWords,
} from "../src/admin/signups/signupsList.js";
import { cameFromWords, stageCell } from "../src/businessList.js";
import { ADMIN_SECTIONS, sectionLinks, subNavOf } from "../src/navigation/adminSections.js";
import { RECEPTIONIST } from "../src/receptionistName.js";

const src = (p) => readFileSync(new URL(`../src/${p}`, import.meta.url), "utf8");
const sql = readFileSync(new URL("../../sql/zella_signup_drafts.sql", import.meta.url), "utf8");

test("the list's status tabs are the server's buckets, in the mock-up's order, and the address keeps the tab", () => {
  assert.deepEqual(STATUS_TABS.map((t) => t.label), ["In progress", "Waiting for review", "Changes asked", "Approved", "Declined", "Removed", "All"]);
  assert.deepEqual(STATUS_TABS.map((t) => t.key), ["progress", "waiting", "changes", "approved", "declined", "removed", "all"]);
  // every tab is one the server accepts (zella_admin_signups' p_status)
  const accepted = sql.match(/v_status not in \(([^)]+)\)/)[1].match(/'([a-z]+)'/g).map((x) => x.slice(1, -1));
  assert.deepEqual([...accepted].sort(), STATUS_TABS.map((t) => t.key).sort());
  assert.equal(statusTabOf("waiting"), "waiting");
  assert.equal(statusTabOf("nonsense"), "all");
  assert.equal(statusTabOf(null), "all");
  // the old queue's and drafts' addresses still land on their tab
  assert.equal(statusTabOf("drafts"), "progress");
  assert.equal(statusTabOf("changes"), "changes");
});

test("each row's status badge and where it is, in words", () => {
  assert.deepEqual(bucketBadge("waiting"), { tone: "info", label: "Waiting for review" });
  assert.deepEqual(bucketBadge("progress"), { tone: "neutral", label: "In progress" });
  assert.deepEqual(bucketBadge("changes"), { tone: "warning", label: "Changes asked" });
  assert.deepEqual(bucketBadge("approved"), { tone: "success", label: "Approved" });
  assert.deepEqual(bucketBadge("declined"), { tone: "danger", label: "Declined" });
  assert.deepEqual(bucketBadge("removed"), { tone: "neutral", label: "Removed" });
  assert.deepEqual(bucketBadge("?"), { tone: "neutral", label: "Unknown" });
  const zone = "America/New_York";
  assert.equal(whereWords({ bucket: "progress", step: { n: 4, of: 9 } }, zone), `Step 4 of 9, Teach ${RECEPTIONIST}`);
  assert.equal(whereWords({ bucket: "waiting", submitted_at: "2026-11-21T14:31:00Z" }, zone), "Submitted Nov 21, 9:31 AM");
  assert.equal(whereWords({ bucket: "changes" }, zone), "Waiting for the business to make the changes");
  assert.equal(whereWords({ bucket: "approved", decided_at: "2026-11-20T21:12:00Z", decided_by_name: "Alex Example" }, zone), "Approved Nov 20, 4:12 PM by Alex Example");
  assert.equal(whereWords({ bucket: "approved", decided_at: "2026-11-19T15:05:00Z", automatic: true }, zone), "Approved Nov 19, 10:05 AM automatically");
  assert.equal(whereWords({ bucket: "declined", status: "refunded", decided_at: "2026-11-19T15:05:00Z" }, zone), "Declined Nov 19, 10:05 AM, refunded");
  assert.equal(whereWords({ bucket: "removed", removed_reason: "inactive" }, zone), "Removed after 30 days without a change");
  assert.equal(whereWords({ bucket: "removed", removed_reason: "spam" }, zone), "Removed: spam or not a real business");
});

test("the card hold column: held with its end date, released, not paid, or none", () => {
  const zone = "America/New_York";
  assert.deepEqual(holdWords({ hold: { state: "held", deadline: "2026-12-27T14:15:00Z" } }, zone), { tone: "success", label: "Held, ends Dec 27" });
  assert.deepEqual(holdWords({ hold: { state: "ending", deadline: "2026-12-24T14:15:00Z" } }, zone), { tone: "warning", label: "Held, ends Dec 24" });
  assert.deepEqual(holdWords({ hold: { state: "released" } }, zone), { tone: "neutral", label: "Hold released" });
  assert.deepEqual(holdWords({ hold: { state: "captured" } }, zone), { tone: "success", label: "Charged" });
  assert.deepEqual(holdWords({ not_paid: true }, zone), { tone: "neutral", label: "Not paid yet" });
  assert.equal(holdWords({ bucket: "approved" }, zone), null);
});

test("a status's tab is the server's bucket; what the business must still do before Submit", () => {
  const sqlBucket = sql.slice(sql.indexOf("create or replace function public.zella_signup_bucket"), sql.indexOf("-- 4. one row of the Drafts list"));
  for (const [status, bucket] of [["started", "progress"], ["held", "progress"], ["checklist_done", "progress"], ["submitted", "waiting"], ["changes_requested", "changes"],
    ["approved", "approved"], ["live", "approved"], ["declined", "declined"], ["refunded", "declined"], ["abandoned", "removed"]]) {
    assert.equal(bucketOf(status), bucket, status);
  }
  assert.match(sqlBucket, /when a\.status = 'submitted' then 'waiting'/);
  const steps = [{ key: "account", business_only: true, done: true }, { key: "consent", business_only: true, done: true }, { key: "payment", business_only: true, done: false },
    { key: "id", business_only: true, done: false }, { key: "test_call", business_only: true, done: false }, { key: "teach.hours", by: "zella_voice", done: true },
    { key: "phone", by: "zella_voice", done: true }];
  assert.deepEqual(beforeSubmit(steps), ["Authorize the card", "Upload their photo ID", "Check the 2 steps Zella Voice filled in", "Press Submit"]);
  assert.deepEqual(beforeSubmit([]), ["Press Submit"]);
});

test("an approved signup's stage in All businesses", () => {
  assert.deepEqual(stageWords("live"), { tone: "success", label: "Live" });
  assert.deepEqual(stageWords("setting_up"), { tone: "warning", label: "Setting up" });
  assert.equal(stageWords(null), null);
});

test("each tab's empty state says what shows there", () => {
  for (const t of STATUS_TABS) {
    const [title, text] = listEmpty(t.key, false);
    assert.ok(title && text, t.key);
    assert.doesNotMatch(title + text, /[\u2014]|--/);
  }
  assert.deepEqual(listEmpty("all", true), ["No matching signups", "Try a different name or email."]);
});

test("one signup opens with the business page's tabs; each tab shows its steps", () => {
  assert.deepEqual(SIGNUP_TABS.map((t) => t.label), ["Overview", "Signup", "Business details", `${RECEPTIONIST} and Teach`, "Phone", "Billing", "Activity", "Chat"]);
  assert.equal(signupTabOf("billing"), "billing");
  assert.equal(signupTabOf("nope"), "overview");
  const steps = ["account", "consent", "business", "teach.top_questions", "voice", "plan", "review", "payment", "teach.services", "teach.hours",
    "teach.service_area", "teach.questions", "teach.emergencies", "teach.transfers", "teach.never_say", "id", "phone", "notifications", "test_call"].map((key) => ({ key }));
  assert.equal(stepsForTab("signup", steps).length, 19);
  assert.deepEqual(stepsForTab("details", steps).map((s) => s.key), ["business", "plan"]);
  assert.deepEqual(stepsForTab("ava", steps).map((s) => s.key), ["voice", "teach.top_questions", "teach.services", "teach.hours", "teach.service_area",
    "teach.questions", "teach.emergencies", "teach.transfers", "teach.never_say"]);
  assert.deepEqual(stepsForTab("phone", steps).map((s) => s.key), ["phone", "notifications", "test_call", "id"]);
  assert.deepEqual(stepsForTab("billing", steps).map((s) => s.key), ["review", "payment"]);
  assert.deepEqual(stepsForTab("overview", steps), []);
});

test("addresses: one signup and its tab; the old draft and queue addresses still open it", () => {
  const id = "5e000000-0000-0000-0000-0000000000a1";
  assert.equal(signupPath(null), "/signups");
  assert.equal(signupPath(id), `/signups/${id}`);
  assert.equal(signupPath(id, "overview"), `/signups/${id}`);
  assert.equal(signupPath(id, "billing"), `/signups/${id}/billing`);
  assert.equal(signupLegacyTarget(`/signups/draft-${id}`), `/signups/${id}/signup`);
  assert.equal(signupLegacyTarget("/signups"), null);
  assert.equal(signupLegacyTarget(`/signups/${id}`), null);
  assert.equal(signupLegacyTarget("/signups/draft-nope"), null);
});

test("the header: the status, the hold, one line and its facts, never a phone number", () => {
  const zone = "America/New_York";
  const row = { business_name: "Example Pipe Pros", industry: "Plumbing", bucket: "waiting", plan: { tier: "nova", interval: "monthly" },
    submitted_at: "2026-11-21T14:31:00Z", started_at: "2026-12-21T14:00:00Z", email_masked: "jo•••@pipepros.example.com", hold: { state: "held", deadline: "2026-12-27T14:15:00Z" } };
  const h = signupHeader(row, zone);
  assert.equal(h.name, "Example Pipe Pros");
  assert.deepEqual(h.badges.map((b) => b.label), ["Waiting for review", "Card held, ends Dec 27"]);
  assert.equal(h.line, "Plumbing, Nova plan, monthly. Submitted Nov 21, 9:31 AM");
  assert.deepEqual(h.meta.map((m) => m.text), ["jo•••@pipepros.example.com", "Started Dec 21, 2026"]);
  const p = signupHeader({ bucket: "progress", step: { n: 2 }, started_at: "2026-12-21T14:00:00Z" }, zone);
  assert.equal(p.name, "Not named yet");
  assert.equal(p.line, "Step 2 of 9, Your calls");
  assert.doesNotMatch(JSON.stringify(h) + JSON.stringify(p), /phone/i);
});

test("All businesses says where each business came from", () => {
  assert.equal(cameFromWords({ cameFrom: "self_signup" }), "Self signup");
  assert.equal(cameFromWords({ cameFrom: "team" }), "Created by Zella Voice");
  assert.equal(cameFromWords({}), null);   // an older server sends nothing: no column
  // an approved self signup being set up says so, not "Draft" with the team's next step
  assert.deepEqual(stageCell({ onboarding_status: "started", cameFrom: "self_signup" }), { label: "Setting up", tone: "warning", note: "" });
  assert.equal(stageCell({ onboarding_status: "started", cameFrom: "team" }).label, "Draft");
});

test("the sidebar: Businesses opens All businesses, Signups and Verification under it, with no row of links on top", () => {
  const biz = ADMIN_SECTIONS.find((s) => s.key === "Businesses");
  assert.deepEqual(biz.pages, ["Businesses", "Signups", "Verification"]);
  assert.deepEqual(subNavOf(biz).map((x) => [x.page, x.label]), [["Businesses", "All businesses"], ["Signups", "Signups"], ["Verification", "Verification"]]);
  assert.deepEqual(sectionLinks("Signups", () => true), []);
  assert.deepEqual(subNavOf(ADMIN_SECTIONS.find((s) => s.key === "Security")), []);
});

test("the wiring: kit components, the business page's header, the list call, the counts badge, the Came from column", () => {
  const list = src("admin/signups/SignupsPage.jsx"), page = src("admin/signups/SignupPage.jsx"), dash = src("OwnerDashboard.jsx"), biz = src("BusinessesPage.jsx");
  const api = src("admin/signups/signupsApi.js");
  for (const f of [list, page]) {
    assert.match(f, /from "@\/components\/ui\//);
    assert.doesNotMatch(f, /#[0-9a-fA-F]{3,6}\b/);   // tokens only
    // only the contact details a team member asks for (shown on request, audited) carry a phone number
    assert.doesNotMatch(f.replaceAll("contact.phone", ""), /\.phone\b(?!_masked)/);
  }
  assert.doesNotMatch(list, /\.phone|phone_masked|forward_number/);   // the list reads no phone field at all
  assert.match(api, /zella_admin_signups", \{ p_status: status, p_search: search \|\| null, p_limit: limit, p_offset: offset \}/);
  assert.match(page, /import BusinessHeader from "\.\.\/\.\.\/business\/BusinessHeader\.jsx"/);
  assert.match(page, /saveDraftStep\(id, kind, data, draft\.version\)/);
  assert.match(src("admin/signups/SignupSteps.jsx"), /Only the business can do this/);
  assert.match(page, /<StepRow key=\{s\.key\} step=\{s\} draft=\{draft\}[^>]*canEdit=\{draft\.can_edit === true\} \/>/);
  assert.match(dash, /\{ label: "Signups", icon: "how_to_reg", path: "\/signups", group: "Businesses", perm: "businesses.view" \}/);
  assert.match(dash, /signupLegacyTarget\(path\)/);
  assert.match(dash, /waiting for review/);
  assert.match(biz, /cameFromWords\(b\)/);
  assert.match(biz, /Came from/);
  // the drafts tab of the rejected design is gone
  assert.throws(() => src("admin/signups/SignupDrafts.jsx"));
  assert.throws(() => src("admin/signups/DraftContinue.jsx"));
});
