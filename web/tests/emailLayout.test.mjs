// The one shared email layout (supabase/functions/_shared/businessEmails.js, ARC-7, owner decision MA4): every tone
// and every part renders in HTML and in the plain text twin, strict mode holds an email with a missing fact, N1 never
// carries customer details, the dark mode classes and the Outlook wrapper are there, each email stays under 100 KB,
// dates are American, "Zella Voice" is never split, nothing claims an attachment, and a snapshot per catalogue entry.
//   cd web && node --test tests/emailLayout.test.mjs          (UPDATE_SNAPSHOTS=1 to rewrite the snapshot file)
import { fileURLToPath } from "node:url";
import test from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync, writeFileSync, existsSync } from "node:fs";
import * as shared from "../supabase/functions/_shared/businessEmails.js";
import * as preview from "../src/emails/businessEmails.js";

const { EMAILS, SAMPLE, TONES, BLOCK_TYPES, ICONS, BRAND_LOGO, renderEmail, renderLayout, noticeWords } = shared;
const DEF = { code: "T1", name: "Test", group: "service", mandatory: true };
const D = { ...SAMPLE };
const PARTS = [
  { t: "rows", title: "Rows title", rows: [["user", "Row label", "Row value", ["Row chip", "good"]], ["clock", "Second label", "Second value"]] },
  { t: "nowAfter", title: "Now after title", items: [["Monthly total", "$1,094.00", "$1,133.00", "From Jan 1, 2027"]] },
  { t: "receipt", title: "Receipt title", ref: "Invoice ZV 1", status: ["Paid", "good"], lines: [["Line one", "$27.68", "Dec 10 to Dec 31, 2026"], ["Tax", "$0.00"]], total: ["Paid today", "$27.68"], note: "Amounts in US dollars." },
  { t: "timeline", title: "Timeline title", steps: [["done", "check", "Step done", "Dec 2, 2026", ["Done"]], ["now", "clock", "Step now", "Now", ["Now"]], ["later", "bolt", "Step later", "Later"]] },
  { t: "stats", title: "Stats title", tiles: [["Calls", "87"], ["Booked", "23", null, true]] },
  { t: "meter", title: "Meter title", label: "Minutes used", pct: 80, marks: ["1,600 used", "2,000 in your plan"] },
  { t: "alert", title: "Alert title", text: "Alert text.", icon: "lock" },
  { t: "checklist", title: "Checklist title", items: [[true, "Item done"], [false, "Item to do", "With a note"]] },
  { t: "p", text: "A plain paragraph." },
];
const words = (x) => (Array.isArray(x) ? x.flatMap(words) : x && typeof x === "object" ? Object.values(x).flatMap(words) : typeof x === "string" ? [x] : []);

test("every tone renders its band, chip and colors", () => {
  for (const [tone, t] of Object.entries(TONES)) {
    const r = renderLayout(DEF, { tone, icon: "info", label: `${tone} label`, subject: "S", headline: `Headline ${tone}`, summary: { text: "Summary." } }, D, true);
    assert.match(r.html, new RegExp(`class="t${tone}band epad" bgcolor="${t.bg}"`), tone);
    assert.match(r.html, new RegExp(`${tone} label</span>`), tone);
    assert.match(r.html, new RegExp(t.fg), tone);
    assert.match(r.text, new RegExp(`${tone} label`), tone);
  }
  assert.deepEqual(Object.keys(TONES).sort(), ["brand", "good", "heads", "info", "urgent"]);
});

test("every part renders in the HTML and the same facts in the plain text", () => {
  assert.deepEqual(PARTS.map((p) => p.t).sort(), [...BLOCK_TYPES].sort());
  for (const p of PARTS) {
    const r = renderLayout(DEF, { tone: "info", icon: "info", label: "L", subject: "S", headline: "H", blocks: [p] }, D, true);
    for (const w of words(p).filter((x) => !["done", "now", "later", "good"].includes(x) && !ICONS.includes(x) && !BLOCK_TYPES.includes(x))) {
      assert.ok(r.html.includes(w.replace(/&/g, "&amp;")), `${p.t} html lacks ${w}`);
      assert.ok(r.text.includes(w), `${p.t} text lacks ${w}`);
    }
  }
  assert.throws(() => renderLayout(DEF, { tone: "info", subject: "S", headline: "H", blocks: [{ t: "video" }] }, D, true), /UNKNOWN_BLOCK:video/);
});

test("one button and at most two quiet links", () => {
  const r = renderLayout(DEF, { tone: "info", subject: "S", headline: "H", button: ["Go", "https://app.example.com/a"], secondary: [["One", "https://app.example.com/1"], ["Two", "https://app.example.com/2"], ["Three", "https://app.example.com/3"]] }, D, true);
  assert.equal((r.html.match(/class="ebtn"/g) ?? []).length, 1);
  assert.match(r.html, /Two<\/a>/);
  assert.doesNotMatch(r.html + r.text, /Three/);
});

test("strict mode: a missing fact holds the email (Must emails included)", () => {
  assert.throws(() => renderEmail("M2", { business: "B", role: "owner", cause: "x" }, { strict: true }), /MISSING_FIELD:M2:since/);
  assert.throws(() => renderEmail("M25", { business: "B", role: "owner", setting: "Fallback number", before: "…12", after: "…34", changedBy: "Zella Voice" }, { strict: true }), /MISSING_FIELD:M25:time/);
  assert.throws(() => renderEmail("P4", { business: "B", location: "Uptown", phone: "(555) 555 0142", firstCall: "x", hours: "y" }, { strict: true }), /MISSING_FIELD:P4:role/,
    "the footer's role is a fact too: never a guessed role");
  const ok = renderEmail("M3", { business: "B", role: "admin", time: "Dec 2, 2026 at 1:05 PM, Chicago time", since: "Dec 2, 2026 at 11:40 AM, Chicago time" }, { strict: true });
  assert.match(ok.text, /an admin of B/);
});

test("N1 carries no customer details at all (COM-5, PRV-3)", () => {
  const leak = { business: "Maple Street Dental", role: "owner", title: "New text from Taylor Brooks", body: "Taylor Brooks: Can I move Friday? The pain is worse.",
    kind: "customer_reply", severity: "warning", appUrl: "https://app.example.com", pagePath: "/messages" };
  const r = renderEmail("N1", leak, { strict: true });
  for (const t of [r.subject, r.preheader, r.html, r.text]) assert.doesNotMatch(t, /Taylor|Brooks|pain|Friday/);
  assert.equal(r.subject, "A new message is waiting for you");
  for (const kind of ["emergency_call", "daily_summary", "something_new", ""]) for (const severity of ["urgent", "warning", "info"]) {
    const w = noticeWords(kind, severity);
    assert.ok(TONES[w.tone] && w.subject && !/\{|undefined/.test(w.subject), `${kind}/${severity}`);
  }
  assert.equal(noticeWords("constructor", "info").subject, "You have a new notification");
});

test("dark mode classes, color scheme metas, the white logo and the Outlook wrapper", () => {
  const r = renderEmail("P4");
  assert.match(r.html, /<meta name="color-scheme" content="light dark"><meta name="supported-color-schemes" content="light dark">/);
  assert.match(r.html, /@media \(prefers-color-scheme:dark\)\{\.ebg\{background:#171513 !important\}/);
  assert.match(r.html, /\[data-ogsc\] \.et\{color:#F3EEE8 !important\}/);
  assert.match(r.html, /\.zvl\{display:none !important\}\.zvd\{display:block !important\}/);
  assert.match(r.html, /\.tgoodband\{background:#14301F !important;background-image:linear-gradient/);
  assert.match(r.html, /<!--\[if mso\]><table role="presentation" width="600" align="center"/);
  assert.match(r.html, /@media \(max-width:600px\)\{\.epad\{/);
  assert.match(r.html, /class="ebg"/);
});

test("logos: the official Zella Voice logo from the app's domain, and the business's own mark", () => {
  const r = renderEmail("C3");
  assert.match(r.html, new RegExp(`<img class="zvl" src="https://app\\.example\\.com${BRAND_LOGO.light}" width="140" height="29" alt="Zella Voice"`));
  assert.match(r.html, new RegExp(`<img class="zvd" src="https://app\\.example\\.com${BRAND_LOGO.dark}" width="140" height="29" alt="Zella Voice"`));
  assert.match(r.html, />HH<\/span>/, "no uploaded logo: the initials tile");
  const withLogo = renderEmail("C3", { businessLogoUrl: "https://app.example.com/brand-assets/abc/logo-v1.png" });
  assert.match(withLogo.html, /<img src="https:\/\/app\.example\.com\/brand-assets\/abc\/logo-v1\.png" width="36" height="36" alt=""/);
  const noApp = renderEmail("C3", { appUrl: "http://insecure.example.com", businessLogoUrl: "http://x.example.com/l.png" });
  assert.doesNotMatch(noApp.html, /<img/, "only https images; without the app's address the logo is the words Zella Voice");
  assert.match(noApp.html, />Zella&nbsp;Voice<\/span>/);
});

test("the footer names the reader's real role and who it was sent to", () => {
  for (const [role, words] of [["owner", "the owner of"], ["admin", "an admin of"], ["manager", "a manager of"], ["staff", "a staff member of"], ["viewer", "a viewer of"]]) {
    const r = renderEmail("C4", { role, recipientName: "Pat Doe" });
    assert.match(r.text, new RegExp(`Sent to Pat Doe, ${words} Harbor Hair Studio\\.`), role);
    assert.doesNotMatch(r.text, /a member of the team/);
  }
  assert.match(renderEmail("M27", { role: "invited", recipientName: undefined, recipientEmail: "new@example.com" }).text, /Sent to new@example\.com, invited to Harbor Hair Studio\./);
});

test("every catalogue entry: under 100 KB, American dates, no attachment claims, Zella Voice never split, its icons exist", () => {
  const months = "Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec";
  for (const e of EMAILS) {
    const r = renderEmail(e.code);
    assert.ok(Buffer.byteLength(r.html) < 100 * 1024, `${e.code} is ${Buffer.byteLength(r.html)} bytes`);
    assert.doesNotMatch(r.text + r.subject, new RegExp(`\\b\\d{1,2} (${months}) \\d{4}`), `${e.code}: British date order`);
    assert.doesNotMatch(r.html + r.text, /attach/i, `${e.code}: emails link documents, never attach them (MA4)`);
    assert.doesNotMatch(r.html.replace(/alt="Zella Voice"/g, ""), /Zella Voice/, `${e.code}: "Zella Voice" can split across lines`);
    assert.doesNotMatch(r.html + r.text + r.subject, /\bZella(?![\s ]|&nbsp;)|Zella AI/, `${e.code}: the brand in full`);
    for (const m of r.html.matchAll(/\/brand\/email\/([a-z]+)-([a-z]+)\.png/g)) {
      assert.ok(existsSync(new URL(`../public/brand/email/${m[1]}-${m[2]}.png`, import.meta.url)), `${e.code}: icon ${m[1]}-${m[2]}`);
    }
  }
});

test("usage alerts at 80% and 100% for minutes, texts and emails (BIL-5), and the 105% stop", () => {
  for (const c of ["F1", "F2", "U1", "U2", "U3", "U4", "M21"]) assert.ok(shared.emailByCode(c), c);
  assert.match(renderEmail("U1").subject, /80%/);
  assert.match(renderEmail("U4").subject, /emails are used up/);
  assert.equal(shared.emailByCode("U2").mandatory, true);
  assert.equal(shared.emailByCode("U1").mandatory, false);
});

test("a completed change reads before and now; a scheduled change reads now and after", () => {
  for (const c of ["P5", "P6", "P9", "P10", "P14", "M5", "M24"]) {
    const r = renderEmail(c);
    assert.match(r.text, /What changed\n\* [^\n]*: was [^\n]*, now /, c);
    assert.doesNotMatch(r.text, /What changed\n\* [^\n]*: now [^\n]*, after /, c);
    assert.match(r.html, />Before</, c);
  }
  assert.match(renderEmail("P5").text, /New bookings: was On, now Off/);
  for (const c of ["B4"]) assert.match(renderEmail(c).text, /: now [^\n]*, after /, c);
});

test("the admin preview renders exactly what the sender renders", () => {
  assert.equal(preview.renderEmail, renderEmail);
  assert.equal(preview.EMAILS, EMAILS);
  for (const e of EMAILS) assert.equal(preview.renderEmail(e.code).html, renderEmail(e.code).html);
});

test("a snapshot per catalogue entry, rendered with the sample data", () => {
  const file = new URL("./snapshots/businessEmails.snap.json", import.meta.url);
  const now = Object.fromEntries(EMAILS.map((e) => {
    const r = renderEmail(e.code);
    return [e.code, { subject: r.subject, preheader: r.preheader, text: r.text, html: createHash("sha256").update(r.html).digest("hex") }];
  }));
  // the committed baseline is required: only an explicit update writes it (a missing file never passes against itself)
  if (process.env.UPDATE_SNAPSHOTS === "1") writeFileSync(file, JSON.stringify(now, null, 1) + "\n");
  else assert.ok(existsSync(file), `missing snapshot ${fileURLToPath(file)}: run with UPDATE_SNAPSHOTS=1 and review the diff`);
  const saved = JSON.parse(readFileSync(file, "utf8"));
  assert.deepEqual(Object.keys(saved).sort(), Object.keys(now).sort(), "the catalogue's codes changed: run with UPDATE_SNAPSHOTS=1 and review the diff");
  for (const code of Object.keys(now)) assert.deepEqual(now[code], saved[code], `${code} changed: run with UPDATE_SNAPSHOTS=1 and review the diff`);
});

test("the footer's legal line: the legal name always, the postal address only once it is set (AA30)", () => {
  const r = renderEmail("C4");
  assert.match(r.html, /Zella&nbsp;Voice LLC\./);
  assert.match(r.text, /Zella\u00A0Voice LLC\.$/m);
  assert.doesNotMatch(r.html + r.text, /\[legal|legal address\]/i);
  const withAddress = renderEmail("C4", { legalAddress: "1 Example Street, Chicago, IL 60606" });
  assert.match(withAddress.text, /Zella\u00A0Voice LLC, 1 Example Street, Chicago, IL 60606\./);
});

test("M18 says what is deleted and that it is final, and keeps nothing but the audit record", () => {
  const r = renderEmail("M18", { business: "B", role: "owner", date: "Jan 21, 2027 at 9:00 AM, Chicago time", recipientEmail: "o@example.com" }, { strict: true });
  assert.equal(r.subject, "B's data is being deleted");
  assert.match(r.text, /This is final/);
  assert.match(r.text, /Only the audit record/);
});

// CodeAnt nitpick on #269 (D-92): the V6 preview shows the one-time download page link the owner gets, not Data
// management
test("V6's sample links to the export download page", () => {
  const r = renderEmail("V6");
  assert.match(r.text, /Download your export: https:\/\/app\.example\.com\/export#j=[0-9a-f-]{36}&t=sample/);
  assert.doesNotMatch(r.text, /settings\/security\/data/);
  // D-368: the email says how long its link works, and what to do after
  assert.match(r.text, /The link works for up to 24 hours, only for this export\. After that, sign in to Zella\u00a0Voice and ask for a new export\./);
  assert.doesNotMatch(r.html + r.text, /7 days/);
});
