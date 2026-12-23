import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (f) => readFileSync(new URL(`../src/${f}`, import.meta.url), "utf8");

test("ChipSelect keeps the real select for keyboard and screen readers, drawn as a chip", () => {
  const src = read("ui/ChipSelect.jsx");
  assert.match(src, /export function ChipSelect\(\{ label, value, options, onChange, disabled, lead, tone = "", missing = "No longer available" \}\)/);
  assert.match(src, /<select aria-label=\{label\}/);
  assert.match(src, /className="zv-chip-face" aria-hidden="true"/);
  assert.match(src, /<Icon name="expand_more" size="sm" \/>/);
});

test("the chip uses tokens only, shows focus, and is a full touch target on phones", () => {
  const css = read("ui/chipSelect.css");
  assert.doesNotMatch(css, /#[0-9a-fA-F]{3,6}\b/);
  assert.doesNotMatch(css, /border-radius: \d/, "the pill uses the radius token, not a raw value");
  assert.match(css, /border-radius: var\(--zella-radius-full\)/);
  assert.match(css, /\.zv-chip-select select \{[^}]*opacity: 0/);
  assert.match(css, /\.zv-chip-select:has\(select:focus-visible\) \.zv-chip-face \{[^}]*outline/);
  assert.match(css, /@media \(max-width: 860px\) \{[^}]*\.zv-chip-face \{ min-height: var\(--zella-tap-min\); \}/);
  for (const t of ["danger", "warning", "success", "info"]) assert.match(css, new RegExp(`\\.zv-chip-select\\.tone-${t} \\.zv-chip-lead \\{ color: var\\(--zella-${t}\\); \\}`));
});

test("the Inbox uses chips for assigned to, priority and status", () => {
  const src = read("BusinessInbox.jsx");
  assert.match(src, /<ChipSelect label="Assigned to"/);
  assert.match(src, /<ChipSelect label="Priority"/);
  assert.match(src, /<ChipSelect label="Status"/);
  assert.doesNotMatch(src, /<label className="ba-select"><span>Priority<\/span>/);
});

test("every CRM filter dropdown is a chip now, none plain", () => {
  for (const f of ["BusinessCheckIns.jsx", "BusinessLeads.jsx", "BusinessPages.jsx", "BusinessProfile.jsx", "BusinessRecords.jsx", "tasks/FollowThrough.jsx"]) {
    const src = read(f);
    assert.doesNotMatch(src, /className="ba-select"/, f);
    assert.doesNotMatch(src, /<label className="ba-select[^"]*"><span>[^<]*<\/span>\s*<select/, `${f} still draws a plain filter select`);
    assert.match(src, /import \{ ChipSelect \} from "\.\.?\/ui\/ChipSelect\.jsx";/, f);
    assert.match(src, /<ChipSelect\b/, `${f} imports ChipSelect but never uses it`);
  }
});

test("check ins and a record's workflow wait with the Zella Voice loader", () => {   // Follow through: the kit's own loading state
  for (const f of ["BusinessCheckIns.jsx", "RecordWorkflow.jsx"]) {
    const src = read(f);
    assert.doesNotMatch(src, /<p className="ba-muted">Loading…<\/p>/, f);
    assert.match(src, /import \{ ZellaLoader \} from "\.\/ui\/ZellaLoader\.jsx";/, f);
    assert.match(src, /<ZellaLoader \/>/, f);
  }
});

test("a chosen value that is no longer an option is shown truthfully, never as the first option", () => {
  const src = read("ui/ChipSelect.jsx");
  assert.match(src, /missing = "No longer available"/);
  assert.match(src, /const known = options\.some\(\(\[v\]\) => v === value\);/);
  assert.match(src, /const list = known \? options : \[\[value, missing\], \.\.\.options\];/);
});

test("follow through shows the loader, not the last range's results, while a new range loads", () => {
  const src = read("tasks/FollowThrough.jsx");
  assert.match(src, /return \{ days, rows: r\.data \};/);
  assert.match(src, /const d = due\.data\?\.days === days \? due\.data\.rows : null;/);
});

test("records' Show chip leaves out a status whose key is a reserved filter (open, closed, all)", () => {
  const src = read("BusinessRecords.jsx");
  assert.match(src, /type\.statuses\.filter\(\(s\) => !\["open", "closed", "all"\]\.includes\(s\.key\)\)\.map/);
});

test("a profile assigned to someone off the active team list reads Team member and keeps the assignment", () => {
  assert.match(read("BusinessProfile.jsx"), /<ChipSelect label="Assigned to" value=\{person\.assigned_to \?\? ""\}[^>]*missing="Team member"/);
});

test("a check in card offers Not assigned only while nobody is assigned, since there is no unassign action", () => {
  assert.match(read("BusinessCheckIns.jsx"), /options=\{\[\.\.\.\(a\.staff_id \? \[\] : \[\["", "Not assigned"\]\]\), \.\.\.staff/);
});
