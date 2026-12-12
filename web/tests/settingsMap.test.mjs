// The settings structure (CRM redesign, settings batch 1): every page of the old Settings has exactly one new home,
// and every old address settings/<section>/<page> still opens it. The old pages are frozen in
// tests/fixtures/settingsOldPages.json (the 95 pages of the registry before the redesign).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { HIDDEN, HOME_GROUPS, MOVED_OUT, PERSONAL, SECTIONS, resolveSettings, searchSettings, sectionLabel, sectionsFor, settingsPath } from "../src/settings/settingsMap.js";

const OLD = JSON.parse(readFileSync(new URL("./fixtures/settingsOldPages.json", import.meta.url), "utf8"));
const ALL = { tables: true };

function homes(id) {
  const out = [];
  for (const s of SECTIONS) for (const p of s.pages) {
    if (p.tabs) { for (const t of p.tabs) if (t.from.includes(id)) out.push(`${s.key}/${p.key}/${t.key}`); }
    else if (p.from.includes(id)) out.push(`${s.key}/${p.key}`);
  }
  if (Object.hasOwn(MOVED_OUT, id)) out.push(`moved:${MOVED_OUT[id].page}`);
  if (HIDDEN.includes(id)) out.push("hidden");
  return out;
}

test("the frozen list is the 95 pages of the old Settings", () => {
  assert.equal(OLD.length, 95);
  assert.equal(new Set(OLD).size, 95);
});

test("every old settings page appears exactly once: in a section, as a tab, moved out or hidden", () => {
  for (const id of OLD) assert.equal(homes(id).length, 1, `${id}: ${homes(id).join(", ") || "nowhere"}`);
});

test("nothing new claims to come from a page that never existed", () => {
  const known = new Set(OLD);
  for (const s of SECTIONS) for (const p of s.pages) {
    for (const id of [...p.from, ...(p.tabs ?? []).flatMap((t) => t.from)]) assert.ok(known.has(id), `${s.key}/${p.key} lists ${id}`);
    if (p.tabs) assert.deepEqual(p.from, [], `${s.key}/${p.key}: a tabbed page takes its pages from its tabs`);
  }
});

test("twelve business sections in four home groups, and My profile apart", () => {
  const business = SECTIONS.filter((s) => s.key !== PERSONAL);
  assert.equal(business.length, 12);
  assert.deepEqual(HOME_GROUPS.map((g) => g.label), ["Your business", "How customers reach you", "How your work runs", "Money and safety"]);
  assert.deepEqual(HOME_GROUPS.flatMap((g) => g.sections).sort(), business.map((s) => s.key).sort());
  assert.equal(SECTIONS.at(-1).key, PERSONAL);
  assert.equal(SECTIONS.at(-1).label, "My profile");
});

test("every old address opens its page, with the right tab, or redirects to where it went", () => {
  for (const id of OLD) {
    const [section, page] = id.split("/");
    const r = resolveSettings(section, page, null, ALL);
    if (r.kind === "page") {
      assert.ok(!r.wrong, id);
      const p = SECTIONS.find((s) => s.key === r.section).pages.find((x) => x.key === r.page);
      const from = p.tabs ? p.tabs.find((t) => t.key === r.tab).from : p.from;
      assert.ok(from.includes(id), `${id} opened ${r.section}/${r.page}/${r.tab} which doesn't show it`);
      continue;
    }
    assert.equal(r.kind, "redirect", id);
    if (r.to.startsWith("settings/")) {
      const [, s2, p2, t2] = r.to.split("/");
      const again = resolveSettings(s2, p2, t2 ?? null, ALL);
      assert.equal(again.kind, "page", `${id} -> ${r.to}`);
      assert.ok(!again.wrong, `${id} -> ${r.to}`);
    } else {
      assert.match(r.to, /^[a-z-]+$/, `${id} -> ${r.to} is a menu page`);
    }
  }
});

test("merged pages open on their tab", () => {
  assert.deepEqual(resolveSettings("billing", "calling", null, ALL), { kind: "redirect", to: "settings/billing/usage/calling" });
  assert.deepEqual(resolveSettings("phone", "usage", null, ALL), { kind: "redirect", to: "settings/billing/usage/charges" });
  assert.deepEqual(resolveSettings("crm", "assignment", null, ALL), { kind: "redirect", to: "settings/team/assignment/leads" });
  assert.deepEqual(resolveSettings("receptionist", "services", null, ALL), { kind: "redirect", to: "settings/industry/services/catalog" });
  const fields = resolveSettings("crm", "fields", null, ALL);
  assert.equal(fields.kind, "page");
  assert.equal(fields.tab, "fields");
  assert.equal(resolveSettings("crm", "fields", "records", ALL).tab, "records");
  assert.equal(resolveSettings("billing", "usage", null, ALL).tab, "charges");
});

test("moved pages go to their one home outside Settings", () => {
  assert.deepEqual(resolveSettings("automations", "library", null, ALL), { kind: "redirect", to: "automations" });
  assert.deepEqual(resolveSettings("automations", null, null, ALL), { kind: "redirect", to: "automations" });
  assert.deepEqual(resolveSettings("integrations", "calendar", null, ALL), { kind: "redirect", to: "integrations" });
  assert.deepEqual(resolveSettings("calendar", "connections", null, ALL), { kind: "redirect", to: "integrations" });
  assert.deepEqual(resolveSettings("reports", "reporting", null, ALL), { kind: "redirect", to: "reports" });
  assert.deepEqual(resolveSettings("messages", "reviews", null, ALL), { kind: "redirect", to: "reviews" });
  const bell = resolveSettings("notifications", "history", null, ALL);
  assert.equal(bell.kind, "redirect");
  assert.match(bell.notice, /bell/);
  assert.deepEqual(resolveSettings("help", "center", null, ALL), { kind: "redirect", to: "settings" });
});

test("home, section and unknown addresses", () => {
  assert.deepEqual(resolveSettings(null, null, null, ALL), { kind: "home" });
  assert.deepEqual(resolveSettings("billing", null, null, ALL), { kind: "section", section: "billing" });
  assert.deepEqual(resolveSettings("nope", null, null, ALL), { kind: "home", wrong: true });
  assert.deepEqual(resolveSettings("constructor", "x", null, ALL), { kind: "home", wrong: true });
  assert.deepEqual(resolveSettings("billing", "nope", null, ALL), { kind: "section", section: "billing", wrong: true });
  const badTab = resolveSettings("billing", "usage", "nope", ALL);
  assert.equal(badTab.kind, "page");
  assert.equal(badTab.tab, "charges");
  assert.equal(badTab.wrong, true);
});

test("Tables and seating shows only to a business with tables", () => {
  const without = sectionsFor({ tables: false }).find((s) => s.key === "industry").pages.map((p) => p.key);
  const withT = sectionsFor({ tables: true }).find((s) => s.key === "industry").pages.map((p) => p.key);
  assert.ok(!without.includes("tables"));
  assert.ok(withT.includes("tables"));
  assert.deepEqual(resolveSettings("industry", "tables", null, { tables: false }), { kind: "section", section: "industry", wrong: true });
});

test("settingsPath writes the address of a page and tab", () => {
  assert.equal(settingsPath("billing", "usage", "calling"), "settings/billing/usage/calling");
  assert.equal(settingsPath("billing", "plan"), "settings/billing/plan");
  assert.equal(settingsPath("billing"), "settings/billing");
});

test("search finds pages and tabs by their words and by the old pages' keywords", () => {
  const keywordsOf = (id) => ({ "billing/calling": "minutes allowance", "profile/hours": "holidays" }[id] ?? "");
  const sections = sectionsFor(ALL);
  const calling = searchSettings("allowance", sections, keywordsOf);
  assert.deepEqual(calling.map((r) => r.path), ["settings/billing/usage/calling"]);
  assert.ok(searchSettings("holidays", sections, keywordsOf).some((r) => r.path === "settings/profile/hours"));
  assert.ok(searchSettings("Team members", sections, keywordsOf).some((r) => r.path === "settings/team/members"));
  assert.deepEqual(searchSettings("   ", sections, keywordsOf), []);
});

test("labels follow the writing guide: sentence case, no dashes, no ampersand", () => {
  const term = (k) => ({ appointment: "Reservation", appointments: "Reservations" }[k] ?? k);
  const labels = [...HOME_GROUPS.map((g) => g.label), ...SECTIONS.flatMap((s) => [s.label, s.blurb, ...s.pages.flatMap((p) => [p.term ? p.term(term) : p.label, ...(p.tabs ?? []).map((t) => (t.term ? t.term(term) : t.label))])])];
  for (const l of labels) {
    assert.doesNotMatch(l, /[-–—&]/, l);
    assert.doesNotMatch(l.slice(1), /\b(?!AI\b|Zella\b|Voice\b)[A-Z][a-z]+/, `${l} is not sentence case`);
  }
  const notes = SECTIONS.find((s) => s.key === "calendar").pages.find((p) => p.key === "notifications");
  assert.equal(notes.term(term), "Reservation notifications");
  const crm = SECTIONS.find((s) => s.key === "crm");
  assert.equal(sectionLabel(crm, (k) => ({ customers: "Patients" }[k] ?? k)), "Patients and records");
  assert.equal(sectionLabel(SECTIONS[0], term), "Business profile");
  const found = searchSettings("patients", sectionsFor(ALL), () => "", (k) => ({ customers: "Patients" }[k] ?? k));
  assert.ok(found.some((r) => r.path === "settings/crm/pipeline" && r.where === "Patients and records"));
});

test("every page has a Material Symbols icon for its row", () => {
  for (const sec of SECTIONS) for (const p of sec.pages) assert.match(p.icon ?? "", /^[a-z_]+$/, `${sec.key}/${p.key}`);
});

test("while the business's tables setting is still loading, a Tables address waits instead of showing another page", async () => {
  const { resolveSettings, waitingForTables } = await import("../src/settings/settingsMap.js");
  const r = resolveSettings("industry", "tables", null, { tables: true });
  assert.equal(r.kind, "page");
  assert.equal(waitingForTables(r, null), true, "still loading: wait");
  assert.equal(waitingForTables(r, undefined), true, "not passed yet: wait");
  assert.equal(waitingForTables(r, true), false, "on: the page shows");
  assert.equal(waitingForTables(resolveSettings("industry", "profile", null, { tables: true }), null), false, "any other page shows at once");
  assert.equal(waitingForTables({ kind: "home" }, null), false);
});

test("SettingsHome waits with Loading while a Tables address waits for the setting", async () => {
  const { readFileSync } = await import("node:fs");
  const home = readFileSync(new URL("../src/settings/SettingsHome.jsx", import.meta.url), "utf8");
  assert.match(home, /if \(waitingForTables\(r, tables\)\) return <Loading \/>;/);
});

test("settings switch to their phone layout at the same width as the phone navigation (html.pn-phone, under 768)", async () => {
  const { readFileSync } = await import("node:fs");
  const css = readFileSync(new URL("../src/settings/settingsHome.css", import.meta.url), "utf8");
  assert.doesNotMatch(css, /@media \(max-width: 760px\)/);
  assert.equal((css.match(/@media \(max-width: 767px\)/g) ?? []).length, 2);
});
