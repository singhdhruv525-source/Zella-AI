// Emails to businesses (src/emails/businessEmails.js): every code renders, every billing email in
// docs/BILLING_EMAILS.md exists, the wording follows the writing rules, values are escaped, links are https only, and
// the colours still match web/src/styles/tokens.css.
//   cd web && node --test tests/businessEmails.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { EMAILS, EMAIL_COLORS, GROUPS, renderEmail } from "../src/emails/businessEmails.js";

test("codes are unique and every email has a known group", () => {
  assert.equal(new Set(EMAILS.map((e) => e.code)).size, EMAILS.length);
  const groups = new Set(GROUPS.map(([k]) => k));
  for (const e of EMAILS) assert.ok(groups.has(e.group), e.code);
});

test("every billing email in docs/BILLING_EMAILS.md is in the catalogue", () => {
  const doc = readFileSync(new URL("../../docs/BILLING_EMAILS.md", import.meta.url), "utf8");
  const codes = [...doc.matchAll(/^\| ([A-I][0-9]) \|/gm)].map((m) => m[1]);
  assert.ok(codes.length >= 59, `found ${codes.length}`);
  const ours = new Set(EMAILS.map((e) => e.code));
  for (const c of codes) assert.ok(ours.has(c), `missing ${c}`);
});

test("every email renders with no gaps, no dashes, no emoji", () => {
  for (const e of EMAILS) {
    const r = renderEmail(e.code);
    assert.ok(r.subject && r.subject.length <= 120, `${e.code} subject`);
    assert.doesNotMatch(r.html + r.text, /undefined|NaN|\[object /, e.code);
    for (const t of [r.subject, r.preheader, r.text]) {
      assert.doesNotMatch(t, /[–—]/, `${e.code} long dash: ${t}`);
      assert.doesNotMatch(t.replace(/https:\/\/\S+/g, "").replace(/\S+@\S+/g, ""), /[A-Za-z]-[A-Za-z]/, `${e.code} hyphen: ${t}`);
      assert.doesNotMatch(t, /\p{Extended_Pictographic}/u, `${e.code} emoji`);
    }
    assert.match(r.html, /Zella&nbsp;Voice/);
    assert.match(r.text, e.mandatory ? /always sent/ : /turn this email off/);
  }
});

test("values are escaped and links must be https", () => {
  const r = renderEmail("S1", { business: '<script>alert(1)</script>"', owner: "A & B", appUrl: "javascript:alert(1)//" });
  assert.doesNotMatch(r.html, /<script>/);
  assert.match(r.html, /&lt;script&gt;/);
  assert.match(r.html, /A &amp; B/);
  assert.doesNotMatch(r.html, /href="javascript:/);
  assert.throws(() => renderEmail("Z9"), /UNKNOWN_EMAIL/);
});

// The emails are their own templates (owner, 13 Dec 2026: the sign-in and customer pages moved to the Zella Voice
// palette, the emails were not touched). They keep the standard palette tokens.css had until then, pinned here value
// by value so they still can't drift; moving them to the Zella Voice palette is its own change.
const STANDARD = { "bg": "#F7F4EF", "card": "#FFFFFF", "subtle": "#F3EEE7", "primary": "#70452F", "primary-soft": "#F1E7DE", "text": "#252321", "text-2": "#4A4540", "text-faint": "#6C6660", "border": "#E9E2D9", "success": "#1F7A45", "success-bg": "#DDF4E5", "info": "#2F5F96", "info-bg": "#E3EEFA", "warning": "#8A5A00", "warning-bg": "#FFF0D5", "danger": "#B3362B", "danger-bg": "#FCE6E3" };
test("email colours keep the standard palette, value by value", () => {
  const map = { bg: "bg", card: "card", subtle: "subtle", primary: "primary", primarySoft: "primary-soft", text: "text", text2: "text-2",
    faint: "text-faint", border: "border", success: "success", successBg: "success-bg", info: "info", infoBg: "info-bg",
    warning: "warning", warningBg: "warning-bg", danger: "danger", dangerBg: "danger-bg" };
  for (const [k, n] of Object.entries(map)) assert.equal(EMAIL_COLORS[k].toUpperCase(), STANDARD[n], `${k} vs the standard --zella-${n}`);
});

test("facts come from the data passed in, in the HTML and the plain text", () => {
  const r = renderEmail("C7", { invoice: "ZV 9", credit: "$5.00", newTotal: "$95.00" });
  for (const t of [r.html, r.text]) { assert.match(t, /\$95\.00/); assert.match(t, /\$5\.00/); assert.doesNotMatch(t, /\$150\.80/); }
  const e6 = renderEmail("E6", { newInterval: "Monthly", intervalAmount: "$149.00", unusedCredit: "$10.00", nextRenewal: "1 Jan 2027" });
  assert.match(e6.subject, /billed monthly/);
  for (const t of [e6.html, e6.text]) assert.match(t, /\$10\.00/);
  const i2 = renderEmail("I2", { month: "March", invoiced: "$1.00", paid: "$1.00", credits: "$0.50", balance: "$0.50" });
  assert.match(i2.subject, /March/);
  assert.match(i2.text, /Credits: \$0\.50/);
  assert.match(renderEmail("V5", { answerBy: "2 Feb 2027" }).text, /Answer by: 2 Feb 2027/);
  assert.match(renderEmail("F7", { paygMinutes: 7, paygAmount: "$2.45" }).text, /Minutes: 7[\s\S]*Amount: \$2\.45/);
});

test("emails about a change say which way it went", () => {
  const pairs = [["K2", "mfaOn", /turned on/, /turned off/], ["H1", "autoPayOn", /switched on/, /switched off/],
    ["H6", "billingAccessGranted", /can now see/, /can no longer see/], ["E9", "accountPaused", /paused/, /restored|active again/],
    ["G6", "disputeWon", /in our favor/, /in your favor/]];
  for (const [code, flag, yes, no] of pairs) {
    const a = renderEmail(code, { [flag]: true }), b = renderEmail(code, { [flag]: false });
    assert.match(a.subject + a.text, yes, `${code} true`);
    assert.match(b.subject + b.text, no, `${code} false`);
    assert.doesNotMatch(b.subject + b.text, yes, `${code} false says the opposite`);
  }
});

test("strict mode (the sender): a missing fact stops the email instead of using a sample value", () => {
  assert.throws(() => renderEmail("C3", { business: "B", role: "owner" }, { strict: true }), /MISSING_FIELD:C3:/);
  const n = renderEmail("N1", { business: "Glow Studio", role: "admin", title: "A task is late", severity: "warning" }, { strict: true });
  // N1 never carries the notification's own title or text (COM-5, PRV-3): a neutral subject from its kind or severity
  assert.equal(n.subject, "Something needs a look");
  assert.doesNotMatch(n.html + n.text, /A task is late|Harbor Hair Studio|support@example\.com/);
  assert.doesNotMatch(n.html, /<a href="https/, "no button without the app's address");
  assert.match(n.text, /an admin of Glow Studio/);
  assert.match(n.text, /Questions\? Reply to this email\./);
  const u = renderEmail("N1", { business: "B", role: "owner", title: "Emergency", severity: "urgent", mandatory: true, appUrl: "https://app.example.com", pagePath: "/calls" }, { strict: true });
  assert.equal(u.mandatory, true);
  assert.match(u.html, /https:\/\/app\.example\.com\/calls/);
});

test("N2: an emergency email says when, on the business's clock, links to the call, is always sent, and carries no caller details", () => {
  const d = { business: "Glow Studio", role: "admin", reportedAt: "Dec 4, 2026 at 8:05 AM, Chicago time",
    callPath: "/app/calls?business=b1&call=c1", appUrl: "https://app.example.com", title: "Emergency call", body: "Taylor Brooks: water through the ceiling" };
  const r = renderEmail("N2", d, { strict: true });
  assert.equal(r.subject, "Emergency reported on a call");
  assert.equal(r.mandatory, true);
  assert.match(r.text, /Emergency reported on a call at Dec 4, 2026 at 8:05 AM, Chicago time\. Open the CRM to see it\./);
  assert.match(r.html, /href="https:\/\/app\.example\.com\/app\/calls\?business=b1&amp;call=c1"/);
  assert.match(r.text, /Open the call/);
  assert.doesNotMatch(r.html + r.text, /Taylor|ceiling|Emergency call:/);
  assert.match(r.text, /always sent/);
  // strict: no time, no email (never a made up value, COM-9)
  const { reportedAt: _drop, ...noTime } = d;
  assert.throws(() => renderEmail("N2", noTime, { strict: true }), /MISSING_FIELD:N2:reportedAt/);
});

test("C1 and B1 say what happens with auto-debit off; F3 shows the business-local purchase date", () => {
  // owner decision, 4 Dec 2026: the detailed wording stays ("we will charge your Visa ending 4242 ... on <date>",
  // billingEmails_test.ts); with auto-debit off (send_invoice) no email promises a card charge
  const off = { business: "Glow Studio", role: "owner", hasCard: true, card: "4242", cardBrand: "Visa", autoPayOn: false, amount: "$149.00" };
  for (const [code, f] of [["A2", { trialEnd: "Dec 31, 2026" }], ["A3", { trialEnd: "Dec 31, 2026" }], ["B1", { renewDate: "Dec 31, 2026", plan: "Nova" }],
    ["C1", { invoice: "ZV 1", total: "$149.00", date: "Dec 1, 2026", period: "Dec 1 to Dec 31, 2026", lines: [["Plan", "$149.00"]] }]]) {
    const m = renderEmail(code, { ...off, ...f }, { strict: true });
    for (const t of [m.html, m.text]) assert.doesNotMatch(t, /will charge|We'll charge/, `${code} with auto-debit off`);
  }
  // a pack granted at 03:00 UTC on Jan 1 was bought on Dec 31 in Los Angeles: the date the database wrote is shown
  const f3 = renderEmail("F3", { business: "Glow Studio", role: "owner", packQuantity: "100", packUnit: "minutes", packPrice: "$29.00", hasCard: true, card: "4242", cardBrand: "Visa", addedBy: "you", date: "Dec 31, 2026" }, { strict: true });
  assert.match(f3.text, /Dec 31, 2026/);
});

// CodeAnt on #699: a retired email (D5, D-63) is never shown as "Always sent": it has its own type, and every other
// email keeps "Always sent" or "Can be switched off"
test("a retired email has its own type, never Always sent", async () => {
  const { emailType } = await import("../src/emails/businessEmails.js");
  const d5 = EMAILS.find((e) => e.code === "D5");
  assert.equal(d5.retired, true);
  assert.equal(emailType(d5), "Retired, never sent");
  assert.equal(emailType(EMAILS.find((e) => e.code === "D1")), "Always sent");
  assert.deepEqual(EMAILS.filter((e) => e.retired).map((e) => e.code), ["D5"]);
  const opt = EMAILS.find((e) => !e.mandatory && !e.retired);
  if (opt) assert.equal(emailType(opt), "Can be switched off");
});
