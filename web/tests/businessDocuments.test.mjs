// Our own documents (supabase/functions/_shared/businessDocuments.js, owner decision MA4): one printable US Letter page
// per receipt and confirmation, amounts shown from stored cents and never worked out again, the official logo from the
// app's own domain, no customer data, values escaped, and the app's page uses the same renderer.
//   cd web && node --test tests/businessDocuments.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { DOCUMENT_KINDS, renderDocument, usd } from "../supabase/functions/_shared/businessDocuments.js";
import * as viaApp from "../src/emails/businessDocuments.js";

const business = { name: "Harbor Hair Studio", legalName: "Harbor Hair Studio LLC", address: "120 N Wells Street, Chicago, IL 60606" };
const DOCS = {
  receipt: { kind: "receipt", ref: "RC 2026 0207", business, linkExpires: "Dec 29, 2026 at 6:14 AM, Chicago time",
    facts: { item: "Minutes pack", detail: "For use this month on the Apex plan", quantity: "250 minutes", unitCents: 8900, amountCents: 8900, taxCents: 0, totalCents: 8900,
      date: "Dec 22, 2026 at 6:14 AM, Chicago time", card: "Visa ending 4242", paymentRef: "PR 7F3K 21" } },
  plan_change: { kind: "plan_change", ref: "PC 2026 0158", business,
    facts: { what: "Extra location: Bayview", plan: "Apex", monthlyCents: 3900, monthlyBeforeCents: 109400, monthlyAfterCents: 113300, chargedCents: 2768, invoice: "ZV 2026 0158",
      periodText: "Dec 10, 2026 to Dec 31, 2026", effective: "Dec 10, 2026 at 8:00 AM, Chicago time", confirmed: "Dec 10, 2026 at 7:58 AM, Chicago time", confirmedBy: "Morgan Hale, owner" } },
  location_change: { kind: "location_change", ref: "LC 2026 0031", business,
    facts: { location: "Westside", change: "closed", effective: "Dec 31, 2026 at 11:59 PM, Chicago time", requestedBy: "Morgan Hale, owner", phone: "(312) 555 0177", holdUntil: "Jan 30, 2027", chargedCents: 0 } },
};

test("each kind renders one US Letter page with its reference, the business and the official logo", () => {
  assert.deepEqual(Object.keys(DOCUMENT_KINDS).sort(), Object.keys(DOCS).sort());
  for (const [kind, doc] of Object.entries(DOCS)) {
    const html = renderDocument(doc, { appUrl: "https://app.example.com" });
    assert.match(html, /@page \{ size: letter; margin/, kind);
    assert.match(html, /@media print/, kind);
    assert.match(html, new RegExp(doc.ref), kind);
    assert.match(html, new RegExp(DOCUMENT_KINDS[kind]), kind);
    assert.match(html, /<img src="https:\/\/app\.example\.com\/brand\/zella-voice-logo-transparent\.png" width="196" height="40" alt="Zella Voice">/, kind);
    assert.match(html, /Harbor Hair Studio/, kind);
    assert.match(html, /Page 1 of 1/, kind);
    assert.doesNotMatch(html, /<script|attach/i, kind);
    assert.doesNotMatch(html.replace(/alt="Zella Voice"/g, ""), /Zella Voice/, `${kind}: "Zella Voice" never splits`);
  }
  assert.throws(() => renderDocument({ kind: "invoice", facts: {} }), /UNKNOWN_DOCUMENT/);
});

test("amounts come from stored cents: shown in dollars, never summed or worked out here", () => {
  assert.equal(usd(2768), "$27.68"); assert.equal(usd(113300), "$1,133.00"); assert.equal(usd(0), "$0.00"); assert.equal(usd(-500), "-$5.00");
  assert.throws(() => usd(27.68), /NOT_CENTS/); assert.throws(() => usd("2768"), /NOT_CENTS/);
  const plan = renderDocument(DOCS.plan_change);
  for (const s of ["$27.68", "$39.00", "$1,094.00", "$1,133.00", "Dec 10, 2026 to Dec 31, 2026"]) assert.ok(plan.includes(s), s);
  // a stored total that differs from the line is shown as stored: the page never adds up amounts itself
  const odd = renderDocument({ ...DOCS.receipt, facts: { ...DOCS.receipt.facts, amountCents: 8900, taxCents: 712, totalCents: 9612 } });
  assert.match(odd, /Total paid \(USD\)<\/span><span>\$96\.12/);
  // an amount that isn't whole cents is not shown at all
  const bad = renderDocument({ ...DOCS.plan_change, facts: { ...DOCS.plan_change.facts, chargedCents: 27.68 } });
  assert.doesNotMatch(bad, /Charged now/);
  assert.match(renderDocument(DOCS.location_change), /Charged by this change \(USD\)<\/span><span>\$0\.00/);
});

test("dates are the stored words on the business's clock; no customer data; values are escaped", () => {
  const r = renderDocument(DOCS.receipt);
  assert.match(r, /Dec 22, 2026 at 6:14 AM, Chicago time/);
  assert.match(r, /This link works until Dec 29, 2026 at 6:14 AM, Chicago time/);
  const x = renderDocument({ ...DOCS.location_change, facts: { ...DOCS.location_change.facts, location: "<b>West</b>" }, business: { name: "A & B" } });
  assert.match(x, /&lt;b&gt;West&lt;\/b&gt;/); assert.match(x, /A &amp; B/);
  const noApp = renderDocument(DOCS.receipt, { appUrl: "http://insecure.example.com" });
  assert.doesNotMatch(noApp, /<img src="http/);
  assert.match(noApp, /Zella&nbsp;Voice<\/span>/);
});

test("a closed location lists each held number with its own date, one line per number", () => {
  const holds = [{ phone: "(312) 555 0101", holdUntil: "Jan 10, 2027" }, { phone: "(312) 555 0177", holdUntil: "Jan 30, 2027" }];
  const html = renderDocument({ ...DOCS.location_change, facts: { ...DOCS.location_change.facts, phone: holds[0].phone, holdUntil: holds[0].holdUntil, holds } });
  for (const h of holds) assert.match(html, new RegExp(`<tr><td>${h.phone.replace(/[()]/g, "\\$&")}<small>Held at no charge</small></td><td>Released ${h.holdUntil} unless you keep it</td>`));
  assert.match(html, /2 numbers held until the dates below/);
  // a document made before the list existed still shows its one number
  assert.match(renderDocument(DOCS.location_change), /<tr><td>\(312\) 555 0177<small>Held at no charge<\/small><\/td><td>Released Jan 30, 2027 unless you keep it<\/td>/);
});

test("the legal name always, the postal address once set (AA30)", () => {
  assert.match(renderDocument(DOCS.receipt), /<div>Zella&nbsp;Voice LLC<\/div>/);
  assert.match(renderDocument(DOCS.receipt, { legalAddress: "1 Example Street" }), /<div>Zella&nbsp;Voice LLC, 1 Example Street<\/div>/);
});

test("the app's document page renders the same file", () => {
  assert.equal(viaApp.renderDocument, renderDocument);
});

test("a receipt without a stored total shows no total paid: the subtotal is never shown as the total (review of #188)", () => {
  const html = renderDocument({ ...DOCS.receipt, facts: { ...DOCS.receipt.facts, amountCents: 8900, totalCents: undefined } });
  assert.match(html, /Subtotal<\/span><span>\$89\.00/);
  assert.doesNotMatch(html, /Total paid/);
  const bad = renderDocument({ ...DOCS.receipt, facts: { ...DOCS.receipt.facts, amountCents: 8900, totalCents: "89" } });
  assert.doesNotMatch(bad, /Total paid/);
});
