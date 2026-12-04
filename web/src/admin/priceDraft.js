// Edit price list (owner decision O5, the owner-approved mock-up of 2 Dec 2026): a draft of the next version, its
// review, publishing with the two choices (new businesses now, or everyone), history and restore. The database keeps
// every version, checks the owner and records who published (docs/admin/PLANS_OFFERS_BACKEND.md section 3); these
// rules only turn typed text into integer cents and limits, and the server's answers into words. Pure:
// web/tests/priceDraft.test.mjs.

import { moneyText } from "../lib/money.js";
import { TIERS, tierLabel } from "../lib/tiers.js";
import { viewerZone } from "../lib/time.js";

const count = (n) => n.toLocaleString("en-US");
const day = (iso) => {
  const d = new Date(iso);
  return Number.isNaN(d.getTime()) ? "" : d.toLocaleDateString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", year: "numeric" });
};

// the fields a draft can change: plan fees and the main plan limits (add ons, packs and overage come later)
export const DRAFT_FIELDS = Object.freeze([
  { key: "monthly", label: "Price a month", money: true, server: "monthly_price_cents" },
  { key: "yearly", label: "Price a year", money: true, server: "yearly_price_cents" },
  { key: "setup", label: "Setup fee", money: true, server: "setup_fee_cents" },
  { key: "minutes", label: "Minutes a month", limit: "minutes" },
  { key: "texts", label: "Texts a month", limit: "texts" },
  { key: "emails", label: "Emails a month", limit: "emails" },
  { key: "users", label: "Team members", limit: "users", unlimited: true },
]);
const BY_SERVER = Object.fromEntries(DRAFT_FIELDS.map((f) => [f.server ?? f.limit, f]));
const ORDER = TIERS.map(([k]) => `plan_${k}`);
const planName = (code) => tierLabel(String(code).replace(/^plan_/, ""));

// "1,099.50" -> 109950, by text; null when it isn't an amount
export function centsFromText(text) {
  const t = String(text ?? "").trim().replace(/,/g, "");
  const m = /^(\d{1,7})(?:\.(\d{1,2}))?$/.exec(t);
  if (!m) return null;
  return Number(m[1]) * 100 + Number((m[2] ?? "").padEnd(2, "0"));
}
// 52900 -> "529", 40 -> "0.40", by integer arithmetic
function centsInput(c) {
  if (!Number.isSafeInteger(c)) return "";
  const frac = c % 100;
  return `${(c - frac) / 100}${frac ? `.${String(frac).padStart(2, "0")}` : ""}`;
}
const limitInput = (v) => (v === "unlimited" ? "Unlimited" : Number.isSafeInteger(v) ? String(v) : "");

export function draftBase(catalog) {
  const out = {};
  const plans = [...(catalog?.plans ?? [])].sort((a, b) => (ORDER.indexOf(a.code) + 1 || 99) - (ORDER.indexOf(b.code) + 1 || 99));
  for (const p of plans) {
    const l = p.limits ?? {};
    out[p.code] = {
      monthly: centsInput(p.monthly?.amount_minor), yearly: centsInput(p.yearly?.amount_minor), setup: centsInput(p.setup_fee?.amount_minor),
      minutes: limitInput(l.minutes), texts: limitInput(l.texts), emails: limitInput(l.emails), users: limitInput(l.users),
    };
  }
  return out;
}

// a value in the draft, as the server would hold it: cents, a whole number, "unlimited", or null when blank
function serverValue(f, text) {
  const t = String(text ?? "").trim();
  if (t === "") return null;
  if (f.money) return centsFromText(t);
  if (f.unlimited && /^unlimited$/i.test(t)) return "unlimited";
  const n = t.replace(/,/g, "");
  return /^\d{1,9}$/.test(n) ? Number(n) : undefined;
}
const valueText = (f, v) => (v === null || v === undefined ? "Blank" : v === "unlimited" ? "Unlimited" : f.money ? moneyText(v, "USD").replace(/\.00$/, "") : count(v));

// `stored`: the values the server holds (the price list, the reopened draft, then each save). A blank where a value is
// stored is refused before save and review: the save would leave the stored value, and the screen would show a blank
// the server never stored. A blank where nothing is stored stays blank.
export function draftErrors(draft, stored = null) {
  const bad = [];
  for (const [code, values] of Object.entries(draft ?? {})) {
    for (const f of DRAFT_FIELDS) {
      const t = String(values[f.key] ?? "").trim();
      if (t === "") {
        if (String(stored?.[code]?.[f.key] ?? "").trim() !== "") bad.push(`${planName(code)} ${f.label.toLowerCase()}`);
        continue;
      }
      const v = serverValue(f, t);
      if (v === null || v === undefined) bad.push(`${planName(code)} ${f.label.toLowerCase()}`);
    }
  }
  return bad;
}

export function draftDiff(base, draft) {
  const out = [];
  for (const code of Object.keys(base ?? {})) {
    for (const f of DRAFT_FIELDS) {
      const o = serverValue(f, base[code][f.key]), n = serverValue(f, draft?.[code]?.[f.key]);
      if (n === undefined || o === n) continue;
      out.push({ code, plan: planName(code), key: f.key, label: f.label, from: valueText(f, o), to: valueText(f, n) });
    }
  }
  return out;
}

// what the server holds after a save: every value that was sent (not blank) replaces the one stored before
export function keepStored(stored, saved) {
  const out = structuredClone(stored ?? {});
  for (const [code, values] of Object.entries(saved ?? {})) {
    for (const f of DRAFT_FIELDS) {
      const t = String(values?.[f.key] ?? "").trim();
      if (t !== "" && out[code]) out[code][f.key] = values[f.key];
    }
  }
  return out;
}

// every field of each plan touched since it opened, so a value typed back is saved back too
export function draftPayload(base, draft, touched) {
  const plans = {};
  for (const code of Object.keys(base ?? {})) {
    if (!touched?.has(code)) continue;
    const row = {}, limits = {};
    for (const f of DRAFT_FIELDS) {
      const v = serverValue(f, draft?.[code]?.[f.key]);
      if (v === null || v === undefined) continue;
      if (f.money) row[f.server] = v; else limits[f.limit] = v;
    }
    if (Object.keys(limits).length) row.limits = limits;
    plans[code] = row;
  }
  return { plans };
}

// an existing draft's changes (pricing_review) laid over the price list
export function applyReview(base, review) {
  const out = structuredClone(base ?? {});
  for (const c of review?.changes ?? []) {
    const f = BY_SERVER[c.field];
    if (!f || !out[c.plan_code]) continue;
    out[c.plan_code][f.key] = f.money ? centsInput(c.new) : limitInput(c.new);
  }
  return out;
}

const LIMIT_WORDS = { knowledge_words: "Knowledge words" };
// pricing_review in words, per plan, with the businesses on it
export function reviewRows(review, catalog) {
  const by = new Map();
  for (const c of review?.changes ?? []) {
    const f = BY_SERVER[c.field];
    const label = f?.label ?? LIMIT_WORDS[c.field] ?? String(c.field).replace(/_/g, " ").replace(/^./, (x) => x.toUpperCase());
    const text = (v) => (v === null || v === undefined ? "Blank" : v === "unlimited" ? "Unlimited" : /_cents$/.test(c.field) ? moneyText(v, catalog?.currency || "USD").replace(/\.00$/, "") : typeof v === "number" ? count(v) : String(v));
    if (!by.has(c.plan_code)) by.set(c.plan_code, []);
    by.get(c.plan_code).push({ label, from: text(c.old), to: text(c.new) });
  }
  return [...by.keys()].sort((a, b) => (ORDER.indexOf(a) + 1 || 99) - (ORDER.indexOf(b) + 1 || 99)).map((code) => {
    const n = review?.businesses_by_plan?.[code.replace(/^plan_/, "")];
    return { code, tier: code.replace(/^plan_/, ""), plan: planName(code), changes: by.get(code),
      businesses: Number.isSafeInteger(n) ? `${count(n)} ${n === 1 ? "business" : "businesses"} on it` : "Businesses on it not shown" };
  });
}

// the publish request: the version typed again (SEC-18) and the review's hash, so what is published is what was reviewed
// (owner decision, 4 Dec 2026); null when either is missing
export function publishBody(version, scope, typed, reviewHash) {
  if (String(typed ?? "").trim() !== version) return null;
  if (typeof reviewHash !== "string" || !/^[0-9a-f]{32}$/.test(reviewHash)) return null;
  return { version, scope: scope === "move_all" ? "move_all" : "new_only", confirm: version, reviewHash };
}

export function publishText(a) {
  if (a?.status === "scheduled") return `Scheduled ${a.version} for ${day(a.scheduled_for)}.`;
  if (a?.status !== "published") return "";
  if (a.scope === "move_all") return `Published ${a.version}. ${Number.isSafeInteger(a.notices) ? `${count(a.notices)} ${a.notices === 1 ? "business gets" : "businesses get"} a price change notice` : "Current businesses get a price change notice"}. Nothing is sent yet.`;
  return `Published ${a.version}. New businesses get ${a.version} prices now. Current businesses keep their price for 12 months, with 30 days' notice before it changes.`;
}

export function historyRows(h) {
  return (h?.versions ?? []).map((v) => {
    const state = v.is_current ? "Current" : v.status === "draft" ? "Draft" : v.status === "scheduled" ? "Scheduled" : "Earlier";
    const who = v.published_by?.email ?? v.created_by?.email;
    const when = v.published_at ?? v.created_at;
    const verb = v.status === "draft" ? "Started" : v.status === "scheduled" ? "Scheduled" : "Published";
    // a scheduled move_all version records its notices only when it is published
    const scope = v.status === "draft" ? "" : v.scope === "move_all"
      ? (v.status === "scheduled" ? " Price change notices will be recorded when it is published." : " Price change notices recorded.")
      : v.scope === "new_only" ? " New businesses only." : "";
    return { version: v.version, state, line: `${verb} ${day(when)}${who && v.status !== "draft" ? ` by ${who}` : ""}.${scope}`, restore: state === "Earlier" };
  });
}

const REFUSED = {
  OWNER_ONLY: "Only a Zella Voice owner can change the price list.",
  CONFIRM_MISMATCH: "The version typed doesn't match.",
  REVIEW_STALE: "The draft changed after this review. Review it again before publishing.",
  DRAFT_EXISTS: "A draft already exists. Reload to continue it.",
  NOT_DRAFT: "This version isn't a draft any more. Reload to see it.",
  NOT_INSTALLED: "Price list versions aren't on this server yet.",
  MFA_REQUIRED: "Sign in again with your second step first.",
  INVALID_INPUT: "One of the values isn't valid.",
};
export function draftRefusal(e) {
  const raw = `${e?.code ?? ""} ${e?.message ?? ""}`.trim();
  const key = Object.keys(REFUSED).find((k) => raw.includes(k));
  if (key) return `${REFUSED[key]} Nothing was changed.`;
  if (e?.status === 401 || e?.status === 403 || /NOT_ALLOWED|not allowed/i.test(raw)) return "Your role can't change the price list. Nothing was changed.";
  if (typeof e?.status === "number" && e.status < 500) return `${raw.trim().replace(/\.$/, "") || "That didn't go through"}. Nothing was changed.`;
  return "We couldn't confirm the save. It may or may not have been saved. Refresh and check before trying again.";
}

// Saves as the owner types, one request at a time: a save asked for while another is on its way waits, and when that
// one lands only the latest values are sent, so an older save can never land after a newer one. Each edit is counted;
// a save keeps the count from when it was queued, a queued save that an edit has since made stale is dropped, and a
// save's answer is shown only when no edit came after it was queued and no newer save is waiting, so an earlier save
// finishing late never says "Saved in the draft." over a newer edit (such as a blanked field) that wasn't saved
// (UX-1, UX-2). `onSaved` runs only once the server confirmed a save. `idle()` settles when nothing is on its way or
// waiting; review waits for it.
export function draftSaveQueue({ onStatus, onSaved }) {
  let edits = 0, next = null, running = null;
  async function drain() {
    try {
      while (next) {
        // the edit count is the one from when the save was queued: an edit since then makes it stale, so it is
        // dropped (that edit's own save, or its "Not saved yet", stands instead)
        const { values, send, at } = next;
        next = null;
        if (at !== edits) continue;
        try {
          await send(values);
          onSaved?.(values);
          if (!next && at === edits) onStatus({ text: "Saved in the draft.", bad: false });
        } catch (e) {
          if (!next && at === edits) onStatus({ text: `Not saved. ${draftRefusal(e)}`, bad: true });
        }
      }
    } finally {
      running = null;
    }
  }
  return {
    edited() { edits += 1; },
    save(values, send) {
      next = { values, send, at: edits };
      if (!running) running = drain();
      return running;
    },
    idle() { return running ?? Promise.resolve(); },
    pending() { return running !== null || next !== null; },
  };
}

// Leaving the draft asks first while anything isn't confirmed saved: a save on its way, values that differ from what
// the server holds (a change typed back to the price list included), or changes from the price list. Never once done.
export function draftDirty({ base, stored, draft, step, saving = false }) {
  if (step === "done") return false;
  return saving || draftDiff(base, draft).length > 0 || draftDiff(stored ?? base, draft).length > 0;
}
