// Create a business, step 5 (owner, 14 Dec 2026: "yes build step 5"; mock-up create-hours on the shadcn UI Kit): the
// rows in the mock-up's order, built from the kit (Field rows, Switch, Input, NativeSelect, Textarea, Table, Dialog,
// Button), times the US way, breaks, the business's own words, nothing from the old wizard form styles.
import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const read = (p) => readFileSync(new URL(p, import.meta.url), "utf8");
const step = () => read("../src/wizard/OperationsStep.jsx");

test("the rows follow the mock-up, in order", () => {
  const s = step();
  const order = ['label="Opening hours"', "<ClosedDays", 'label="Short description"', "config.details.map", "label={services}", 'label="Booking"'];
  let at = -1;
  for (const w of order) { const i = s.indexOf(w); assert.ok(i > at, `${w} in order`); at = i; }
});

test("built from the shadcn UI Kit, not the old form styles", () => {
  const s = step();
  for (const c of ['from "@/components/ui/switch"', 'from "@/components/ui/table"', 'from "@/components/ui/dialog"', 'from "@/components/ui/button"',
    'from "@/components/ui/input"', 'from "@/components/ui/native-select"', 'from "@/components/ui/textarea"', 'from "./kitField"']) assert.ok(s.includes(c), c);
  assert.doesNotMatch(s, /wiz-hours|wiz-inline-check|ListEditor|<select|<input |<textarea/);
});

test("hours: a switch per day, US times, breaks, copy Monday, the time zone named", () => {
  const s = step();
  assert.match(s, /<Switch [^>]*aria-label=\{`\$\{label\} open`\}/);
  assert.match(s, /Add a break/);
  assert.match(s, /Copy Monday's hours to every open day/);
  assert.match(s, /timeLabel\(/);
  assert.match(s, /dayProblem\(h\)/);
  assert.match(s, /In \$\{zoneName\} time, from step 1\./);
});

test("services in a table with an edit dialog; the business's own word", () => {
  const s = step();
  assert.match(s, /termFor\(terminology, "services"\)/);
  assert.match(s, /<TableHead>Usual length<\/TableHead>/);
  assert.match(s, /`Add \$\{termFor\(terminology, "service"\)\.toLowerCase\(\)\}`/);
  assert.match(s, /<DialogTitle>/);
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

test("the chosen Yes or No is coral", () => {
  const css = readFileSync(new URL("../src/CreateBusinessWizard.css", import.meta.url), "utf8");
  // a coral edge on the coral tint with dark text, like the chosen cards: white on coral is too faint to read (UX-19)
  assert.match(css, /\.wiz-yesno \[role="radio"\]\[aria-checked="true"\] \{ background: var\(--zella-primary-soft\); box-shadow: inset 0 0 0 2px var\(--zella-live\); color: var\(--zella-text\); \}/);
});
