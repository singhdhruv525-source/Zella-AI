// Owner decision D-317 (20 Dec 2026): on an admin page an empty or not set value is the shared small dash (EmptyValue
// or orDash), never a hand typed "None", "Not set", "n/a" or a dash. This guard fails when a new one is typed.
// A real state ("None" for a zero discount, "Not set" for a switch that reports set or not) or a failed read keeps
// its words; those few are listed below with why.
//   cd web && node --test tests/adminEmptyValue.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join, relative } from "node:path";
import { fileURLToPath } from "node:url";

const SRC = fileURLToPath(new URL("../src/", import.meta.url));

// The admin dashboard's pages: everything in src/admin, and the top level pages only the admin dashboard opens.
// Not the business app or the CRM, and not the shared settings kit (its Facts keeps "None").
// (Integrations, Platform operations and monitoring are tabs of the Operations page in src/admin/opsKit now, and the
// Plans page is the Plans and offers page in src/admin/plansKit)
const TOP = ["OwnerDashboard.jsx", "OwnerOverview.jsx", "BusinessesPage.jsx", "BusinessDetails.jsx",
  "OffersPage.jsx", "SecurityAbuse.jsx", "AuditLogs.jsx",
  "SupportTickets.jsx", "UsersAccess.jsx", "AdminAlertsBell.jsx", "ownerFormat.js", "CreateBusinessWizard.jsx"];
// the Create business wizard's own modules (it opens only in the admin dashboard); not those the business app shares
const WIZARD_SHARED = new Set(["fields.jsx", "teamStep.js", "api.js"]);
function walk(dir) {
  return readdirSync(dir).flatMap((n) => {
    const p = join(dir, n);
    return statSync(p).isDirectory() ? walk(p) : /\.(jsx?|mjs)$/.test(n) && !/\.test\./.test(n) ? [p] : [];
  });
}
const FILES = [...TOP.map((f) => join(SRC, f)), ...walk(join(SRC, "admin")),
  ...walk(join(SRC, "wizard")).filter((p) => !WIZARD_SHARED.has(p.split(/[\\/]/).pop()))];

// a value's fallback typed by hand (`?? "None"`, `|| "Not set"`, `: "n/a"`), or the words alone as JSX text
const FALLBACK = /(?:\?\?|\|\||[?:])\s*["'`](None|Not set|n\/a|N\/A|\u2014|\u2013|-)["'`]/g;
const JSX_TEXT = />\s*(None|Not set|n\/a|N\/A|\u2014|\u2013)\s*</g;
// or the word as a whole string anywhere: in a JSX expression, an array, a call or an assignment ({"None"},
// ["Runs", "n/a"], cell("Not set"), const label = "None"); a lone minus is caught only in the forms above, since
// split("-") and join("-") are not empty values
// (an EmptyValue label, `label="None"` or a default `{ label = "Not set" }`, is the spoken name, not a typed value)
const WHOLE = /(?<![\w])(?<!label=)(?<![{,]\s*label = )["'`](None|Not set|n\/a|N\/A|\u2014|\u2013)["'`]/g;
// or a helper that answers with the word: `return "None"`
const RETURNED = /\breturn\s+["'`](None|Not set|n\/a|N\/A|\u2014|\u2013|-)["'`]/g;

// Real states, not empty values (file: the text around the words, and why)
const ALLOWED = [
  ["admin/opsKit/HealthTab.jsx", 'h.n8n_address_set ? "Set" : "Not set"', "a switch the server reports as set or not"],
  ["admin/opsKit/kit.jsx", 'export function Facts({ rows, empty = "Not set" })', "the spoken name of Facts' EmptyValue"],
  ["admin/ContactLookup.jsx", '.join("; ") : "None"],', "no customer records: a count of zero"],
  ["admin/ContactLookup.jsx", 'words(result.last_blocked.reason)}` : ""}` : "None"],', "no message was ever blocked: a real state"],
  ["admin/aiphone/CallsView.jsx", '.length}` : "None"', "no tool calls: a count of zero (its note says so)"],
  ["admin/OffersDesk.jsx", "<span>Taken off charges</span><b>None</b>", "nothing is taken off charges yet: a real zero (its note says why)"],
  ["admin/plansKit/BillingRules.jsx", '`${p.minimum_billable_seconds} seconds` : "None"', "no minimum per call: a real zero"],
  ["admin/plansKit/BillingRules.jsx", '`Shorter than ${p.ignore_under_seconds} seconds` : "None"', "no calls left uncounted: a real zero"],
  ["admin/planDiscount.js", 'if (!Number.isSafeInteger(bp) || bp < 0) return "Not set";', "a discount's words, also used in sentences and the wizard (bpText)"],
  ["admin/planDiscount.js", 'if (bp === 0) return "None";', "a zero discount"],
  ["admin/priceList.js", 'if (v === 0) return "None";', "an allowance of zero"],
  ["admin/priceList.js", 'const GREY = new Set(["Not stated", "Set in the contract", "Not available", "Priced in the contract", "Not set"]);', "the price list's grey words"],
  ["admin/priceList.js", 'return cell("Not set");', "the price list's own words for a cell (priceList tests)"],
  ["admin/priceList.js", 'if (t !== "Not set") return', "reads the price list's own words"],
  ["admin/plans.js", 'if (price === "Not set") return "Price not set";', "reads the price list's own words"],
  ["admin/priceList.js", 'return { text: "Not set", muted: true', "the price list's own muted words for a cell (priceList tests)"],
  ["admin/priceList.js", 'custom(p) ? "Quoted per business" : "Not set"', "the price list's own words for a yearly price (priceList tests)"],
  ["admin/priceList.js", '${whole(p.setup_fee)}, once` : "Not set"', "the price list's own words for a setup fee (priceList tests)"],
  ["admin/priceList.js", 'v === 365 ? "1 year" : v === 0 ? "None"', "a period of zero days"],
  ["admin/priceList.js", 'p.overage?.[r] ? "Not set" : custom(p)', "the price list's own words for an overage (priceList tests)"],
  ["admin/plansHome.js", 'amountText(p.monthly, { whole: true }) : "Not set"', "a plan card's price words (plansHome tests)"],
  ["admin/plansHome.js", 'discount: `Discount: ${parts.length ? parts.join(", ") : "None"}`', "inside a sentence (Discount: None)"],
  ["admin/voiceView.js", '"not set": "Not set"', "the stored auth mode named not set"],
  ["wizard/OperationsStep.jsx", '<NativeSelectOption value="">Not set</NativeSelectOption>', "a choice in a picker"],
  ["wizard/OperationsStep.jsx", '[[0, "None"], [5, "5 min"]', "a gap of zero between bookings: a real choice"],
  ["admin/industries/IndustryDetail.jsx", '<NativeSelectOption value="">Not set</NativeSelectOption>', "a choice in a picker"],
  ["admin/adminOps.jsx", 'empty = "Not set"', "EmptyValue's spoken name"],
  ["OffersPage.jsx", 'n < 0 ? "-" : ""', "a minus sign"],
];

// Every hand typed empty word in one file's text, read whole so a match may run over lines; each is named by the line
// it starts on. A match on a comment line, or inside a waiver's exact text, is left out.
function scanText(rel, text) {
  const lines = text.split("\n");
  // the text each waiver covers in this file, as [start, end) ranges: a waiver covers only the words inside it
  const covered = ALLOWED.filter(([f]) => f === rel).flatMap(([, around]) => {
    const out = [];
    for (let i = text.indexOf(around); i >= 0; i = text.indexOf(around, i + 1)) out.push([i, i + around.length]);
    return out;
  });
  const found = new Map();   // one hit per word, however many patterns see it: keyed by where the word is
  for (const re of [FALLBACK, JSX_TEXT, RETURNED, WHOLE]) {
    for (const m of text.matchAll(new RegExp(re.source, re.flags))) {
      const at = m.index + m[0].lastIndexOf(m[1]);
      const first = text.slice(0, m.index).split("\n").length - 1;
      if (/^\s*(\/\/|\*|\/\*|\{\/\*)/.test(lines[first])) continue;   // comments, a JSX comment too
      if (covered.some(([a, b]) => at >= a && at + m[1].length <= b)) continue;
      if (!found.has(at)) found.set(at, `${rel}:${first + 1}: ${m[0].replace(/\s+/g, " ").replace(/>\s/, ">").replace(/\s</, "<").trim()}`);
    }
  }
  return [...found.entries()].sort((a, b) => a[0] - b[0]).map(([, v]) => v);
}
const read = (file) => [relative(SRC, file).replace(/\\/g, "/"), readFileSync(file, "utf8")];
const hits = () => FILES.flatMap((file) => scanText(...read(file)));
// waivers no line needs any more (each must still sit on a line with a hand typed word)
function unusedWaivers() {
  const texts = new Map(FILES.map((file) => read(file)));
  return ALLOWED.filter(([f, around]) => !(texts.get(f) ?? "").includes(around)).map(([f, around]) => `${f}: ${around}`);
}

test("no admin page types its own empty word; it uses EmptyValue or orDash (D-317)", () => {
  assert.ok(FILES.length > 50, "the admin pages were found");
  assert.deepEqual(hits(), []);
});

test("the guard catches each hand typed empty word", () => {
  for (const s of ['x ?? "None"', 'x || "Not set"', 'a ? b : "n/a"', 'x ?? "\u2014"', 'x || "-"', "<td>None</td>", "<b>\u2013</b>"]) {
    FALLBACK.lastIndex = 0; JSX_TEXT.lastIndex = 0;
    assert.ok([...s.matchAll(FALLBACK), ...s.matchAll(JSX_TEXT)].length > 0, s);
  }
  // real words that only start like one stay clean
  for (const s of ['x ?? "None yet"', 'x || "Not set up"', '"No plan"', "<b>Not made yet</b>"]) {
    assert.equal([...s.matchAll(FALLBACK), ...s.matchAll(JSX_TEXT)].length, 0, s);
  }
});

// CodeAnt on #898: an industry's starting facts leave a missing value empty, so the page's Facts must draw EmptyValue
test("the industry page's Facts draws the dash for an empty value, never a blank cell", () => {
  const page = readFileSync(join(SRC, "admin/industries/IndustryDetail.jsx"), "utf8");
  const facts = page.slice(page.indexOf("function Facts("), page.indexOf("function Head("));
  assert.match(facts, /v === null \|\| v === undefined \|\| v === "" \? <EmptyValue \/> : v/);
  assert.match(page, /import \{ EmptyValue, friendlyError \} from "\.\.\/adminOps\.jsx";/);
});

// CodeAnt on #898 (20 Dec): the guard reads each file whole, so a fallback or JSX text split over lines is caught
test("a hand typed empty word split over lines is caught too", () => {
  assert.equal(typeof scanText, "function");
  assert.deepEqual(scanText("admin/x.jsx", 'const a = x ??\n  "None";'), ['admin/x.jsx:1: ?? "None"']);
  assert.deepEqual(scanText("admin/x.jsx", "<td>\n  None\n</td>"), ["admin/x.jsx:1: >None<"]);
  assert.deepEqual(scanText("admin/x.jsx", '// x ?? "None" in a comment'), []);
});

// CodeAnt on #898 (20 Dec): a waiver names the exact text around the words, never the bare words, and every waiver
// is still needed, so a new `?? "Not set"` in a waived file still fails
test("each waiver is specific and still matches a real line", () => {
  for (const [f, around] of ALLOWED) {
    assert.ok(!/^["'`]?(None|Not set)["'`]?$/.test(around.trim()), `${f}: ${around} is too broad`);
    assert.ok(around.replace(/["'`]?(None|Not set)["'`]?/, "").trim().length >= 6, `${f}: ${around} needs more of its line`);
  }
  assert.deepEqual(unusedWaivers(), []);
  assert.deepEqual(scanText("admin/priceList.js", 'const z = y ?? "Not set";'), ['admin/priceList.js:1: ?? "Not set"']);
});

// CodeAnt on #898 (20 Dec): a connection with no problem isn't said to have no error; on the Operations page's
// Integrations tab (it was IntegrationsPage.jsx) an empty problem is the dash, spoken "None", and a connection that
// never synced says Never
test("Integrations: no problem is the dash spoken as None; never synced says Never", () => {
  const tab = readFileSync(join(SRC, "admin/opsKit/IntegrationsTab.jsx"), "utf8");
  assert.match(tab, /: <EmptyValue label="None" \/>\)\]/);
  assert.match(tab, /\["Last sync", \(c\) => \(c\.last_synced_at \? formatDateTime\(c\.last_synced_at\) : <span className="tw:text-muted-foreground">Never<\/span>\)\]/);
  assert.doesNotMatch(tab, /No error/);
});

// CodeAnt on #898 (20 Dec): the admin's own format helpers (ownerFormat.js) gave the word "None" for a missing time
// or length; they give the small dash now, and the guard reads them and catches `return "None"` too
test("the admin format helpers give the small dash for a missing value, and the guard covers them", async () => {
  const { EMPTY } = await import("../src/lib/format.js");
  const f = await import("../src/ownerFormat.js");
  for (const fn of [f.formatDate, f.formatDateTime, f.timeAgo]) for (const v of [null, undefined, ""]) assert.equal(fn(v), EMPTY);
  assert.equal(f.formatDuration(null), EMPTY);
  assert.ok(FILES.some((p) => p.endsWith("ownerFormat.js")));
  assert.deepEqual(scanText("admin/x.js", 'function a(v) {\n  if (!v) return "None";\n}'), ['admin/x.js:2: return "None"']);
});

// CodeAnt on #898 (20 Dec, round 4): an empty word written anywhere as a whole string is caught, not only after
// `??`, `||`, `?`, `:` or `return`: in a JSX expression, an array, a call or an assignment
test("an empty word as a whole string is caught in any form", () => {
  for (const code of ['<td>{"None"}</td>', '["Runs", "n/a"]', 'cell("Not set")', 'const label = "None";', "x = '\u2014';"]) {
    assert.equal(scanText("admin/x.jsx", code).length, 1, code);
  }
  // longer words and a lone minus in a split or join stay clean
  for (const code of ['"None yet"', '"Not set up"', 'a.split("-")', '[a, b].join("-")', '"No plan"']) {
    assert.deepEqual(scanText("admin/x.jsx", code), [], code);
  }
});

// CodeAnt on #898 (20 Dec, round 4): a waiver covers its own words only, never a second empty word on the same line
test("a waiver covers only the words inside its own text", () => {
  const waived = '["n8n address", h.n8n_address_set ? "Set" : "Not set"],';
  assert.deepEqual(scanText("admin/opsKit/HealthTab.jsx", waived), []);
  assert.equal(scanText("admin/opsKit/HealthTab.jsx", waived.replace("],", ' ?? "Not set"],')).length, 1);
});

// CodeAnt on #898 (20 Dec, round 5): the Create business wizard opens only in the admin dashboard, so it is an admin
// page under D-317: the guard reads it and its steps (not the few wizard modules the business app shares)
test("the guard reads the Create business wizard and its steps", () => {
  assert.ok(FILES.some((p) => p.endsWith("CreateBusinessWizard.jsx")));
  assert.ok(FILES.some((p) => p.endsWith("wizard/OperationsStep.jsx")));
  for (const shared of ["wizard/fields.jsx", "wizard/teamStep.js", "wizard/api.js"]) assert.ok(!FILES.some((p) => p.endsWith(shared)), shared);
});
