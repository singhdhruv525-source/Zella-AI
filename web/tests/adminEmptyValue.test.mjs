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
const TOP = ["OwnerDashboard.jsx", "OwnerOverview.jsx", "BusinessesPage.jsx", "BusinessDetails.jsx", "IntegrationsPage.jsx",
  "OffersPage.jsx", "PlansPage.jsx", "PlatformOperations.jsx", "PlatformMonitoring.jsx", "SecurityAbuse.jsx", "AuditLogs.jsx",
  "SupportTickets.jsx", "UsersAccess.jsx", "AdminAlertsBell.jsx"];
function walk(dir) {
  return readdirSync(dir).flatMap((n) => {
    const p = join(dir, n);
    return statSync(p).isDirectory() ? walk(p) : /\.(jsx?|mjs)$/.test(n) && !/\.test\./.test(n) ? [p] : [];
  });
}
const FILES = [...TOP.map((f) => join(SRC, f)), ...walk(join(SRC, "admin"))];

// a value's fallback typed by hand (`?? "None"`, `|| "Not set"`, `: "n/a"`), or the words alone as JSX text
const FALLBACK = /(?:\?\?|\|\||[?:])\s*["'`](None|Not set|n\/a|N\/A|\u2014|\u2013|-)["'`]/g;
const JSX_TEXT = />\s*(None|Not set|n\/a|N\/A|\u2014|\u2013)\s*</g;

// Real states, not empty values (file: the text around the words, and why)
const ALLOWED = [
  ["admin/AutomationsPage.jsx", 'h.n8n_address_set ? "Set" : "Not set"', "a switch the server reports as set or not"],
  ["admin/MessagingPage.jsx", 'o.live.sms_sender_set ? "Set" : "Not set"', "a switch the server reports as set or not"],
  ["admin/MessagingPage.jsx", 'o.live.email_sender_set ? "Set" : "Not set"', "a switch the server reports as set or not"],
  ["admin/ContactLookup.jsx", ': "None"],', "no customer records: a count of zero"],
  ["admin/aiphone/CallsView.jsx", '.length}` : "None"', "no tool calls: a count of zero (its note says so)"],
  ["admin/OffersDesk.jsx", "<span>Taken off charges</span><b>None</b>", "nothing is taken off charges yet: a real zero (its note says why)"],
  ["admin/planDiscount.js", 'return "Not set";', "a discount's words inside a sentence (string helper)"],
  ["admin/planDiscount.js", 'return "None";', "a zero discount"],
  ["admin/priceList.js", '"Not set"', "the price list's own words, kept as text for its cells and checks (priceList tests)"],
  ["admin/priceList.js", '"None"', "a zero allowance or period"],
  ["admin/plansHome.js", '"Not set"', "a plan card's price words (plansHome tests)"],
  ["admin/plansHome.js", '"None"', "inside a sentence (Discount: None)"],
  ["admin/PlansHome.jsx", '?.value ?? "Not set"', "a string the page reads further (pick().replace)"],
  ["admin/voiceView.js", '"not set": "Not set"', "the stored auth mode named not set"],
  ["admin/industries/IndustryDetail.jsx", '<NativeSelectOption value="">Not set</NativeSelectOption>', "a choice in a picker"],
  ["admin/adminOps.jsx", 'empty = "Not set"', "EmptyValue's spoken name"],
  ["AuditLogs.jsx", 'v === "not set" ? "Not set"', "a stored value that says not set"],
  ["OffersPage.jsx", 'n < 0 ? "-" : ""', "a minus sign"],
  ["PlansPage.jsx", 'label = "Not set"', "the spoken name of the page's empty value"],
];

function hits() {
  const out = [];
  for (const file of FILES) {
    const rel = relative(SRC, file).replace(/\\/g, "/");
    const lines = readFileSync(file, "utf8").split("\n");
    lines.forEach((line, i) => {
      if (/^\s*(\/\/|\*)/.test(line)) return;   // comments
      for (const re of [FALLBACK, JSX_TEXT]) {
        for (const m of line.matchAll(re)) {
          const ok = ALLOWED.some(([f, around]) => f === rel && line.includes(around));
          if (!ok) out.push(`${rel}:${i + 1}: ${m[0].trim()}`);
        }
      }
    });
  }
  return out;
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
