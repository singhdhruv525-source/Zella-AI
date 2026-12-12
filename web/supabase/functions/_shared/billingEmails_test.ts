// deno test --no-lock web/supabase/functions/_shared/billingEmails_test.ts   (no network: the database is stubbed)
import { assert, assertEquals } from "jsr:@std/assert@1";
import { queueBillingEmails } from "./billingEmails.ts";
import * as catalogue from "./businessEmails.js";

function stub(intents: unknown[]) {
  const calls: { fn: string; args: Record<string, unknown> }[] = [];
  const rpc = (fn: string, args: Record<string, unknown>) => {
    calls.push({ fn, args });
    if (fn === "zella_billing_email_claim") return Promise.resolve(intents);
    return Promise.resolve("ok");
  };
  return { rpc, calls };
}
const owner = { user_id: "u1", email: "owner@example.test", owner: "Jordan" };

Deno.test("a notice with every fact is rendered once per owner into the platform outbox, keyed on the business object", async () => {
  const s = stub([{ id: "i1", business_id: "b1", code: "D5", dedupe_key: "email:D5:sub1:20261116", data: { appUrl: "https://app.example.test", hasFallback: true, fallbackPhone: "+15550100000", business: "Glow" }, recipients: [owner, { ...owner, user_id: "u2", email: "two@example.test" }] }]);
  assertEquals(await queueBillingEmails(s.rpc), { queued: 1 });
  const q = s.calls.filter((c) => c.fn === "zella_queue_platform_email");
  assertEquals(q.map((c) => c.args.p_dedupe_key), ["email:D5:sub1:20261116:u1", "email:D5:sub1:20261116:u2"]);
  assert(String(q[0].args.p_subject).includes("paused"));
  assertEquals(q[0].args.p_mandatory, true);
  // a billing intent names no role: the sender adds "owner" (its readers are the business's active owners), which the
  // catalogue's strict render needs (MISSING_FIELD:role otherwise); tests/datetime's F3 render check relies on this
  assert(String(q[0].args.p_text).includes("Sent to owner@example.test, the owner of Glow."));
  assertEquals(s.calls.at(-1)!.args, { p_id: "i1", p_status: "queued", p_error: null });
});

Deno.test("a missing fact holds the email instead of inventing a value; no owner holds it too", async () => {
  const s = stub([
    { id: "i2", business_id: "b1", code: "C3", dedupe_key: "email:C3:in1:1", data: { appUrl: "https://app.example.test", invoice: "ZV-1", total: "$299.00", date: "16 Nov 2026" }, recipients: [owner] },
    { id: "i3", business_id: "b1", code: "D5", dedupe_key: "email:D5:s:1", data: { fallbackPhone: "+1555" }, recipients: [] },
  ]);
  assertEquals(await queueBillingEmails(s.rpc), { held: 2 });
  assertEquals(s.calls.filter((c) => c.fn === "zella_queue_platform_email").length, 0);
  const done = s.calls.filter((c) => c.fn === "zella_billing_email_done").map((c) => [c.args.p_status, c.args.p_error]);
  // the database always says whether a card is known (hasCard); an intent without that fact is held, never sent with a guess
  assertEquals(done, [["held", "MISSING_FIELD:C3:hasCard"], ["held", "NO_RECIPIENT"]]);
});

// ---- the one intent queue (sql/zella_email_intents_one_queue.sql): named people, their role, the catalogue's own
// mandatory flag; billing intents keep mandatory true
Deno.test("a location intent is rendered for each named person with their role, keyed per person", async () => {
  const s = stub([{ id: "i4", business_id: "b1", code: "P3", dedupe_key: "email:P3:r1", mandatory: null,
    data: { appUrl: "https://app.example.test", business: "Glow", location: "Uptown" },
    recipients: [{ key: "u1", user_id: "u1", email: "owner@example.test", role: "owner" }, { key: "s1", user_id: null, email: "sam@example.test", role: "staff" }] }]);
  assertEquals(await queueBillingEmails(s.rpc), { queued: 1 });
  const q = s.calls.filter((c) => c.fn === "zella_queue_platform_email");
  assertEquals(q.map((c) => [c.args.p_dedupe_key, c.args.p_user]), [["email:P3:r1:u1", "u1"], ["email:P3:r1:s1", null]]);
  // the footer names each reader and their real role (never "a member of the team")
  assert(String(q[0].args.p_text).includes("Sent to owner@example.test, the owner of Glow."));
  assert(String(q[1].args.p_text).includes("Sent to sam@example.test, a staff member of Glow."));
});

// ---- billing email fixes (sql/zella_billing_email_fixes.sql): no card, no fallback, the bank's reason, the owner's choice
const base = { appUrl: "https://app.example.test", business: "Glow", role: "owner", plan: "Apex", hasFallback: true, fallbackPhone: "(555) 010 3000" };
const render = (code: string, data: Record<string, unknown>) => (catalogue.renderEmail as unknown as (c: string, d: Record<string, unknown>, o: { strict: boolean }) => { subject: string; text: string })(code, { ...base, ...data }, { strict: true });

Deno.test("with no card on file the billing emails say so in their own words, never a made up card", () => {
  for (const [code, f] of [["A2", { amount: "$299.00", trialEnd: "Feb 1, 2027" }], ["A3", { amount: "$299.00", trialEnd: "Feb 1, 2027" }],
    ["B1", { amount: "$299.00", renewDate: "Feb 1, 2027" }], ["C1", { invoice: "ZV 1", total: "$299.00", date: "Jan 1, 2027", period: "Jan 1 to Jan 31, 2027", lines: [] }],
    ["C3", { invoice: "ZV 1", total: "$299.00", date: "Jan 1, 2027" }], ["D6", { total: "$299.00" }]] as const) {
    const m = render(code, { hasCard: false, ...f });
    assert(!/ending/.test(m.text), `${code}: ${m.text}`);
  }
  const withCard = render("C3", { hasCard: true, card: "4242", cardBrand: "Visa", invoice: "ZV 1", total: "$299.00", date: "Jan 1, 2027" });
  assert(withCard.text.includes("Card: Visa ending 4242"));
});

Deno.test("with no card known, A3 and B1 ask for a card instead of promising a charge (BILLING_EMAILS A3, B1)", () => {
  for (const [code, f] of [["A3", { amount: "$299.00", trialEnd: "Feb 1, 2027" }], ["B1", { amount: "$299.00", renewDate: "Feb 1, 2027" }]] as const) {
    const m = render(code, { hasCard: false, ...f });
    assert(/Add a card/.test(m.text), `${code} asks for a card: ${m.text}`);
    assert(!/we will charge|Nothing to do|saved card|card you saved/i.test(m.text), `${code} promises no charge: ${m.text}`);
    const card = render(code, { hasCard: true, card: "4242", cardBrand: "Visa", ...f });
    assert(/we will charge your Visa ending 4242/.test(card.text), `${code} with a card: ${card.text}`);
  }
  // auto-debit off keeps the invoice wording
  assert(/we will email your invoice/.test(render("B1", { hasCard: false, autoPayOn: false, amount: "$299.00", renewDate: "Feb 1, 2027" }).text));
});

Deno.test("automatic payment off with a card on file: C1, B1, A3 and A2 never promise a card charge (D-136, G-05)", () => {
  const card = { hasCard: true, card: "4242", cardBrand: "Visa", autoPayOn: false };
  const c1 = render("C1", { ...card, invoice: "ZV 1", total: "$299.00", date: "Jan 1, 2027", period: "Jan 1 to Jan 31, 2027", lines: [] }).text;
  assert(/You can pay it in Zella\sVoice/.test(c1) && !/Automatic payment is on|We'll charge/.test(c1), `C1: ${c1}`);
  const b1 = render("B1", { ...card, amount: "$299.00", renewDate: "Feb 1, 2027" }).text;
  assert(/we will email your invoice/.test(b1) && !/we will charge/i.test(b1), `B1: ${b1}`);
  const a3 = render("A3", { ...card, amount: "$299.00", trialEnd: "Feb 1, 2027" }).text;
  assert(/we will email your invoice/.test(a3) && !/we will charge/i.test(a3), `A3: ${a3}`);
  const a2 = render("A2", { ...card, amount: "$299.00", trialEnd: "Feb 1, 2027" }).text;
  assert(/we will email your invoice/.test(a2) && !/we will charge/i.test(a2), `A2: ${a2}`);
});

Deno.test("automatic payment not known (Stripe's update recorded no mode) with a card on file: C1, B1, A3 and A2 use neutral words, never a card charge (CodeAnt on #687)", () => {
  const card = { hasCard: true, card: "4242", cardBrand: "Visa", autoPayUnknown: true };
  const texts = {
    C1: render("C1", { ...card, invoice: "ZV 1", total: "$299.00", date: "Jan 1, 2027", period: "Jan 1 to Jan 31, 2027", lines: [] }).text,
    B1: render("B1", { ...card, amount: "$299.00", renewDate: "Feb 1, 2027" }).text,
    A3: render("A3", { ...card, amount: "$299.00", trialEnd: "Feb 1, 2027" }).text,
    A2: render("A2", { ...card, amount: "$299.00", trialEnd: "Feb 1, 2027" }).text,
  };
  for (const [code, t] of Object.entries(texts)) {
    assert(!/Automatic payment is on|charge your|we will charge|We'll charge|First charge|email your invoice/i.test(t), `${code} promises a way of paying: ${t}`);
    assert(/Settings > Billing/.test(t), `${code} says where to see how it is paid: ${t}`);
  }
});

Deno.test("automatic payment not known: A2, A3 and B1 never say the plan will continue or renew, only when the trial ends or the next billing date is and where to see how it is paid (CodeAnt on #687)", () => {
  const card = { hasCard: true, card: "4242", cardBrand: "Visa", autoPayUnknown: true };
  const texts = {
    A2: render("A2", { ...card, amount: "$299.00", trialEnd: "Feb 1, 2027" }).text,
    A3: render("A3", { ...card, amount: "$299.00", trialEnd: "Feb 1, 2027" }).text,
    B1: render("B1", { ...card, amount: "$299.00", renewDate: "Feb 1, 2027" }).text,
  };
  for (const [code, t] of Object.entries(texts)) {
    const summary = t.split("\n").filter((l) => /Settings > Billing/.test(l) && !/^Change who gets it/.test(l)).join(" ");
    assert(summary.length > 0, `${code}: no summary line: ${t}`);
    assert(!/continues|renews|will renew|keeps? going/i.test(summary), `${code} says the plan will continue: ${summary}`);
    assert(/Feb 1, 2027/.test(summary) && /\$299\.00/.test(summary), `${code} keeps the date and the amount: ${summary}`);
  }
});

Deno.test("automatic payment not known: B1's subject, headline and tiles never promise a renewal (NN-11, tenant review on #687)", () => {
  const f = { amount: "$299.00", renewDate: "Feb 1, 2027", plan: "Apex" };
  const m = render("B1", { ...f, hasCard: true, card: "4242", cardBrand: "Visa", autoPayUnknown: true });
  assert(!/renew/i.test(m.subject), `B1 subject: ${m.subject}`);
  assert(!/renew/i.test(m.text), `B1 text: ${m.text}`);
  assert(/next billing date/i.test(m.subject) && /Feb 1, 2027/.test(m.subject), `B1 subject says the date: ${m.subject}`);
  // a known mode keeps its renewal words
  assert(/renews on Feb 1, 2027/.test(render("B1", { ...f, hasCard: true, card: "4242", cardBrand: "Visa" }).subject));
  assert(/renews on Feb 1, 2027/.test(render("B1", { ...f, hasCard: true, card: "4242", cardBrand: "Visa", autoPayOn: false }).subject));
});

Deno.test("automatic payment not known and no card on file: C1 uses the neutral words too, not the pay-it-yourself fallback (CodeAnt design nitpick on #687)", () => {
  const f = { invoice: "ZV 1", total: "$299.00", date: "Jan 1, 2027", period: "Jan 1 to Jan 31, 2027", lines: [] };
  // the brand is rendered with a no-break space (Zella\u00a0Voice), as the other checks here match it with \s
  const neutral = /You can see how this invoice is paid, or pay it, in Zella\sVoice under Settings > Billing\./;
  for (const d of [{ hasCard: false, autoPayUnknown: true }, { hasCard: true, card: "4242", cardBrand: "Visa", autoPayUnknown: true }]) {
    const t = render("C1", { ...f, ...d }).text;
    assert(neutral.test(t) && !/You can pay it in Zella\sVoice|Automatic payment is on|We'll charge/.test(t), `C1 (card ${d.hasCard}): ${t}`);
  }
  // a mode that is known keeps its own words: off, or no card with no mode reported, is the pay-it-yourself line
  assert(/You can pay it in Zella\sVoice, under Settings > Billing\./.test(render("C1", { ...f, hasCard: false }).text));
  assert(/You can pay it in Zella\sVoice, under Settings > Billing\./.test(render("C1", { ...f, hasCard: true, card: "4242", cardBrand: "Visa", autoPayOn: false }).text));
});

Deno.test("C1 links this invoice's own PDF when Stripe gave one, and offers no PDF link otherwise", () => {
  const f = { hasCard: true, card: "4242", cardBrand: "Visa", invoice: "ZV 1", total: "$299.00", date: "Jan 1, 2027", period: "Jan 1 to Jan 31, 2027", lines: [] };
  assert(render("C1", { ...f, pdfUrl: "https://pay.stripe.com/invoice/x/pdf" }).text.includes("Invoice PDF: https://pay.stripe.com/invoice/x/pdf"));
  assert(!/Invoice PDF/.test(render("C1", f).text.replace("The invoice PDF is Stripe's", "")));
});

Deno.test("the 80% notices say appointment messages continue only from a small reserve, never that they always go out", () => {
  for (const code of ["U1", "U3"]) {
    const m = render(code, { used: 81, included: 100, renewDate: "Feb 1, 2027" });
    assert(/small reserve/.test(m.text) && !/always go out/.test(m.text), `${code}: ${m.text}`);
  }
});

Deno.test("A1 never claims an attachment; D1 gives the bank's reason and a retry date only when there is one", () => {
  const a1 = render("A1", { amount: "$299.00", period: "Jan 1 to Jan 31, 2027" });
  assert(!/attached/.test(a1.text) && /View your receipt/.test(a1.text));
  const d1 = render("D1", { hasCard: false, total: "$299.00", reason: "Your bank didn't say why.", retryDate: "" });
  assert(d1.text.includes("Your bank didn't say why.") && !/try again/.test(d1.text));
  assert(render("D1", { hasCard: false, total: "$299.00", reason: "The card has expired.", retryDate: "Feb 3, 2027" }).text.includes("We will try again on Feb 3, 2027."));
});

Deno.test("D5 and D8 without a fallback number say what callers hear instead of being held", () => {
  for (const code of ["D5", "D8"]) {
    const m = render(code, { hasFallback: false, fallbackPhone: undefined, date: "Feb 1, 2027" });
    assert(m.text.includes("Callers hear a short message"), code);
  }
});

Deno.test("F2 follows the owner's choice at 100%; F3 names texts and emails packs as such", () => {
  const stop = render("F2", { overageMode: "stop", fallbackChoice: "take_message" });
  assert(!/charged at/.test(stop.text) && /nothing extra is charged/.test(stop.text));
  assert(/charged at \$0\.40 a minute/.test(render("F2", { overageMode: "pay_as_you_go", rate: "$0.40", limit: "$300.00" }).text));
  const texts = render("F3", { hasCard: false, packQuantity: "1,000", packUnit: "texts", packPrice: "$34.00", addedBy: "you", date: "Feb 1, 2027" });
  assert(texts.subject === "1,000 texts added" && !/minutes/.test(texts.subject));
  assert(/nothing to pay/i.test(render("F3", { packQuantity: "100", packUnit: "minutes", packPrice: "$0.00", addedBy: "Zella Voice", date: "Feb 1, 2027" }).text));
});

Deno.test("the extra location and number emails render strictly from the database's facts, dates as written there", () => {
  const facts: Record<string, Record<string, unknown>> = {
    E10: { what: "Extra location: Bayside", amountToday: "$26.00", monthly: "$39.00", confirmBy: "Dec 2, 2026 at 8:15 AM, Los Angeles time" },
    E11: { what: "Extra location: Bayside", monthly: "$39.00", newTotal: "$1,138.00", date: "Dec 2, 2026" },
    E12: { what: "Extra location: Bayside", endDate: "Dec 22, 2026" }, E13: { what: "Extra number for Main", date: "Dec 9, 2026" },
    E14: { oldValue: "$299.00 a month", newValue: "$399.00 a month", allowanceBefore: "a", allowanceAfter: "b", priceDate: "Feb 1, 2027" },
    E15: { percent: "15%", date: "Feb 1, 2027" }, D9: { date: "Feb 1, 2027" }, P16: { phone: "(555) 555 0142", location: "Uptown" },
  };
  for (const [code, f] of Object.entries(facts)) {
    const m = render(code, f);
    assert(!/!/.test(m.subject) && /Zella\u00A0Voice/.test(m.text), code);
    for (const v of Object.values(f)) if (typeof v === "string" && v.length > 1) assert(m.text.includes(v), `${code} ${v}`);
  }
  assert(render("E12", facts.E12).text.includes("Nothing is refunded"));
});

Deno.test("A2 with no card known never speaks of a saved card: it asks for one (review of #188)", () => {
  const m = render("A2", { hasCard: false, amount: "$299.00", trialEnd: "Feb 1, 2027" });
  assert(!/card you saved|saved card|we will charge/i.test(m.text), m.text);
  assert(/Add a card/.test(m.text), m.text);
  const card = render("A2", { hasCard: true, card: "4242", cardBrand: "Visa", amount: "$299.00", trialEnd: "Feb 1, 2027" });
  assert(/we will charge your Visa ending 4242 \$299\.00 on Feb 1, 2027/.test(card.text), card.text);
});
