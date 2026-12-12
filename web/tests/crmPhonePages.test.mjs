// Phone pages (redesign, 9 Dec 2026): the CRM's phone pages in the admin dashboard's approved design (owner: "Create it
// like the Zella Voice admin dashboard"). The pure parts: the week as the admin's pill tabs (TopTabs PillTabs), the
// page's own filters as pill tabs, the figures as admin stat cards (Metric), states as DotText tones.
import { test } from "node:test";
import assert from "node:assert/strict";
import { dotTone, filterTabs, shiftDay, statCards, weekStrip, weekTabs } from "../src/crm/phonePages.js";

test("the week strip is the Sunday to Saturday week holding the chosen day", () => {
  const s = weekStrip("2026-12-09", "2026-12-09");
  assert.deepEqual(s.days.map((d) => d.date), ["2026-12-06", "2026-12-07", "2026-12-08", "2026-12-09", "2026-12-10", "2026-12-11", "2026-12-12"]);
  assert.deepEqual(s.days.map((d) => d.weekday), ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]);
  assert.deepEqual(s.days.map((d) => d.num), [6, 7, 8, 9, 10, 11, 12]);
  assert.equal(s.month, "December 2026");
  const chosen = s.days.filter((d) => d.selected);
  assert.equal(chosen.length, 1);
  assert.equal(chosen[0].date, "2026-12-09");
  assert.equal(chosen[0].today, true);
});

test("a day picked in another week moves the strip there, and today is not marked in it", () => {
  const s = weekStrip("2026-12-20", "2026-12-09");
  assert.equal(s.days[0].date, "2026-12-20");
  assert.equal(s.days[6].date, "2026-12-26");
  assert.equal(s.days.some((d) => d.today), false);
  assert.equal(s.days.find((d) => d.selected).date, "2026-12-20");
});

test("a week across two months names both", () => {
  assert.equal(weekStrip("2026-11-30", "2026-12-09").month, "November to December 2026");
  assert.equal(weekStrip("2026-12-31", "2026-12-09").month, "December 2026 to January 2027");
});

test("today stays marked when another day of its week is chosen", () => {
  const s = weekStrip("2026-12-11", "2026-12-09");
  assert.equal(s.days.find((d) => d.today).date, "2026-12-09");
  assert.equal(s.days.find((d) => d.selected).date, "2026-12-11");
});

test("shiftDay moves by whole days across months and years", () => {
  assert.equal(shiftDay("2026-12-31", 1), "2027-01-01");
  assert.equal(shiftDay("2026-03-01", -1), "2026-02-28");
  assert.equal(shiftDay("2026-12-09", -7), "2026-12-02");
});

test("the week becomes one group of the admin's pill tabs, today named in the tab's hint", () => {
  const g = weekTabs("2026-12-11", "2026-12-09");
  assert.equal(g.length, 1);
  assert.equal(g[0].key, "week");
  assert.equal(g[0].label, "December 2026");
  assert.deepEqual(g[0].tabs.map((t) => t.key), ["2026-12-06", "2026-12-07", "2026-12-08", "2026-12-09", "2026-12-10", "2026-12-11", "2026-12-12"]);
  assert.equal(g[0].tabs[3].label, "Wed 9");
  assert.equal(g[0].tabs[3].hint, "Today");
  assert.equal(g[0].tabs.filter((t) => t.hint).length, 1);
});

test("a page's own filter options become pill tabs, labels kept", () => {
  const g = filterTabs("Lead filter", [["all", "All"], ["follow", "Needs follow up"], ["overdue", "Overdue (2)"]]);
  assert.deepEqual(g, [{ key: "filter", label: "Lead filter", tabs: [{ key: "all", label: "All" }, { key: "follow", label: "Needs follow up" }, { key: "overdue", label: "Overdue (2)" }] }]);
});

test("stat cards: a figure with the thousands comma, loading as an ellipsis, a missing one as Not available", () => {
  const cards = statCards([
    { key: "bookings", label: "Appointments today", value: 1203, note: "Up 12% vs last week" },
    { key: "spam", label: "Spam", missing: true, note: "Didn't load" },
    { key: "leads", label: "New leads", loading: true },
    { key: "guests", label: "Total guests", hidden: true },
    { key: "missed", label: "Missed calls", value: 0, tone: "warning" },
  ]);
  assert.deepEqual(cards.map((c) => c.key), ["bookings", "spam", "leads", "missed"]);
  assert.deepEqual(cards.map((c) => c.value), ["1,203", "Not available", "…", "0"]);
  assert.equal(cards[0].note, "Up 12% vs last week");
  assert.equal(cards[1].note, "Didn't load");
  assert.equal(cards[2].note, "");
  assert.equal(cards[3].tone, "warning");
});

test("a null figure is Not available, never 0", () => {
  assert.equal(statCards([{ key: "x", label: "X", value: null }])[0].value, "Not available");
});

test("status words take the DotText tone from the badge table", () => {
  assert.equal(dotTone("Completed"), "neutral");
  assert.equal(dotTone("Scheduled"), "info");
  assert.equal(dotTone("Pending"), "warning");
  assert.equal(dotTone("Failed"), "danger");
  assert.equal(dotTone("Active"), "success");
  // the page's own tone wins where it has one (Running late is danger on Today)
  assert.equal(dotTone("Running late", "danger"), "danger");
  assert.equal(dotTone("Checked in", "success"), "success");
  assert.equal(dotTone("Anything", ""), "neutral");
});

// CodeAnt on #751
import { readFileSync as readSrc } from "node:fs";
const srcOf = (f) => readSrc(new URL(`../src/${f}`, import.meta.url), "utf8");

test("a phone row's name for screen readers is its own text, so states like Missed call and Needs a person are read", () => {
  const page = srcOf("crm/PhonePage.jsx");
  assert.match(page, /export function PhoneRow\(\{ lead, time = false, name, meta, line, state, onOpen \}\)/);
  assert.match(page, /<button type="button" className="crm-row" onClick=\{onOpen\}>/);
  for (const f of ["BusinessToday.jsx", "BusinessPages.jsx", "BusinessLeads.jsx", "BusinessInbox.jsx"]) {
    const rows = srcOf(f).match(/<PhoneRow [\s\S]*?\/>/g) ?? [];
    assert.ok(rows.length, f);
    for (const r of rows) assert.doesNotMatch(r, /\blabel=/, `${f}: no label that replaces the row's text`);
  }
});

test("Today on a phone: open work that didn't load reads Not available, never 0", () => {
  assert.match(srcOf("BusinessToday.jsx"), /stat\("work", "Open work", \(data\?\.work \?\? \[\]\)\.reduce\(\(n, w\) => n \+ w\.open, 0\), null, \{ hidden: scheduling, missing: missingAll \|\| \(Boolean\(data\) && data\.work == null\) \}\)/);
});

test("Leads board on a phone says how many more each stage holds, as the desk board does", () => {
  const leads = srcOf("BusinessLeads.jsx");
  assert.match(leads, /const boardMore = view === "pipeline" \? COLUMNS\.reduce\(\(n, c\) => n \+ Math\.max\(0, columnCount\(c\.key\) - leads\.filter\(\(p\) => c\.stages\.includes\(leadStage\(p\)\)\)\.length\), 0\) : 0;/);
  assert.match(leads, /\{boardMore > 0 && <p className="ba-muted">\+\{boardMore\} more\. Switch to the list, or use a filter or search\.<\/p>\}/);
});
