// Every link in every email opens a real page of the app (owner, 4 Dec 2026): the business emails catalogue
// (supabase/functions/_shared/businessEmails.js), the notification email's page links (pageKeys.js appPath), and the
// app links the edge functions build (business-email, calendar-connect, billing-api, staff-invite, owner-provision).
// Each path is checked against the app's own route table: publicRoute.js (top level), BusinessApp.jsx (KNOWN_PAGES and
// readPage) and the business Settings registry in BusinessSettings.jsx, on the app host and on any other host.
//   cd web && node --test tests/emailLinks.test.mjs
import test from "node:test";
import assert from "node:assert/strict";
import { readFileSync, readdirSync, statSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { EMAILS, SAMPLE, renderEmail } from "../supabase/functions/_shared/businessEmails.js";
import { PAGE_ALIAS, appPath } from "../supabase/functions/_shared/pageKeys.js";
import { publicRoute } from "../src/publicRoute.js";
import { segments } from "../src/router.js";

const SRC = (p) => readFileSync(new URL(`../${p}`, import.meta.url), "utf8");
const APP = "https://app.example.test";
const BIZ = "0a1b2c3d-0000-4000-8000-000000000009";

// ---- the app's route table, read from its own source ----
const KNOWN_PAGES = new Set([...SRC("src/BusinessApp.jsx").match(/const KNOWN_PAGES = new Set\(\[([\s\S]*?)\]\)/)[1].matchAll(/"([^"]+)"/g)].map((m) => m[1]));
// the business Settings registry: { key: "<section>", label, icon, items: [ page("<page>", ...) ... ] }
const SETTINGS = (() => {
  const body = SRC("src/BusinessSettings.jsx").split("function registry(w)")[1].split("\n}\n")[0];
  const out = new Map(); let cur = null;
  for (const m of body.matchAll(/\{ key: "([a-z-]+)", label: "[^"]+", icon: "[^"]+", items: \[|page\("([a-z-]+)"/g)) {
    if (m[1]) { cur = m[1]; out.set(cur, new Set()); } else out.get(cur).add(m[2]);
  }
  return out;
})();

// Why a path opens no real page, or null when it does. Query and fragment are the page's own business.
function noPage(link) {
  const path = link.replace(/[?#].*$/, "") || "/";
  const routes = ["app.example.test", "admin.example.test"].map((h) => publicRoute(path, h));
  if (routes[0] !== routes[1]) return `opens different pages on different hosts (${routes.join(", ")})`;
  const r = routes[0];
  if (["status", "privacy", "terms", "documents", "continue"].includes(r)) return null;
  if (r !== "business") return `opens "${r}", not a page of the business app`;
  if (/^\/welcome(\/setup)?\/?$/.test(path) || /^\/pay(\/invoice\/[^/]+)?\/?$/.test(path)) return null;
  const rest = segments(path);
  if (rest[0] !== "app") return "not a page of the business app";
  const [, page, section, sub, ...extra] = rest;
  if (page === undefined) return null;
  if (page === "settings") {
    if (section === undefined) return null;
    if (!SETTINGS.has(section)) return `no Settings section "${section}"`;
    if (section === "billing" && (sub === "pay" || sub === "pack") && extra.length === 1) return null;
    if (sub !== undefined && !SETTINGS.get(section).has(sub)) return `no Settings page "${section}/${sub}"`;
    return extra.length ? "too many parts" : null;
  }
  if (section !== undefined) return "too many parts";
  return KNOWN_PAGES.has(page) ? null : `no page "${page}"`;
}

// ---- every link the emails can carry ----
const links = [];   // [where, path]
const add = (where, url) => {
  const u = String(url);
  if (u.startsWith(APP)) links.push([where, u.slice(APP.length) || "/"]);
};
// 1. every catalogue email, rendered with the sample facts and with each optional fact switched the other way
const FLIPS = [{}, { autoPayOn: false }, { hasCard: true }, { accountPaused: true }, { documentUrl: null }, { phone: null }, { outcome: "kept" },
  { direction: "in" }, { invoiceId: "0a1b2c3d-0000-4000-8000-000000000001", businessId: BIZ }, { pagePath: "" }];
for (const e of EMAILS) for (const f of FLIPS) {
  let r;
  try { r = renderEmail(e.code, { ...SAMPLE, appUrl: APP, ...f }); } catch { continue; }
  for (const m of r.html.matchAll(/href="([^"]+)"/g)) add(e.code, m[1].replace(/&amp;/g, "&"));
}
// 2. every path written in the catalogue's source, so a branch the sample doesn't reach is still checked
const catalogue = SRC("supabase/functions/_shared/businessEmails.js");
for (const m of catalogue.matchAll(/L\(d, "([^"]+)"\)|const [A-Z_]+ = "(\/[^"]*)"|pagePath: "(\/[^"]*)"|\|\| "(\/[^"]*)"\)/g)) links.push(["businessEmails.js source", m[1] ?? m[2] ?? m[3] ?? m[4]]);
// 3. the notification email's page links: every page the app knows and every older name
for (const key of [...KNOWN_PAGES, ...Object.keys(PAGE_ALIAS), ""]) links.push([`appPath(${key})`, appPath(key, BIZ)]);
// 4. app links the edge functions build: `${app...}/path` and `/app/...` literals
const FUNCS = fileURLToPath(new URL("../supabase/functions/", import.meta.url));
const walk = (d) => readdirSync(d).flatMap((n) => (statSync(join(d, n)).isDirectory() ? walk(join(d, n)) : [join(d, n)]));
for (const f of walk(FUNCS).filter((f) => /\.(ts|js)$/.test(f) && !/_test\.ts$/.test(f) && !f.endsWith("businessEmails.js"))) {
  const s = readFileSync(f, "utf8");
  for (const m of s.matchAll(/\$\{\s*(?:app|appUrl|APP_URL)[^}]*\}(\/[A-Za-z0-9/_-]*)|`(\/app\/[A-Za-z0-9/_-]*)/g)) links.push([f.slice(FUNCS.length), m[1] ?? m[2]]);
}

test("the route table was read from the app's source", () => {
  assert.ok(KNOWN_PAGES.has("calls") && KNOWN_PAGES.has("settings") && KNOWN_PAGES.size >= 30, `KNOWN_PAGES: ${KNOWN_PAGES.size}`);
  assert.ok(SETTINGS.size >= 15 && SETTINGS.get("billing").has("invoices") && SETTINGS.get("me").has("security"), `Settings sections: ${SETTINGS.size}`);
  assert.equal(noPage("/settings/business"), 'opens "admin", not a page of the business app');
  assert.equal(noPage("/app/settings/privacy"), 'no Settings section "privacy"');
  assert.equal(noPage("/app/settings/security/privacy"), null);
  assert.ok(links.length > 150, `found ${links.length} links`);
});

// Out of this pull request's scope, and not a pass: the six location emails. The business app has no Locations page
// yet (owner, 6 Dec 2026: the screen team builds one, and these emails then link to it), so their buttons (finish
// setting up, resume, choose what happens to a held number) still point at the admin path /settings/locations, which is
// broken. They are listed by name so the gap stays visible; the test fails if one is fixed and still listed, or if any
// other email gets a broken link.
const WAITING_FOR_OWNER = { "/settings/locations": ["P1", "P3", "P5", "P7", "P8", "P10"] };

test("every link in every email opens a real page of the app, except the six location emails (no Locations page yet)", () => {
  const bad = new Map();
  for (const [where, path] of links) {
    const why = noPage(path);
    if (why) bad.set(path, { why, where: [...new Set([...(bad.get(path)?.where ?? []), where])] });
  }
  const unexpected = [...bad].filter(([p, b]) => !Object.hasOwn(WAITING_FOR_OWNER, p)
    || b.where.some((w) => /^[A-Z][0-9]+$/.test(w) && !WAITING_FOR_OWNER[p].includes(w)));
  assert.deepEqual(unexpected.map(([p, b]) => `${p}: ${b.why} (${b.where.join(", ")})`), []);
  for (const [p, codes] of Object.entries(WAITING_FOR_OWNER)) {
    assert.deepEqual(bad.get(p)?.where.filter((w) => /^[A-Z][0-9]+$/.test(w)) ?? [], codes, `${p} is listed as waiting: still exactly these emails`);
  }
});

// Receipts, invoices, their PDFs, billing history and the payment card open "Invoices and payments", where they are;
// plan, pack and price buttons keep the Current plan page (CodeAnt review of PR #272, UX-9: the link opens the right page).
const INVOICES = "/app/settings/billing/invoices";
const PAYMENT_WORDS = /receipt|invoice|\bPDF\b|billing history|add a card|see the summary/i;
test("receipt, invoice, billing history and card buttons open Invoices and payments", () => {
  const wrong = new Set();
  let seen = 0;
  for (const e of EMAILS) for (const f of FLIPS) {
    let r;
    try { r = renderEmail(e.code, { ...SAMPLE, appUrl: APP, ...f }); } catch { continue; }
    for (const m of r.html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/g)) {
      const href = m[1].replace(/&amp;/g, "&"), text = m[2].replace(/<[^>]+>/g, "").trim();
      if (!PAYMENT_WORDS.test(text) || !href.startsWith(APP) || /\/(pay|privacy|terms|status|documents)\b/.test(href.slice(APP.length))) continue;
      seen++;
      if (href.slice(APP.length).replace(/[?#].*$/, "") !== INVOICES) wrong.add(`${e.code} "${text}": ${href.slice(APP.length)}`);
    }
  }
  assert.ok(seen > 10, `found ${seen} payment buttons`);
  assert.deepEqual([...wrong], []);
});

// An email about one business opens that business (CodeAnt review of PR #272, TEN-14): the business app and the setup
// journey pick the workspace from ?business=<id> (BusinessApp.jsx BusinessHome, OwnerOnboarding.jsx pickBusiness), so
// an owner or member of several businesses never lands in another one. Every catalogue button into the business app or
// the setup journey carries the id when the email knows it; with no id (or a malformed one) the link stays as it was.
const IN_APP = /^\/app(\/|$)|^\/welcome\/setup(\/|$)/;
test("every link into the business app names the email's business", () => {
  const missing = new Set(), extra = new Set();
  let seen = 0;
  for (const e of EMAILS) for (const f of FLIPS) for (const id of [BIZ, null, "not-a-uuid"]) {
    let r;
    try { r = renderEmail(e.code, { ...SAMPLE, appUrl: APP, ...f, businessId: id }); } catch { continue; }
    for (const m of r.html.matchAll(/href="([^"]+)"/g)) {
      const href = m[1].replace(/&amp;/g, "&");
      if (!href.startsWith(APP)) continue;
      const rel = href.slice(APP.length), path = rel.replace(/[?#].*$/, ""), query = (rel.match(/\?[^#]*/) ?? [""])[0];
      if (!IN_APP.test(path)) continue;
      const named = new URLSearchParams(query).getAll("business");
      if (id === BIZ) { seen++; if (named.length !== 1 || named[0] !== BIZ) missing.add(`${e.code}: ${rel}`); }
      else if (named.length) extra.add(`${e.code}: ${rel}`);
    }
  }
  assert.ok(seen > 30, `found ${seen} links into the app`);
  assert.deepEqual([...missing], []);
  assert.deepEqual([...extra], []);
});

test("the setup journey's documents email (S4) is sent with its business id", () => {
  const src = SRC("supabase/functions/owner-provision-business/lifecycle.ts");
  const call = src.slice(src.indexOf('renderEmail("S4"'), src.indexOf("{ strict: true }", src.indexOf('renderEmail("S4"')));
  assert.match(call, /businessId/);
});

// M14 (support acting as a team member) is not built: nothing sends it (C5, SUP-2). Its "End it now" button opens
// Settings > Security > Audit history, where #274 adds the control that ends support access. Until that control is on
// the page, no code may send M14, so no one can follow a button that does not do what it says (CodeAnt review of #272).
test("M14 is sent by nothing yet, and its button opens Audit history", () => {
  const r = renderEmail("M14", { ...SAMPLE, appUrl: APP, businessId: BIZ });
  const href = [...r.html.matchAll(/<a [^>]*href="([^"]+)"[^>]*>([\s\S]*?)<\/a>/g)].find((m) => /End it now/.test(m[2]))?.[1];
  assert.equal(href?.replace(/&amp;/g, "&").slice(APP.length).replace(/[?#].*$/, ""), "/app/settings/security/audit");
  const senders = [];
  for (const f of walk(FUNCS)) {
    if (!/\.(ts|js|mjs)$/.test(f) || f.endsWith("_shared/businessEmails.js") || /_test\.ts$/.test(f)) continue;
    if (/["'`]M14["'`]/.test(readFileSync(f, "utf8"))) senders.push(f.slice(FUNCS.length));
  }
  assert.deepEqual(senders, []);
});
