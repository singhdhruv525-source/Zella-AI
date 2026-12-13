import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const src = readFileSync(new URL("../src/BusinessLeads.jsx", import.meta.url), "utf8");
const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");

// The approved Leads design (owner, 12 Dec 2026): number cards, quick tabs, then a table like the big CRMs.
test("Leads opens on the table, with the board one click away", () => {
  assert.match(src, /useState\("list"\)/);
  assert.match(src, /\[\["list", "List"\], \["pipeline", "Board"\]\]/);
});

test("four number cards come from the server's own counts, never made up", () => {
  for (const label of ["New", "In progress", "Overdue", "Converted"]) assert.match(src, new RegExp(`label: "${label}"`));
  assert.match(src, /columnCount\("new"\)/);
  assert.match(src, /columnCount\("contacted"\) \+ columnCount\("qualified"\)/);
  assert.match(src, /columnCount\("converted"\)/);
  assert.match(src, /data\?\.overdue_total/);
});

test("the converted note uses the business's own word for customers", () => {
  assert.match(src, /`Now \$\{term\("customers"\)\.toLowerCase\(\)\}`/);
});

test("number card tiles have a tone for each meaning", () => {
  for (const tone of ["info", "warning", "danger", "success"]) {
    assert.match(css, new RegExp(`\\.td-kpi-icon\\.tone-${tone}\\s*\\{[^}]*var\\(--zella-${tone}-bg\\)`));
  }
});

test("each row has one action (call, or email when there is no phone) that does not open the panel", () => {
  assert.match(src, /href=\{`tel:\$\{p\.phone\}`\}/);
  assert.match(src, /href=\{`mailto:\$\{p\.email\}`\}/);
  assert.match(src, /onClick=\{\(e\) => e\.stopPropagation\(\)\}/);
});

test("empty values follow the writing rules", () => {
  assert.match(src, />Never</);
  assert.doesNotMatch(src, /["'>]\s*None\s*[<"']/);
  assert.doesNotMatch(src, /Not yet<\/span>/);
});

test("lead cards and rows show tinted initials", () => {
  assert.match(src, /ba-avatar sm \$\{avatarHue\(name\)\}/);
});

test("a loading list shows the Zella Voice loader, not the word Loading", () => {
  assert.match(src, /<ZellaLoader \/>/);
  assert.doesNotMatch(src, /<p className="ba-muted">Loading…<\/p>/);
});

test("an empty board column says whether filters are hiding leads", () => {
  assert.match(src, /filtered \? "None match" : "No leads here yet"/);
});

test("on a phone the lead table folds its details under the name instead of scrolling", () => {
  assert.match(css, /\.ba-lead-table \.ba-wide \{ display: none; \}/);
  assert.match(src, /className="ba-phone-only"/);
});

test("on a phone the row action is a 44px icon button with its name kept for screen readers", () => {
  assert.match(css, /\.ba-lead-table \.col-actions \.ba-btn \{ min-width: var\(--zella-tap-min\); min-height: var\(--zella-tap-min\);/);
  assert.match(src, /aria-label=\{`Call \$\{name\}`\}/);
});

test("board cards say Not planned instead of leaving the follow up blank", () => {
  assert.doesNotMatch(src, /formatDay\(p\.next_follow_up_at, tz\)\}<\/span> : <span \/>\}/);
});

test("no matches tells people to change the filters", () => {
  assert.match(src, /Try a different search, or clear the filters\./);
});

test("Enter on a row's Call or Email link does not also open the row", () => {
  // the row has no key handler at all now; the name button opens the lead, and Call or Email keep their own keys
  assert.doesNotMatch(src, /<tr key=\{p\.id\}[^>]*onKeyDown/);
});

test("with filters on, the Overdue card says it counts every lead (the server's overdue_total is unfiltered)", () => {
  assert.match(src, /filtered \? "Across all leads" : overdueCount \? "Follow up now" : "Nothing late"/);
});

test("a long email or phone line is cut with an ellipsis and its full value kept in a tip, so phones never scroll", () => {
  assert.match(src, /<small className="ba-cell-truncate" title=\{p\.phone \? formatPhone\(p\.phone\) : p\.email \?\? ""\}>/);
  assert.match(css, /\.ba-lead-table \.ba-cell-truncate \{[^}]*text-overflow: ellipsis/);
});

test("a missing follow up time reads Not planned, since Not set is kept for settings", () => {
  assert.match(src, /const when = \(value, tz\) => \(value \? `\$\{formatDay\(value, tz\)\}, \$\{formatTime\(value, tz\)\}` : "Not planned"\);/);
});

test("on a phone the folded line keeps the owner and last contact the hidden columns held", () => {
  assert.match(src, /<small className="ba-phone-only">\{sourceName\(p\.source\)\}, \{p\.assigned_to \? roster\.nameOf\[p\.assigned_to\] \?\? "Team member" : "Unassigned"\}<\/small>/);
  assert.match(src, /<small className="ba-phone-only">\{isOverdue\(p\) \? "Overdue" : p\.next_follow_up_at \? `Next \$\{when\(p\.next_follow_up_at, tz\)\}` : "No follow up planned"\}, \{p\.last_contacted_at \? `contacted \$\{timeAgo\(p\.last_contacted_at\)\}` : "never contacted"\}<\/small>/);
});

test("the New card's note says only what its count means (a stage), and long names truncate", () => {
  assert.match(src, /label: "New", value: columnCount\("new"\), note: "Still in the New stage"/);
  assert.match(src, /className="ba-namebtn strong ba-cell-truncate" title=\{name\}/);
});

test("the lead's name is a real button that opens it; the row is not a fake control", () => {
  assert.match(src, /<button type="button" className="ba-namebtn strong ba-cell-truncate" title=\{name\} onClick=\{\(e\) => \{ e\.stopPropagation\(\); setOpenId\(p\.id\); \}\}>\{name\}<\/button>/);
  assert.match(src, /<tr key=\{p\.id\} onClick=\{\(\) => setOpenId\(p\.id\)\}[ >]/);
});

test("on a phone the List and Board switch is a 44px target", () => {
  assert.match(css, /\.ba-lead-head \.ba-segment button \{ min-height: var\(--zella-tap-min\); \}/);
});

test("a row's Call and Email respect the lead's opt outs, and a lead who opted out of both says so", () => {
  assert.match(src, /const canCall = Boolean\(p\.phone\) && !p\.do_not_contact && !p\.do_not_call;/);
  assert.match(src, /const canEmail = Boolean\(p\.email\) && !p\.do_not_contact && !p\.do_not_email;/);
  assert.match(src, /\{canCall\n\s+\? <a className="ba-btn sm" href=\{`tel:/);
  assert.match(src, /: p\.do_not_contact \|\| p\.do_not_call \|\| p\.do_not_email \? <span className="ba-muted">Opted out<\/span> : null\}/);
});

test("on a phone an assigned lead never reads Unassigned while the team list loads or fails", () => {
  const src = readFileSync(new URL("../src/BusinessLeads.jsx", import.meta.url), "utf8");
  assert.match(src, /\{sourceName\(p\.source\)\}, \{p\.assigned_to \? roster\.nameOf\[p\.assigned_to\] \?\? "Team member" : "Unassigned"\}/);
  assert.doesNotMatch(src, /roster\.nameOf\[p\.assigned_to\] \?\? "Unassigned"/);
});

test("Leads switch to the phone layout at the same width as the phone navigation (767px, PHONE_MAX)", () => {
  const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
  assert.match(css, /@media \(max-width: 767px\) \{   \/\* a phone folds source and follow up under the name/);
  assert.doesNotMatch(css, /@media \(max-width: 760px\) \{   \/\* a phone folds source/);
});

test("overdue follow ups are flagged in the danger colour (red), and phone targets use the shared tap size token", () => {
  const src = readFileSync(new URL("../src/BusinessLeads.jsx", import.meta.url), "utf8");
  const css = readFileSync(new URL("../src/BusinessApp.css", import.meta.url), "utf8");
  assert.equal((src.match(/<span className="ba-flag danger"><Icon name="schedule" size="sm" \/>/g) ?? []).length, 3);
  assert.doesNotMatch(src, /<span className="ba-flag"><Icon name="schedule"/);
  assert.match(css, /\.ba-flag\.danger \{ color: var\(--ba-danger\); \}/);
  assert.match(css, /\.ba-lead-head \.ba-segment button \{ min-height: var\(--zella-tap-min\); \}/);
  assert.match(css, /\.ba-lead-table \.col-actions \.ba-btn \{ min-width: var\(--zella-tap-min\); min-height: var\(--zella-tap-min\);/);
});

test("the lead panel offers no Call link for a lead who opted out of calls or of all contact", () => {
  assert.match(src, /const panelCanCall = Boolean\(person\.phone\) && !person\.do_not_contact && !person\.do_not_call;/);
  assert.match(src, /\{panelCanCall\n\s+\? <a className="ba-btn sm" href=\{`tel:\$\{person\.phone\}`\}><Icon name="call" size="sm" \/>\{formatPhone\(person\.phone\)\}<\/a>\n\s+: person\.phone && <span className="ba-muted">\{formatPhone\(person\.phone\)\}, opted out of calls<\/span>\}/);
});

test("on a phone the folded follow up line keeps the time, so two follow ups on one day differ", () => {
  assert.match(src, /p\.next_follow_up_at \? `Next \$\{when\(p\.next_follow_up_at, tz\)\}`/);
});
