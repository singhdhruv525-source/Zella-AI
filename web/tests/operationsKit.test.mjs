// Operations, one page in the UI Kit (owner, 20 Dec 2026): Health, Go live, Automations and Integrations. The tabs and
// addresses, where the old addresses go, the words for vendors and technical names, who sees which button, and that
// the rebuilt files use the kit only.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync } from "node:fs";
import { AUTOMATION_VIEWS, GO_LIVE_PATH, PLAIN_LABEL, TABS, may, mayReviewRun, opsLegacyTarget, opsPath, opsRoute, plainDetail, plainLabel, techName, vendorWords } from "../src/admin/opsKit/opsWords.js";
import { healthSummary } from "../src/admin/opsKit/healthSummary.js";
import { NEEDS_YOU } from "../src/admin/needsYou.js";

const dir = new URL("../src/admin/opsKit/", import.meta.url);
const files = readdirSync(dir).filter((f) => /\.jsx?$/.test(f));
const src = (f) => readFileSync(new URL(f, dir), "utf8");
const all = files.map((f) => [f, src(f)]);

test("four tabs, each with its own address; Automations keeps its four views", () => {
  assert.deepEqual(TABS.map(([k]) => k), ["health", "go-live", "automations", "integrations"]);
  assert.deepEqual(AUTOMATION_VIEWS.map(([k]) => k), ["directory", "runs", "failed", "templates"]);
  assert.equal(opsPath("health"), "/operations");
  assert.equal(opsPath("go-live"), "/operations/go-live");
  assert.equal(opsPath("automations"), "/operations/automations");
  assert.equal(opsPath("automations", "directory"), "/operations/automations");
  assert.equal(opsPath("automations", "failed"), "/operations/automations/failed");
  assert.equal(opsPath("integrations"), "/operations/integrations");
  assert.equal(GO_LIVE_PATH, "/operations/go-live");
  assert.deepEqual(opsRoute(undefined, undefined, ""), { tab: "health", view: "directory" });
  assert.deepEqual(opsRoute("automations", "runs"), { tab: "automations", view: "runs" });
  assert.deepEqual(opsRoute("automations", "nope"), { tab: "automations", view: "directory" });
  assert.deepEqual(opsRoute("nope"), { tab: "health", view: "directory" });
  assert.equal(opsRoute(undefined, undefined, "?view=go-live").tab, "go-live", "the old ?view=go-live still opens Go live");
});

test("the old addresses land on their tab", () => {
  const cases = {
    "/integrations": "/operations/integrations", "/integrations/": "/operations/integrations",
    "/automations": "/operations/automations", "/automations/overview": "/operations/automations", "/automations/directory": "/operations/automations",
    "/automations/runs": "/operations/automations/runs", "/automations/failed": "/operations/automations/failed",
    "/automations/templates": "/operations/automations/templates", "/automations/infrastructure": "/operations", "/automations/what": "/operations/automations",
  };
  for (const [from, to] of Object.entries(cases)) assert.equal(opsLegacyTarget(from, ""), to, from);
  assert.equal(opsLegacyTarget("/operations", "?view=go-live"), GO_LIVE_PATH);
  for (const p of ["/operations", "/operations/go-live", "/operations/automations/failed", "/businesses", "/automationsx"]) assert.equal(opsLegacyTarget(p, ""), null, p);
});

test("Needs you links still land on Operations", () => {
  assert.equal(NEEDS_YOU.dead_letter.path, "/operations/automations/failed");
  assert.equal(NEEDS_YOU.alert_urgent.path, "/operations");
  assert.equal(NEEDS_YOU.incident_open.path, "/operations");
});

test("vendors are named with their role", () => {
  assert.equal(vendorWords("telnyx"), "Telnyx, the phone carrier");
  assert.equal(vendorWords("Vapi"), "Vapi, the voice provider");
  assert.equal(vendorWords("resend"), "Resend, the email service");
  assert.equal(vendorWords("n8n"), "n8n, the automation workers");
  assert.equal(vendorWords("some_store"), "Some store");
  assert.equal(vendorWords(""), "A provider");
  assert.equal(plainDetail("Checks that Telnyx, Vapi and Resend answer"), "Checks that the phone carrier, the voice provider and the email service answer");
  for (const [k, words] of Object.entries(PLAIN_LABEL)) assert.doesNotMatch(words, /_[A-Z]|[A-Z]{3,}_/, k);
  assert.equal(plainLabel({ key: "TELNYX_API_KEY", label: "Telnyx (phone numbers)" }), "Key for Telnyx, the phone carrier (phone numbers)");
  assert.equal(plainLabel({ key: "OTHER", label: "App URL" }), "App URL");
});

test("technical names are split for the folded engineer detail", () => {
  assert.deepEqual(techName("Secret RESEND_API_KEY"), { kind: "Secret", name: "RESEND_API_KEY" });
  assert.deepEqual(techName("Vault secret zella_n8n_secret"), { kind: "Vault secret", name: "zella_n8n_secret" });
  assert.deepEqual(techName("Database trigger zella_kick_platform_emails on platform_emails"), { kind: "Database trigger", name: "zella_kick_platform_emails on platform_emails" });
});

test("Go live shows technical names only inside For the engineer, and never a secret's value", () => {
  const s = src("GoLiveTab.jsx");
  assert.match(s, /<summary[^>]*>For the engineer<\/summary>/);
  const engineer = s.slice(s.indexOf("data-engineer"));
  assert.match(engineer, /techName\(r\.hint\)/);
  assert.equal(s.split("techName(").length - 1, 1, "techName is used only in the engineer detail");
  assert.doesNotMatch(s, /\.value\b/, "no secret value is ever read");
  assert.match(s, /plainLabel\(r\)/);
  assert.doesNotMatch(s, /Technical details/);
});

test("who sees which button: Record intent, Send again and incidents", () => {
  assert.equal(may({ platform_owner: true, permissions: [] }, "support.manage"), true, "an owner always passes");
  assert.equal(may({ permissions: ["support.manage"] }, "support.manage"), true);
  assert.equal(may({ permissions: ["businesses.view"] }, "support.manage"), false);
  assert.equal(may(null, "support.manage"), false);
  const h = src("HealthTab.jsx");
  assert.match(h, /canRecord=\{may\(me, "platform\.configure"\)\}/);
  assert.match(h, /canRetry=\{may\(me, "integrations\.manage"\)\}/);
  assert.match(h, /canAct=\{may\(me, "support\.manage"\)\}/);
  assert.match(h, /\.\.\.\(canRecord \? \[\["Change"/);
  const m = src("Monitoring.jsx");
  assert.match(m, /canRetry \? <Button[^\n]*>Send again<\/Button> : null/);
  assert.match(m, /Sending one again needs the permission to manage integrations\./);
  assert.match(m, /Opening, changing and resolving incidents needs the support permission\./);
  assert.match(m, /Take “\$\{[^}]+\}” off the status page\?/, "removing from the status page asks first");
  const a = src("AutomationsTab.jsx");
  assert.match(a, /const manage = may\(me, "integrations\.manage"\);[\s\S]*Pause all for this business/);
  assert.match(a, /d\.data\.can_manage \?/, "the server's answer decides Resume, Pause and Archive");
});

test("every recorded change still asks for a reason and calls the same database function", () => {
  const a = src("AutomationsTab.jsx");
  for (const fn of ["zella_admin_business_automations_pause", "zella_admin_business_automations_resume", "zella_admin_automation_set_status", "zella_admin_run_retry", "zella_admin_run_reviewed"]) assert.match(a, new RegExp(`rpc\\("${fn}"`), fn);
  assert.match(src("HealthTab.jsx"), /rpc\("zella_admin_job_intent_save", \{ p_job: job\.name, p_intended: intended, p_reason: reason \}\)/);
  assert.match(src("Monitoring.jsx"), /rpc\("zella_retry_event", \{ p_event_id: event\.id, p_reason: reason \}\)/);
  const k = src("kit.jsx");
  assert.match(k, /reason\.trim\(\)\.length < 3/);
  assert.match(k, /Give a short reason \(it goes in the audit log\)\./);
});

test("Mark as reviewed shows only while a failed run has something to close", () => {
  const failed = { status: "failed", needs_manual: false };
  assert.equal(mayReviewRun("workflow", failed, { status: "open" }), true, "an open dead letter");
  assert.equal(mayReviewRun("workflow", failed, { status: "dismissed" }), false, "reviewed already: its dead letter is dismissed");
  assert.equal(mayReviewRun("workflow", failed, { status: "retried" }), false, "a manager sent it back already");
  assert.equal(mayReviewRun("workflow", { ...failed, needs_manual: true }, { status: "dismissed" }), true, "it still needs a person");
  assert.equal(mayReviewRun("workflow", failed, null), true, "no dead letter, as before");
  assert.equal(mayReviewRun("workflow", failed, undefined), true);
  assert.equal(mayReviewRun("workflow", { status: "succeeded", needs_manual: true }, { status: "open" }), false, "only a failed run");
  assert.equal(mayReviewRun("run", failed, { status: "open" }), false, "only a workflow run");
  assert.equal(mayReviewRun("workflow", undefined, undefined), false, "nothing loaded yet");
  const a = src("AutomationsTab.jsx");
  assert.match(a, /const mayReview = mayReviewRun\(row\.kind, r, d\.data\?\.dead_letter\);/);
  assert.doesNotMatch(a, /"resolved"/, "no dead letter is ever resolved: the states are open, retried and dismissed");
});

test("no raw ids or correlation ids on screen", () => {
  const a = src("AutomationsTab.jsx");
  assert.doesNotMatch(a, /Correlation id/);
  assert.doesNotMatch(a, /\{r\.correlation_id\}/);
  const h = src("HealthTab.jsx");
  assert.doesNotMatch(h, /j\.drives \?\? j\.name/, "a job shows its label, never its name");
  assert.doesNotMatch(h, /Job \$\{j\.name\}/);
  const i = src("IntegrationsTab.jsx");
  assert.doesNotMatch(i, /Voice \(Vapi\)|Linked to Vapi/);
  assert.doesNotMatch(i, /\{c\.integration_type\}|\{c\.provider\}/);
});

test("the rebuilt files use the kit only: no old page classes or old pop ups", () => {
  for (const [f, s] of all) {
    assert.doesNotMatch(s, /className="[^"]*\b(owner|op|ao|ap|pm|inc|gl|sj|zs|po|in)-[a-z]/, f);
    assert.doesNotMatch(s, /\.css["']/, `${f} imports no stylesheet`);
    assert.doesNotMatch(s, /from "\.\.\/\.\.\/ui\/Popup"|ReasonConfirm }/, f);
  }
  // the one old dialog kept: incidents' IncidentConfirm (its stay open answer), listed as a follow up
  assert.match(src("Monitoring.jsx"), /import \{ IncidentConfirm \} from "\.\.\/\.\.\/ui\/ConfirmPopup"/);
});

test("the brand and the screen words", () => {
  for (const [f, s] of all) {
    assert.doesNotMatch(s, /\bpartner\b/i, f);
    assert.doesNotMatch(s, />[^<{]*\s[–—]\s[^<]*</, `${f}: no dashes in screen text`);
  }
});

test("the old pages are gone and the sidebar shows one Operations item", () => {
  const dash = readFileSync(new URL("../src/OwnerDashboard.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(dash, /PlatformOperations|AutomationsPage|IntegrationsPage/);
  assert.match(dash, /<OperationsPage me=\{me\}/);
  assert.match(dash, /opsLegacyTarget\(path, window\.location\.search\)/);
  const sections = readFileSync(new URL("../src/navigation/adminSections.js", import.meta.url), "utf8");
  assert.match(sections, /pages: \["Platform operations", "Automations", "Integrations"\], oneScreen: true/);
});

test("the health banner never says clear when a check failed or is missing", () => {
  const ok = { status: "ok", data: { health: { failedSetups: 0, failedInvites: 0, brokenIntegrations: 0, urgentTickets: 0 }, configuration: [] } };
  const jobs = { loading: false, error: "", data: { failed_24h: { workflows: 0, events: 0 }, alerts: [] } };
  assert.equal(healthSummary(ok, { status: "ok" }, jobs).state, "clear");
  assert.equal(healthSummary({ status: "failed" }, { status: "ok" }, jobs).state, "failed");
  assert.equal(healthSummary(ok, { status: "failed" }, jobs).state, "incomplete");
  assert.equal(healthSummary(ok, { status: "ok" }, { ...jobs, error: "x" }).state, "incomplete");
  assert.equal(healthSummary({ ...ok, data: { ...ok.data, health: { ...ok.data.health, urgentTickets: 2 } } }, { status: "ok" }, jobs).text, "2 issues found");
  assert.equal(healthSummary({ status: "loading" }, { status: "ok" }, jobs), null);
});

// CodeAnt on #876 (4993140242): an automation read still loading never lets the banner say clear
test("the health banner waits for the automation check", () => {
  const ok = { status: "ok", data: { health: { failedSetups: 0, failedInvites: 0, brokenIntegrations: 0, urgentTickets: 0 }, configuration: [] } };
  const jobs = { loading: false, error: "", data: { failed_24h: { workflows: 0, events: 0 }, alerts: [] } };
  assert.equal(healthSummary(ok, { status: "loading" }, jobs), null);
  assert.notEqual(healthSummary(ok, {}, jobs)?.state, "clear");
  assert.notEqual(healthSummary(ok, undefined, jobs)?.state, "clear");
});

// CodeAnt on #876 (4993138785): a clickable row shows where focus is and opens on Space as well as Enter
test("clickable table rows: a visible focus ring, Enter and Space", () => {
  const kit = readFileSync(new URL("../src/admin/opsKit/kit.jsx", import.meta.url), "utf8");
  assert.match(kit, /tw:focus-visible:outline-2 tw:focus-visible:outline-\[var\(--zella-primary\)\]/);
  assert.match(kit, /if \(e\.key === "Enter" \|\| e\.key === " "\) \{ e\.preventDefault\(\); onRow\(r\); \}/);
});

// CodeAnt on #876 (4993139838): Pause all doesn't promise Resume all brings back one that was changed since
test("Pause all says Resume all skips an automation changed since", () => {
  const s = readFileSync(new URL("../src/admin/opsKit/AutomationsTab.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(s, /Resume all brings back exactly these/);
  assert.match(s, /Resume all brings these back, except any that someone changes in the meantime/);
});

// CodeAnt on #876 (20 Dec): no scheduler answer at all is a missing answer too, never "clear"
test("the health banner never says clear without the scheduler's answer", () => {
  const ok = { status: "ok", data: { health: { failedSetups: 0, failedInvites: 0, brokenIntegrations: 0, urgentTickets: 0 }, configuration: [] } };
  assert.equal(healthSummary(ok, { status: "ok" }).state, "incomplete");
  assert.equal(healthSummary(ok, { status: "ok" }, null).state, "incomplete");
});

// CodeAnt on #876 (20 Dec): a configuration list that isn't a list is a malformed answer: incomplete, never a crash
test("a configuration answer that isn't a list makes the banner incomplete, never throws", () => {
  const ok = { status: "ok", data: { health: { failedSetups: 0, failedInvites: 0, brokenIntegrations: 0, urgentTickets: 0 }, configuration: {} } };
  const jobs = { loading: false, error: null, data: { failed_24h: { workflows: 0, events: 0 }, alerts: [] } };
  assert.equal(healthSummary(ok, { status: "ok" }, jobs).state, "incomplete");
});

// CodeAnt on #876 (20 Dec, round 3): an out of date health read, or a scheduler answer without its counts, never
// lets the banner say clear
test("a stale health read or a scheduler answer without its counts is incomplete, never clear", () => {
  const data = { health: { failedSetups: 0, failedInvites: 0, brokenIntegrations: 0, urgentTickets: 0 }, configuration: [] };
  const jobs = { loading: false, error: null, data: { failed_24h: { workflows: 0, events: 0 }, alerts: [] } };
  assert.equal(healthSummary({ status: "ok", data }, { status: "ok" }, jobs).state, "clear");
  assert.equal(healthSummary({ status: "stale", data }, { status: "ok" }, jobs).state, "incomplete");
  for (const bad of [{}, { failed_24h: {} }, { failed_24h: { workflows: 0, events: 0 } }, { failed_24h: { workflows: "0", events: 0 }, alerts: [] }]) {
    assert.equal(healthSummary({ status: "ok", data }, { status: "ok" }, { ...jobs, data: bad }).state, "incomplete", JSON.stringify(bad));
  }
});

// CodeAnt on #876 (20 Dec, round 4): when the page clears or replaces the search, the field follows it, so the
// debounce never sends the old words back
test("the search field follows a value the page changes", () => {
  const kit = readFileSync(new URL("../src/admin/opsKit/kit.jsx", import.meta.url), "utf8");
  const fn = kit.slice(kit.indexOf("export function Search("), kit.indexOf("export function Pager("));
  assert.match(fn, /const \[seen, setSeen\] = useState\(value\);/);
  assert.match(fn, /if \(value !== seen\) \{ setSeen\(value\); setText\(value \?\? ""\); \}/);
});
