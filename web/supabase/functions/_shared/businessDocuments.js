// Our own documents (owner decision MA4): a receipt with no Stripe invoice, a plan change confirmation and a location
// change confirmation, as one printable US Letter page that matches the emails. The browser prints it or saves it as a
// PDF; there is no PDF library (ARC-10). Plain JavaScript shared by the document page in the app (web/src/DocumentPage)
// and its tests, like the email catalogue.
//
// The facts come from the database exactly as they were fixed when the document was made (business_documents,
// sql/zella_email_documents.sql): amounts as integer cents (DB-11), shown in dollars and never worked out again (a total
// is the stored total, not a sum made here), dates already written on the business's clock with the zone named (AA21,
// AA27). A document describes only our service to the business, never its customers (COM-5). Stripe's own PDF stays
// the document for invoices and credit notes.

const esc = (v) => String(v ?? "").replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");
const tx = (v) => esc(v).replace(/Zella Voice/g, "Zella&nbsp;Voice");
// whole cents only: anything else is not shown (a document never shows an amount it can't prove)
export const isCents = (v) => Number.isSafeInteger(v);
export function usd(cents) {
  if (!isCents(cents)) throw new Error("NOT_CENTS");
  const abs = Math.abs(cents), dollars = Math.floor(abs / 100).toLocaleString("en-US"), rest = String(abs % 100).padStart(2, "0");
  return `${cents < 0 ? "-" : ""}$${dollars}.${rest}`;
}
export const DOCUMENT_KINDS = { receipt: "Receipt", plan_change: "Plan change confirmation", location_change: "Location change confirmation" };
const LOGO = "/brand/zella-voice-logo-transparent.png";
const LEGAL_NAME = "Zella Voice LLC";   // owner decision AA30

const CSS = `
@page { size: letter; margin: 0.55in 0.6in; }
* { box-sizing: border-box; }
html, body { margin: 0; background: #F7F4EF; color: #252321; }
body { font: 14px/1.45 -apple-system, BlinkMacSystemFont, Segoe UI, Roboto, Helvetica, Arial, sans-serif; }
.page { width: 8.5in; min-height: 11in; margin: 24px auto; background: #FFFFFF; padding: 0.55in 0.6in; display: flex; flex-direction: column; box-shadow: 0 18px 40px rgba(20, 23, 38, 0.16); }
.top { display: flex; justify-content: space-between; align-items: flex-start; gap: 24px; }
.top img { width: 196px; height: auto; display: block; }
.top .brand { font-size: 22px; font-weight: 700; }
.doc { text-align: right; }
.doc b { display: block; font-size: 26px; letter-spacing: -0.02em; line-height: 1.1; }
.doc span, .k, small, .foot { color: #6C6660; }
.bar { height: 5px; border-radius: 6px; margin: 22px 0 20px; background: linear-gradient(90deg, #70452F, #C98C66 60%, #F1E7DE); }
.meta { display: grid; grid-template-columns: 1fr 1fr; gap: 16px 28px; margin-bottom: 18px; }
.k { font-size: 12px; }
.v { font-weight: 600; }
.biz { display: flex; gap: 10px; align-items: center; }
.biz img, .biz .ini { width: 34px; height: 34px; border-radius: 8px; flex: none; }
.ini { background: #F1E7DE; color: #70452F; display: grid; place-items: center; font-weight: 700; font-size: 13px; }
.st { display: inline-block; border-radius: 999px; padding: 2px 10px; font-weight: 700; font-size: 12px; }
.st.good { background: #DDF4E5; color: #1F7A45; }
.st.heads { background: #FFF0D5; color: #8A5A00; }
.st.info { background: #E3EEFA; color: #2F5F96; }
h2 { margin: 18px 0 6px; font-size: 15px; }
table { width: 100%; border-collapse: collapse; }
th { font-size: 12px; color: #6C6660; text-align: left; font-weight: 600; padding: 7px 0; border-bottom: 1px solid #D9CFC3; }
td { padding: 9px 0; border-bottom: 1px solid #E9E2D9; vertical-align: top; }
td small { display: block; font-size: 12px; }
.r { text-align: right; white-space: nowrap; }
.tot { margin-left: auto; width: 55%; margin-top: 14px; }
.tot div { display: flex; justify-content: space-between; gap: 12px; padding: 5px 0; }
.tot .g { border-top: 2px solid #252321; margin-top: 4px; padding-top: 9px; font-weight: 700; font-size: 16px; }
.box { background: #F3EEE7; border-radius: 12px; padding: 14px 16px; margin-top: 20px; }
.box b { display: block; margin-bottom: 2px; }
.na { display: grid; grid-template-columns: 1fr 24px 1fr; gap: 10px; align-items: center; margin: 6px 0; }
.na > div { border: 1px solid #E9E2D9; border-radius: 10px; padding: 10px 13px; }
.na .after { border-color: #DCC6B4; background: #F1E7DE; }
.na small { display: block; font-size: 12px; }
.foot { margin-top: auto; border-top: 1px solid #E9E2D9; padding-top: 12px; display: flex; justify-content: space-between; gap: 20px; font-size: 12px; }
.screen { max-width: 8.5in; margin: 0 auto; padding: 0 4px; color: #6C6660; font-size: 13px; }
@media screen and (max-width: 860px) { .page { width: auto; min-height: 0; margin: 12px; padding: 24px 18px; } .meta { grid-template-columns: 1fr; } .tot { width: 100%; } }
@media print { html, body { background: #FFFFFF; } .page { margin: 0; padding: 0; width: auto; min-height: 0; box-shadow: none; height: 9.9in; } .screen { display: none; } }
`;

const initials = (name) => String(name ?? "").split(/\s+/).filter((w) => /^[A-Za-z0-9]/.test(w)).slice(0, 2).map((w) => w[0].toUpperCase()).join("") || "ZV";
const row = (k, v) => (v ? `<div><div class="k">${tx(k)}</div><div class="v">${tx(v)}</div></div>` : "");
const money = (cents) => (isCents(cents) ? usd(cents) : null);

// one document, as a whole printable page. o.appUrl: the app's own https address, for the logo (MA4); without it the
// page writes "Zella Voice" in words. The legal name always (AA30); o.legalAddress: the postal address, once set.
export function renderDocument(doc, o = {}) {
  const kind = doc?.kind;
  if (!DOCUMENT_KINDS[kind]) throw new Error("UNKNOWN_DOCUMENT");
  const f = doc.facts ?? {}, b = doc.business ?? {};
  const app = /^https:\/\//.test(String(o.appUrl ?? "")) ? String(o.appUrl).replace(/\/+$/, "") : null;
  const logo = app ? `<img src="${esc(app + LOGO)}" width="196" height="40" alt="Zella Voice">` : `<span class="brand">Zella&nbsp;Voice</span>`;
  const bizLogo = /^https:\/\//.test(String(b.logoUrl ?? "")) ? `<img src="${esc(b.logoUrl)}" alt="">` : `<span class="ini">${esc(initials(b.name))}</span>`;
  const biz = `<div><div class="k">${kind === "receipt" ? "Billed to" : "Business"}</div><div class="biz">${bizLogo}<div><div class="v">${tx(b.name)}</div></div></div>`
    + `${b.legalName || b.address ? `<div style="margin-top:4px">${tx([b.legalName, b.address].filter(Boolean).join(", "))}</div>` : ""}${f.taxId ? `<div>Tax ID: ${tx(f.taxId)}</div>` : ""}</div>`;
  const from = `<div><div class="k">From</div><div class="v">Zella&nbsp;Voice</div><div>${tx(LEGAL_NAME)}${o.legalAddress ? `, ${tx(o.legalAddress)}` : ""}</div>${o.supportEmail ? `<div>${tx(o.supportEmail)}</div>` : ""}</div>`;
  const status = (word, tone, lines) => `<div><div class="k">Status</div><span class="st ${tone}">${tx(word)}</span>${lines.filter(Boolean).map((l) => `<div style="margin-top:4px">${tx(l)}</div>`).join("")}</div>`;
  let meta, body;
  if (kind === "receipt") {
    meta = biz + from + row("Date", f.date) + status("Paid", "good", [f.card ? `${f.card}, through Stripe` : null, f.paymentRef ? `Payment reference ${f.paymentRef}` : null]);
    // the total paid only from its own stored cents: a subtotal is never shown as what was paid
    const amount = money(f.amountCents), total = isCents(f.totalCents) ? money(f.totalCents) : null;
    body = `<h2>Items</h2><table><tr><th>Description</th><th class="r">Quantity</th><th class="r">Unit price</th><th class="r">Amount</th></tr>`
      + `<tr><td>${tx(f.item)}${f.detail ? `<small>${tx(f.detail)}</small>` : ""}</td><td class="r">${tx(f.quantity ?? "1")}</td><td class="r">${tx(money(f.unitCents) ?? amount ?? "")}</td><td class="r">${tx(amount ?? "")}</td></tr></table>`
      + `<div class="tot">${amount ? `<div><span>Subtotal</span><span>${amount}</span></div>` : ""}${money(f.taxCents) ? `<div><span>Tax</span><span>${money(f.taxCents)}</span></div>` : ""}`
      + `${total ? `<div class="g"><span>Total paid (USD)</span><span>${total}</span></div>` : ""}</div>`
      + (f.refundPolicy ? `<div class="box"><b>Refunds</b>${tx(f.refundPolicy)}</div>` : "");
  } else if (kind === "plan_change") {
    meta = biz + from + row("Confirmed", [f.confirmed, f.confirmedBy ? `by ${f.confirmedBy}` : null].filter(Boolean).join(", "))
      + status("In effect", "good", [f.effective ? `From ${f.effective}` : null, f.invoice ? `Paid with invoice ${f.invoice}` : null]);
    const before = money(f.monthlyBeforeCents), after = money(f.monthlyAfterCents);
    body = `<h2>What changed</h2>`
      + (before && after ? `<div class="na"><div><small>Before</small><b>${tx(f.plan ? `${f.plan} plan` : "Your plan")}</b><small>${before} a month</small></div><span style="text-align:center">&rarr;</span>`
        + `<div class="after"><small>After</small><b>${tx(f.plan ? `${f.plan} plan, with ${f.what}` : f.what)}</b><small>${after} a month</small></div></div>` : "")
      + `<table><tr><th>Item</th><th>Change</th><th class="r">Monthly</th></tr><tr><td><b>${tx(f.what)}</b></td><td>Added</td><td class="r">${tx(money(f.monthlyCents) ?? "")}</td></tr></table>`
      + `<div class="tot">${money(f.chargedCents) ? `<div><span>Charged now${f.periodText ? `, ${tx(f.periodText)}` : ""}</span><span>${money(f.chargedCents)}</span></div>` : ""}`
      + `${after ? `<div class="g"><span>Monthly from your next bill (USD)</span><span>${after}</span></div>` : ""}</div>`
      + `<div class="box"><b>Where the amounts come from</b>The amount charged now is the paid invoice's, from our payment provider. Monthly amounts are your plan's prices.</div>`;
  } else {
    // each held number with its own date (one line per number); a document made before the list has one number
    const holds = Array.isArray(f.holds) && f.holds.length ? f.holds.filter((h) => h && h.phone) : f.phone ? [{ phone: f.phone, holdUntil: f.holdUntil }] : [];
    const heldText = holds.length > 1 ? `${holds.length} numbers held until the dates below` : holds[0]?.holdUntil ? `Number held until ${tx(holds[0].holdUntil)}` : "";
    meta = biz + from + row("Requested", f.requestedBy ? `By ${f.requestedBy}` : null) + status(f.change === "closed" ? "Closed" : "Changed", "heads", [f.effective ? `Takes effect ${f.effective}` : null, `Change reference ${doc.ref}`]);
    body = `<h2>What changes</h2><div class="na"><div><small>Now</small><b>${tx(f.location)} open</b>${f.phone ? `<small>Answers on ${tx(f.phone)}</small>` : ""}</div><span style="text-align:center">&rarr;</span>`
      + `<div class="after"><small>After</small><b>${tx(f.location)} closed</b><small>Its history stays in Zella&nbsp;Voice</small>${heldText ? `<small>${heldText}</small>` : ""}</div></div>`
      + `<h2>Effect on billing</h2><table><tr><th>Item</th><th>Change</th><th class="r">Monthly</th></tr>`
      + (money(f.monthlyEndingCents) ? `<tr><td>${tx(f.location)}<small>A paid extra</small></td><td>Ends at the end of this billing period</td><td class="r">${money(f.monthlyEndingCents)}</td></tr>` : `<tr><td>${tx(f.location)}<small>Included in your plan</small></td><td>No change</td><td class="r">$0.00</td></tr>`)
      + holds.map((h) => `<tr><td>${tx(h.phone)}<small>Held at no charge</small></td><td>${h.holdUntil ? `Released ${tx(h.holdUntil)} unless you keep it` : "Held for you"}</td><td class="r">$0.00</td></tr>`).join("")
      + `</table><div class="tot"><div class="g"><span>Charged by this change (USD)</span><span>${tx(money(f.chargedCents) ?? "$0.00")}</span></div></div>`
      + `<div class="box"><b>This isn't an invoice.</b>Nothing is charged by this change.</div>`;
  }
  const title = DOCUMENT_KINDS[kind];
  return `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>${tx(`${title} ${doc.ref}`)}</title><style>${CSS}</style></head><body>`
    + `<div class="page"><div class="top">${logo}<div class="doc"><b>${tx(title)}</b><span>${tx(doc.ref)}</span></div></div><div class="bar"></div>`
    + `<div class="meta">${meta}</div>${body}`
    + `<div class="foot"><div>No card details are stored by Zella&nbsp;Voice. Amounts in US dollars.</div><div>${tx(doc.ref)} &nbsp; Page 1 of 1</div></div></div>`
    + (doc.linkExpires ? `<p class="screen">This link works until ${tx(doc.linkExpires)}. For a fresh one, open Settings &gt; Billing in Zella&nbsp;Voice.</p>` : "")
    + `</body></html>`;
}
