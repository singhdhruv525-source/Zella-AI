// The plan tiers, in one place (ARC-7): the owner's price list of 2 Dec 2026 (docs/admin/OWNER_DECISIONS.md, "Pricing").
// Base and Pro are gone. Custom is priced per business. A tier saved before the price list changed still reads as
// its own name, but is never offered. Tested in web/tests/priceList.test.mjs.

export const TIERS = Object.freeze([["core", "Core"], ["nova", "Nova"], ["apex", "Apex"], ["custom", "Custom"]]);
const LABEL = Object.fromEntries(TIERS);

// "apex" -> "Apex"; an older saved key in words ("pro" -> "Pro"); "" when there is none
export function tierLabel(key) {
  if (key === null || key === undefined || key === "") return "";
  return LABEL[key] ?? String(key).replace(/_/g, " ").replace(/^./, (c) => c.toUpperCase());
}

// Which plans get the web CRM (owner, 10 Dec 2026, D-278; was Apex and Custom, D-77): Nova, Apex and Custom get the web
// CRM and the app; Core is app only. This only words the plan cards and enforces nothing. Access is decided by the
// server (zella_web_crm, D-307, docs/ARCHITECTURE.md REQ-MOB-01a), refused by the web client (web/src/lib/webCrm.js),
// not yet enforced on the server; full enforcement comes with the app.
const WEB_CRM = new Set(["nova", "apex", "custom"]);
export const hasWebCrm = (tier) => WEB_CRM.has(tier);
// the plan card's line: words first, the tick or cross only repeats them
export const webCrmLine = (tier) => (hasWebCrm(tier)
  ? { icon: "check", tone: "yes", text: "Web CRM and app" }
  : { icon: "close", tone: "no", text: "App only" });
