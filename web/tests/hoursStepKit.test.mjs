// Create a business, step 5 (owner, 14 Dec 2026: "yes build step 5"; mock-up create-hours on the shadcn UI Kit): the
// rows in the mock-up's order, built from the kit (Field rows, Switch, Input, NativeSelect, Textarea, Table, Dialog,
// Button), times the US way, breaks, the business's own words, nothing from the old wizard form styles.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p) => readFileSync(new URL(p, import.meta.url), "utf8");
const step = () => read("../src/wizard/OperationsStep.jsx");

// owner, 16 Dec 2026 ("build it", layout B of mock-up create-hours-kit): the week on the page, then a summary row for
// each other part, edited in a side panel, as the AI receptionist step
test("layout B: the opening hours on the page, then the summary rows in the mock-up's order", () => {
  const s = step();
  assert.match(s, /<Section title="Opening hours"/);
  const order = ['["closed", "Closed days"', '["about", "About the business"', '["services", services', '["booking", "Booking"'];
  let at = s.indexOf('<Section title="Opening hours"') - 1;
  at = -1;
  for (const w of order) { const i = s.indexOf(w); assert.ok(i > at, `${w} in order`); at = i; }
  assert.match(s, /<ItemActions><Button type="button" variant="outline" size="sm" onClick=\{\(\) => edit\(key\)\}/);
  assert.match(s, /<Sheet open=\{Boolean\(part\)\} onOpenChange=\{\(o\) => \{ if \(!o\) cancel\(\); \}\}>/);
  // Cancel puts the part back as it was; closed days save on their own, so their panel only has Done
  assert.match(s, /const cancel = \(\) => \{ if \(before\.current\) onChange\(before\.current\);/);
  assert.match(s, /open === "closed"\s*\? <Button type="button" onClick=\{keep\}>Done<\/Button>/);
});

test("built from the shadcn UI Kit, not the old form styles", () => {
  const s = step();
  for (const c of ['from "@/components/ui/switch"', 'from "@/components/ui/sheet"', 'from "@/components/ui/item"', 'from "@/components/ui/button"',
    'from "@/components/ui/input"', 'from "@/components/ui/native-select"', 'from "@/components/ui/textarea"', 'from "@/components/ui/card"',
    'from "@/components/ui/empty"', 'from "@/components/ui/radio-group"', 'from "@/components/ui/field"']) assert.ok(s.includes(c), c);
  assert.doesNotMatch(s, /wiz-|owner-form-grid|owner-field|ListEditor|<select|<input |<textarea|kitField/);
});

test("hours: a switch per day, US times every 15 minutes, breaks, copy Monday, the time zone named", () => {
  const s = step();
  assert.match(s, /<Switch [^>]*aria-label=\{`\$\{label\} open`\}/);
  assert.match(s, /timeOptions\(value\)\.map/);
  assert.match(s, /Add a break/);
  assert.match(s, /Copy Monday's hours to every open day/);
  assert.match(s, /dayProblem\(h\)/);
  assert.match(s, /In \$\{zoneName\} time, from step 1\./);
  assert.match(s, /Every location uses these hours\./);
});

test("services in the business's own word, each edited in its own side panel; a refused one is marked", () => {
  const s = step();
  assert.match(s, /termFor\(terminology, "services"\)/);
  assert.match(s, /\{`Add \$\{serviceWord\}`\}/);
  assert.match(s, /<ServiceSheet editing=\{editing\}/);
  assert.match(s, /Another \{word\} already has this name\./);
  assert.match(s, /refused\?\.service === i && <StatusBadge tone="danger">Needs attention<\/StatusBadge>/);
  assert.match(s, /maxLength=\{120\}/);
  assert.match(s, /disabled=\{value\.services\.length >= 100\}/);
});

test("the step's purpose line is the mock-up's", () => {
  assert.match(read("../src/CreateBusinessWizard.jsx"), /operations: "When the business is open, what it does, and how visits are booked\. The AI receptionist says only what is here\.",/);
});

// owner checklist redo (15 Dec 2026), against the approved mock-up create-hours: no red words before the admin acts,
// no asterisks (the hint says what's required, in the industry's words), and the chosen Yes or No is coral (the palette)
test("a day asks for its times only after a save was tried; times typed wrong show at once", () => {
  const s = readFileSync(new URL("../src/wizard/OperationsStep.jsx", import.meta.url), "utf8");
  assert.match(s, /const shown = problem && \(showErrors \|\| problem !== MISSING_TIMES\);/);
  assert.match(s, /<DayRow key=\{day\} label=\{label\} h=\{value\.hours\[day\]\} showErrors=\{showErrors\}/);
  assert.match(readFileSync(new URL("../src/CreateBusinessWizard.jsx", import.meta.url), "utf8"), /<OperationsStep [^>]*showErrors=\{showErrors\}/);
});

test("industry questions have no asterisks; a required one says so in its hint, in the industry's words", () => {
  const s = readFileSync(new URL("../src/wizard/OperationsStep.jsx", import.meta.url), "utf8");
  assert.doesNotMatch(s, /<Field[^>]*required=\{field\.required\}/);
  assert.match(s, /field\.required \? \[`Required for \$\{industryWord\}`, field\.hint\]\.filter\(Boolean\)\.join\("\. "\)/);
});

test("a Yes or No question is the kit's radio pair, so it can be left unanswered; the chosen one is coral (the kit's theme)", () => {
  const s = step();
  assert.match(s, /<RadioGroup value=\{v\} onValueChange=\{\(x\) => onChange\(x === "yes"\)\} aria-label=\{field\.label\}/);
  assert.match(s, /const v = value === true \? "yes" : value === false \? "no" : "";/);
  assert.match(read("../src/components/ui/radio-group.jsx"), /data-\[state=checked\]|border-primary|text-primary/);
});

// CodeAnt on #852 (OperationsStep.jsx:109): a radio stays chosen when pressed again, so an optional Yes or No answered by
// mistake has its own Clear answer, which puts it back to unanswered ("", not saved); a required one has none
test("an optional Yes or No can be put back to unanswered", () => {
  const s = read("../src/wizard/OperationsStep.jsx");
  assert.match(s, /\{v && !field\.required && \(\s*<Button type="button" variant="link" size="sm"[^>]*onClick=\{\(\) => onChange\(""\)\}>Clear answer<\/Button>/);
});
