// Number cards everywhere carry a tinted icon tile (owner, 13 Dec 2026: "nothing should be plain"), the same in the
// CRM's shared card style (crm-look.css C9) as on Today (docs/DESIGN_SYSTEM.md, Number cards).
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const css = readFileSync(new URL("../src/styles/crm-look.css", import.meta.url), "utf8");

test("the CRM number card icon is a tinted tile, not a bare grey icon", () => {
  const rule = css.slice(css.indexOf(".crm-kpi-glyph {"), css.indexOf("}", css.indexOf(".crm-kpi-glyph {")));
  assert.match(rule, /background: var\(--zella-primary-soft\)/);
  assert.match(rule, /color: var\(--zella-primary-text\)/);
  assert.match(rule, /width: 32px; height: 32px/);
  assert.match(rule, /border-radius: var\(--zella-radius-sm\)/);
  assert.doesNotMatch(rule, /color: var\(--zella-text-faint\)/);
});

test("an empty calendar offers New booking right in its empty state", () => {
  const src = readFileSync(new URL("../src/BusinessPages.jsx", import.meta.url), "utf8");
  assert.match(src, /<Empty icon="event" title=\{`No \$\{term\("appointments"\)\.toLowerCase\(\)\} here`\}\s+action=\{canEdit && <button[^>]*onClick=\{\(\) => \{ setStatusFilter\("all"\); setQuery\(""\); setBooking/);
});

test("the empty calendar shows only when nothing is on the grid, and its New booking clears the status filter", () => {
  const src = readFileSync(new URL("../src/BusinessPages.jsx", import.meta.url), "utf8");
  // Month hides canceled bookings, so they don't count as something on the grid there
  assert.match(src, /const onGrid = view === "month" \? appts\.filter\(\(x\) => x\.status !== "cancelled"\) : appts;/);
  assert.match(src, /\{!loading && !error && data && !onGrid\.length && !blocks\.length && view !== "agenda" && \(/);
  // and clears the search too, so the booking just made can't be hidden by an old search
  assert.match(src, /onClick=\{\(\) => \{ setStatusFilter\("all"\); setQuery\(""\); setBooking\(/);
});

test("the empty calendar's hint fits the view: month view says to choose a day, the time grids say to click a time", () => {
  const src = readFileSync(new URL("../src/BusinessPages.jsx", import.meta.url), "utf8");
  // since the payment stop rebuild (R12e, 20 Dec 2026): only someone who can book gets the booking words and button; a
  // viewer or a stopped business is told why instead
  assert.match(src, /\{!canEdit \? \(stopped \? PAYMENT_STOP_READ_ONLY : `Your role can view/);
  assert.match(src, /: view === "month"\s*\? "Choose a day to see its times and book one, or let your AI receptionist fill the calendar\."\s*: "Click an empty time to book one, or let your AI receptionist fill the calendar\."\}/);
});

test("the calendar never says No appointments here for dates whose read failed", () => {
  const pages = readFileSync(new URL("../src/BusinessPages.jsx", import.meta.url), "utf8");
  assert.match(pages, /\{!loading && !error && data && !onGrid\.length && !blocks\.length && view !== "agenda" && \(/);
});
