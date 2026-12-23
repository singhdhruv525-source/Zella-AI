import { useCallback, useEffect, useRef, useState } from "react";
import { Icon } from "./BusinessUI";
import { CloseButton, FootNote, Popup, Saving } from "./ui/Popup";
import { Alert, Field, What } from "./ui/PopupParts";
import "./OwnerPages.css";
import "./admin/spaces/spaces.css";
import "./PlansPage.css";
import { supabase } from "./supabase";
import { Pill } from "./OwnerOverview";
import { formatDate, formatDateTime, timeAgo } from "./ownerFormat";
import { formatWallTime } from "./lib/format";
import { humanize } from "./copy/labels";
import { addLeaveGuard } from "./router";
import { blankOffer, offerReady, offerStatus, saveRefusal } from "./admin/plans.js";

// One offer's full detail and its editor, shown inside an opened offer on the Plans and offers page
// (admin/plansKit/OffersTabs.jsx; the page itself is in the UI Kit since 20 Dec 2026, these two parts keep today's
// reviewed look until they are rebuilt). Every rule (eligibility, limits, approvals, start and end) is enforced in the
// database; these only ask for changes and show what the database decided.

const TYPES = [
  ["percent_discount", "Percentage discount"],
  ["fixed_discount", "Fixed amount off"],
  ["size_specific", "Business size offer"],
  ["industry_specific", "Industry offer"],
  ["business_specific", "Offer for chosen businesses"],
  ["annual_promo", "Annual plan promotion"],
  ["promo_code", "Promotional code"],
  ["custom_negotiated", "Custom negotiated deal"],
  ["intro_pricing", "Introductory pricing", ["billing"]],
  ["referral", "Referral reward", ["referral_tracking", "billing"]],
  ["win_back", "Win back offer", ["promo_sending"]],
  ["free_trial", "Free trial", ["billing", "checkout"]],
];

const CHANNELS = [
  ["dashboard", "Business dashboard", "Owners see it in their workspace and can claim it."],
  ["sales", "Applied by Zella Voice", "A Zella Voice admin applies it to a chosen business."],
  ["pricing_page", "Public pricing page", null, ["checkout"]],
  ["signup", "Sign up", null, ["checkout"]],
  ["checkout", "Checkout", null, ["checkout", "billing"]],
  ["email", "Email campaign", null, ["promo_sending"]],
  ["referral", "Referral link", null, ["referral_tracking"]],
];

const NEEDS = {
  billing: "a payment provider",
  checkout: "online checkout",
  referral_tracking: "referral tracking",
  promo_sending: "promotional sending (switched off)",
};

const RULE_FIELDS = {
  business_size: "Business size",
  industry: "Industry",
  business: "Specific businesses",
  customer_status: "Customer status",
  subscription_status: "Subscription status",
  billing_interval: "Billing interval",
  country: "Country",
  first_purchase: "Has never paid",
  never_redeemed: "Has no other offer",
};

const SIMPLE_VALUES = {
  business_size: [["small", "Small"], ["medium", "Medium"], ["large", "Large"]],
  customer_status: [["new", "New (never subscribed)"], ["existing", "Existing subscriber"], ["former", "Former subscriber"]],
  subscription_status: [["none", "No subscription"], ["trial", "Trial"], ["active", "Active"], ["past_due", "Past due"], ["cancelled", "Canceled"], ["expired", "Expired"]],
  billing_interval: [["monthly", "Monthly"], ["yearly", "Yearly"]],
};

const ZONES = ["America/New_York", "America/Chicago", "America/Denver", "America/Phoenix", "America/Los_Angeles", "America/Anchorage", "Pacific/Honolulu", "Asia/Kolkata", "UTC"];

const ERRORS = {
  NOT_ALLOWED: "Only Zella Voice admins can do this.",
  OWNER_ONLY: "Only a Zella Voice owner can create or change offers.",
  SECOND_PERSON_NEEDED: "Another Zella Voice owner has to approve an offer you submitted.",
  NOTE_REQUIRED: "Add a short note explaining why.",
  TERMS_LOCKED: "The terms of a submitted offer can't change. Move it back to draft first, or end it and create a new one.",
  CODE_TAKEN: "That code is already used by another offer.",
  END_BEFORE_START: "The end must be after the start.",
  BAD_TIMEZONE: "Choose a valid time zone.",
  BAD_TRANSITION: "That change isn't possible from the offer's current state. Reload and try again.",
  HAS_REDEMPTIONS: "Businesses have already claimed this offer, so it can't go back to draft. End it instead.",
  RULE_UNAVAILABLE: "This rule needs a connection that isn't set up yet.",
  BAD_CONFIG: "One of the settings isn't a valid whole number.",
  NOT_PENDING: "Only a claim that is still waiting for payment can be canceled.",
  NOT_CONFIRMED: "Only a paid claim can be reversed.",
  OFFER_NOT_FOUND: "This offer no longer exists.",
};

function friendly(error) {
  const msg = String(error?.message ?? error ?? "");
  const key = Object.keys(ERRORS).find((k) => msg.includes(k));
  return key ? ERRORS[key] : msg || "That didn't work. Check your connection and try again.";
}

async function rpc(fn, args) {
  const { data, error } = await supabase.rpc(fn, args);
  if (error) throw error;
  return data;
}

const statusPill = (s) => {
  const { word, tone } = offerStatus(s);
  return <Pill tone={tone}>{word}</Pill>;
};

const missingText = (missing = []) => missing.map((m) => NEEDS[m] ?? m).join(" and ");

// "12.5" -> 1250 basis points; "19.99" -> 1999 cents. Parsed as text, so no rounding surprises.
function toHundredths(text) {
  const t = String(text ?? "").trim();
  if (!/^\d+(\.\d{0,2})?$/.test(t)) return null;
  const [whole, frac = ""] = t.split(".");
  return Number(whole) * 100 + Number((frac + "00").slice(0, 2));
}
// 1250 -> "12.50", 1200 -> "12", by integer arithmetic (BIL-7).
const fromHundredths = (n) => {
  if (!Number.isSafeInteger(n)) return "";
  const frac = Math.abs(n) % 100;
  const whole = (Math.abs(n) - frac) / 100;
  return `${n < 0 ? "-" : ""}${whole}${frac ? `.${String(frac).padStart(2, "0")}` : ""}`;
};

function newIdempotencyKey(prefix) {
  const rand = typeof crypto !== "undefined" && crypto.randomUUID ? crypto.randomUUID() : String(Date.now()) + Math.random().toString(16).slice(2);
  return `${prefix}-${rand}`;
}

// The offer editor in a pop-up (the pop-up system, owner decision MA3): Escape, Close and Cancel ask first when there
// are unsaved changes; nothing closes while it saves.
function Overlay({ title, onClose, busy, dirty = false, children, footer, wide }) {
  return (
    <Popup size={wide ? "dialog560" : "dialog"} tint="apex" icon="redeem" title={title} eyebrow={<span>Plans and offers</span>} busy={busy} dirty={dirty}
      guard={{ title: "Leave without saving?", text: "Your changes to this offer will be lost. Nothing was saved." }} onClose={onClose} footer={footer}>
      {children}
    </Popup>
  );
}

// ------------------------------------------------------------------ editor
// every amount and limit starts empty (BIZ-7): admin/plans.js
const blank = blankOffer;

export function OfferEditor({ offerId, caps, lookups, onClose, onSaved }) {
  const [f, setF] = useState(offerId ? null : blank());
  const [start, setStart] = useState(offerId ? null : JSON.stringify(blank()));
  const [status, setStatus] = useState("draft");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const set = (patch) => setF((cur) => ({ ...cur, ...patch }));
  const termsLocked = status !== "draft";
  const missing = (req = []) => req.filter((r) => !caps?.[r]);

  useEffect(() => {
    if (!offerId) return;
    rpc("zella_offer_detail", { p_id: offerId }).then((d) => {
      const o = d.offer;
      setStatus(o.status);
      const loaded = {
        name: o.name ?? "", description: o.description ?? "", internal_note: o.internal_note ?? "",
        offer_type: o.offer_type, discount_kind: o.discount_kind, percent: fromHundredths(o.percent_off_bp),
        amount: fromHundredths(o.amount_off_cents), currency: o.currency, duration: o.duration,
        duration_months: String(o.duration_months ?? 3), timezone: o.timezone, start_local: o.start_local ?? "",
        end_local: o.end_local ?? "", max_redemptions: o.max_redemptions == null ? "" : String(o.max_redemptions),
        max_per_business: String(o.max_per_business), code: o.code ?? "", code_case_sensitive: o.code_case_sensitive,
        stackable: o.stackable, channels: o.channels ?? [], match: o.eligibility?.match ?? "all",
        rules: (o.eligibility?.rules ?? []).map((r) => ({ ...r })),
      };
      setF(loaded); setStart(JSON.stringify(loaded));
    }).catch((err) => setError(friendly(err)));
  }, [offerId]);
  // unsaved changes are guarded on navigation, Back, closing the tab and closing the dialog (UX-5)
  const dirty = Boolean(f && start) && JSON.stringify(f) !== start;
  const dirtyRef = useRef(false);
  useEffect(() => { dirtyRef.current = dirty; });
  useEffect(() => addLeaveGuard(() => dirtyRef.current), []);

  if (!f) {
    return <Overlay title="Edit offer" onClose={onClose}>{error ? <p className="owner-form-error" role="alert">{error} Nothing was changed. Close and open it again.</p> : <p className="op-muted" role="status">Loading…</p>}</Overlay>;
  }

  function buildPayload() {
    const words = { name: f.name.trim(), description: f.description.trim(), internal_note: f.internal_note.trim() };
    if (termsLocked) return words;
    const pct = toHundredths(f.percent);
    const cents = toHundredths(f.amount);
    if (f.discount_kind === "percent" && (pct == null || pct < 1 || pct > 10000)) throw new Error("Enter a percentage between 0.01 and 100.");
    if (f.discount_kind === "fixed" && (cents == null || cents < 1)) throw new Error("Enter the amount off, for example 25 or 19.99.");
    const max = f.max_redemptions.trim();
    if (max && !/^\d+$/.test(max)) throw new Error("Total claims must be a whole number, or empty for no limit.");
    if (!/^\d+$/.test(f.max_per_business.trim())) throw new Error("Claims per business must be a whole number.");
    return {
      ...words,
      offer_type: f.offer_type, discount_kind: f.discount_kind,
      percent_off_bp: f.discount_kind === "percent" ? pct : null,
      amount_off_cents: f.discount_kind === "fixed" ? cents : null,
      currency: f.currency, duration: f.duration,
      duration_months: f.duration === "repeating" ? Number(f.duration_months) : null,
      timezone: f.timezone, start_local: f.start_local, end_local: f.end_local,
      max_redemptions: max, max_per_business: f.max_per_business.trim(),
      code: f.code.trim(), code_case_sensitive: f.code_case_sensitive, stackable: f.stackable,
      channels: f.channels,
      eligibility: { match: f.match, rules: f.rules.filter((r) => r.field) },
    };
  }

  async function save(event) {
    event.preventDefault();
    if (busy) return;
    let payload;
    try { payload = buildPayload(); } catch (err) { setError(`${err.message} Nothing was saved.`); return; }
    setBusy(true);
    setError("");
    try {
      const id = await rpc("zella_offer_save", { p_id: offerId, p_data: payload });
      dirtyRef.current = false;
      onSaved(id, offerId ? "Offer saved." : "Draft saved. Submit it when it's ready.");
    } catch (err) {
      setError(saveRefusal(err, friendly(err)));
      setBusy(false);
    }
  }

  const footer = (
    <>
      <CloseButton disabled={busy}>Cancel</CloseButton>
      <span className="zp-sp" />
      {dirty && !busy && <FootNote>Unsaved changes</FootNote>}
      <button type="submit" form="offer-form" className="zp-btn" disabled={busy || !offerReady(f)}>{busy ? <Saving /> : "Save"}</button>
    </>
  );

  return (
    <Overlay title={offerId ? "Edit offer" : "New offer"} onClose={onClose} busy={busy} dirty={dirty} footer={footer} wide>
      <form id="offer-form" className="of-form" onSubmit={save}>
        {termsLocked && (
          <div className="wiz-note">This offer has been submitted, so only its name, description and internal note can change. Businesses keep the terms they claimed.</div>
        )}
        <div className="owner-form-grid">
          <label className="owner-field">
            <span>Name *</span>
            <input value={f.name} maxLength={120} onChange={(e) => set({ name: e.target.value })} placeholder="Spring offer for small businesses" />
          </label>
          <label className="owner-field">
            <span>Type</span>
            <select value={f.offer_type} disabled={termsLocked} onChange={(e) => set({ offer_type: e.target.value })}>
              {TYPES.map(([key, label, req]) => {
                const m = missing(req);
                return <option key={key} value={key} disabled={m.length > 0}>{label}{m.length ? ` (needs ${missingText(m)})` : ""}</option>;
              })}
            </select>
          </label>
          <label className="owner-field wiz-field-full">
            <span>What businesses see</span>
            <textarea rows={2} maxLength={1000} value={f.description} onChange={(e) => set({ description: e.target.value })} placeholder="A short, plain description of the offer." />
          </label>
        </div>

        <fieldset className="of-fieldset" disabled={termsLocked}>
          <legend>Discount</legend>
          <div className="owner-form-grid">
            <label className="owner-field">
              <span>Kind</span>
              <select value={f.discount_kind} onChange={(e) => set({ discount_kind: e.target.value })}>
                <option value="percent">Percentage off</option>
                <option value="fixed">Fixed amount off</option>
              </select>
            </label>
            {f.discount_kind === "percent" ? (
              <label className="owner-field">
                <span>Percent off</span>
                <input inputMode="decimal" value={f.percent} onChange={(e) => set({ percent: e.target.value })} placeholder="10" />
              </label>
            ) : (
              <label className="owner-field">
                <span>Amount off ({f.currency.toUpperCase()})</span>
                <input inputMode="decimal" value={f.amount} onChange={(e) => set({ amount: e.target.value })} placeholder="25.00" />
              </label>
            )}
            <label className="owner-field">
              <span>How long</span>
              <select value={f.duration} onChange={(e) => set({ duration: e.target.value })}>
                <option value="once">The next bill only</option>
                <option value="repeating">A number of months</option>
                <option value="forever">For as long as they stay</option>
              </select>
            </label>
            {f.duration === "repeating" && (
              <label className="owner-field">
                <span>Months</span>
                <input type="number" min={1} max={36} value={f.duration_months} onChange={(e) => set({ duration_months: e.target.value })} />
              </label>
            )}
          </div>
          <p className="op-muted of-hint">Off the plan fee only. A claim is recorded; no offer is taken off any charge yet.</p>
        </fieldset>

        <fieldset className="of-fieldset" disabled={termsLocked}>
          <legend>When</legend>
          <div className="owner-form-grid">
            <label className="owner-field">
              <span>Starts</span>
              <input type="datetime-local" value={f.start_local} onChange={(e) => set({ start_local: e.target.value })} />
            </label>
            <label className="owner-field">
              <span>Ends</span>
              <input type="datetime-local" value={f.end_local} onChange={(e) => set({ end_local: e.target.value })} />
            </label>
            <label className="owner-field">
              <span>Time zone for these times</span>
              <select value={f.timezone} onChange={(e) => set({ timezone: e.target.value })}>
                {(ZONES.includes(f.timezone) ? ZONES : [f.timezone, ...ZONES]).map((z) => <option key={z} value={z}>{z.replace(/_/g, " ")}</option>)}
              </select>
            </label>
          </div>
        </fieldset>

        <fieldset className="of-fieldset" disabled={termsLocked}>
          <legend>Who can get it</legend>
          <EligibilityEditor match={f.match} rules={f.rules} lookups={lookups}
            onChange={(match, rules) => set({ match, rules })} />
        </fieldset>

        <fieldset className="of-fieldset" disabled={termsLocked}>
          <legend>Limits and code</legend>
          <div className="owner-form-grid">
            <label className="owner-field">
              <span>Total claims (empty = no limit)</span>
              <input inputMode="numeric" value={f.max_redemptions} onChange={(e) => set({ max_redemptions: e.target.value })} />
            </label>
            <label className="owner-field">
              <span>Claims per business</span>
              <input inputMode="numeric" value={f.max_per_business} onChange={(e) => set({ max_per_business: e.target.value })} />
            </label>
            <label className="owner-field">
              <span>Promotional code (optional)</span>
              <input value={f.code} maxLength={40} onChange={(e) => set({ code: e.target.value.replace(/[^A-Za-z0-9_-]/g, "") })} placeholder="SPRING25" />
            </label>
            <label className="owner-field of-check">
              <input type="checkbox" checked={f.code_case_sensitive} onChange={(e) => set({ code_case_sensitive: e.target.checked })} />
              <span>Code must match capital letters exactly</span>
            </label>
            <label className="owner-field of-check wiz-field-full">
              <input type="checkbox" checked={f.stackable} onChange={(e) => set({ stackable: e.target.checked })} />
              <span>Can be combined with another offer waiting for the same business</span>
            </label>
          </div>
        </fieldset>

        <fieldset className="of-fieldset" disabled={termsLocked}>
          <legend>Where it appears</legend>
          <div className="of-channel-list">
            {CHANNELS.map(([key, label, hint, req]) => {
              const m = missing(req);
              const on = f.channels.includes(key);
              return (
                <label key={key} className={`of-check ${m.length ? "off" : ""}`}>
                  <input type="checkbox" disabled={m.length > 0} checked={on && !m.length}
                    onChange={(e) => set({ channels: e.target.checked ? [...f.channels, key] : f.channels.filter((c) => c !== key) })} />
                  <span><strong>{label}</strong>{m.length ? ` (not available yet: needs ${missingText(m)})` : hint ? `. ${hint}` : ""}</span>
                </label>
              );
            })}
          </div>
        </fieldset>

        <label className="owner-field">
          <span>Internal note (only Zella Voice admins see this)</span>
          <textarea rows={2} maxLength={2000} value={f.internal_note} onChange={(e) => set({ internal_note: e.target.value })} />
        </label>

        {error && <div className="owner-form-error" role="alert">{error}</div>}
      </form>
    </Overlay>
  );
}

function EligibilityEditor({ match, rules, lookups, onChange }) {
  const update = (i, patch) => onChange(match, rules.map((r, j) => (j === i ? { ...r, ...patch } : r)));
  const remove = (i) => onChange(match, rules.filter((_, j) => j !== i));
  const used = new Set(rules.map((r) => r.field));
  const optionsFor = (field) =>
    field === "industry" ? lookups.industries.map((i) => [i.id, i.name])
      : field === "business" ? lookups.businesses.map((b) => [b.id, b.name])
      : SIMPLE_VALUES[field] ?? null;

  return (
    <div className="of-rules">
      {rules.length === 0 ? (
        <p className="op-muted">Every active business can get this offer. Add a rule to narrow it down.</p>
      ) : (
        <label className="owner-field of-inline">
          <span>A business qualifies when it matches</span>
          <select value={match} onChange={(e) => onChange(e.target.value, rules)}>
            <option value="all">all of these rules</option>
            <option value="any">any of these rules</option>
          </select>
        </label>
      )}
      {rules.map((r, i) => {
        const opts = optionsFor(r.field);
        const values = r.values ?? [];
        return (
          <div key={i} className="of-rule">
            <div className="of-rule-head">
              <strong>{RULE_FIELDS[r.field]}</strong>
              <button type="button" className="op-link" onClick={() => remove(i)}>Remove</button>
            </div>
            {r.field === "first_purchase" || r.field === "never_redeemed" ? (
              <select value={r.value === false ? "no" : "yes"} onChange={(e) => update(i, { value: e.target.value === "yes" })}>
                <option value="yes">Yes</option>
                <option value="no">No</option>
              </select>
            ) : r.field === "country" ? (
              <input value={values.join(", ")} placeholder="US, CA"
                onChange={(e) => update(i, { values: e.target.value.split(",").map((v) => v.trim().toUpperCase()).filter(Boolean) })} />
            ) : (
              <div className="of-value-grid">
                {(opts ?? []).map(([v, label]) => (
                  <label key={v} className="of-check">
                    <input type="checkbox" checked={values.includes(v)}
                      onChange={(e) => update(i, { values: e.target.checked ? [...values, v] : values.filter((x) => x !== v) })} />
                    <span>{label}</span>
                  </label>
                ))}
                {lookups.error && (r.field === "industry" || r.field === "business") ? <span className="op-muted" role="alert">Couldn't load the list: {lookups.error}</span>
                  : opts && opts.length === 0 && <span className="op-muted">Nothing to choose from yet.</span>}
              </div>
            )}
          </div>
        );
      })}
      <select className="of-add-rule" value="" onChange={(e) => {
        const field = e.target.value;
        if (!field) return;
        onChange(match, [...rules, field === "first_purchase" || field === "never_redeemed" ? { field, value: true } : { field, values: [] }]);
      }}>
        <option value="">Add a rule</option>
        {Object.entries(RULE_FIELDS).filter(([k]) => !used.has(k)).map(([k, label]) => <option key={k} value={k}>{label}</option>)}
      </select>
    </div>
  );
}

// ------------------------------------------------------------------ detail
const EVENT_TEXT = {
  created: "Created", edited: "Edited", submit: "Submitted", approve: "Approved", reject: "Sent back to draft",
  pause: "Paused", resume: "Resumed", back_to_draft: "Moved back to draft", archive: "Archived", end_now: "Ended early",
  activated: "Went live", expired: "Ended", activation_failed: "Could not go live", activation_error: "Error while going live",
  expiry_warning: "Ending soon alert sent", claimed: "Claimed", claim_rejected: "Claim refused", claim_confirmed: "Paid",
  claim_reversed: "Refunded or disputed", claim_cancelled: "Claim canceled", claim_lapsed: "Claim released (not paid in time)",
  code_rejected: "Code refused",
};
const REDEMPTION = {
  pending: ["Waiting for payment", "warning"], confirmed: ["Paid", "success"], reversed: ["Refunded", "danger"],
  cancelled: ["Canceled", "neutral"], lapsed: ["Released", "neutral"], failed: ["Failed", "danger"],
};

// The chosen offer, in the desk's right column (or on its own with Back on a phone). Every action is the server's
// (zella_offer_transition, zella_offer_apply_admin, zella_offer_set_redemption) and shows only to a Zella Voice owner.
export function OfferDetail({ offerId, me, isOwner, canManageBilling, lookups, heroAction = null, refresh = 0, onBack, onEdit, onChanged, onOpenBusiness }) {
  const mayChange = isOwner;
  // pause, end and archive stay open to every billing.manage admin; the rest is a Zella Voice owner's
  const mayRun = mayChange || canManageBilling;
  const titleRef = useRef(null);
  // on a phone the list is gone once an offer opens: focus its title so the reader starts here
  const phone = Boolean(onBack);   // once when it opens, not on every render (onBack is a new function each time)
  useEffect(() => { if (phone) titleRef.current?.focus(); }, [phone]);
  const [data, setData] = useState(null);
  const [audience, setAudience] = useState(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");          // a change that was refused or failed
  const [readError, setReadError] = useState("");  // the offer's own read; a read that works never clears `error`
  const [ask, setAsk] = useState(null); // { action, label, needsNote, danger }
  const [note, setNote] = useState("");
  const [applyTo, setApplyTo] = useState("");
  const [applyNote, setApplyNote] = useState("");
  const [confirmApply, setConfirmApply] = useState(false);
  const [claimAsk, setClaimAsk] = useState(null);   // { claim, status }
  const [result, setResult] = useState("");

  // only the newest read writes: one that started before an action's own refresh and answers after it is dropped
  const reads = useRef(0);
  const load = useCallback(async () => {
    const mine = ++reads.current;
    try {
      const d = await rpc("zella_offer_detail", { p_id: offerId });
      if (mine !== reads.current) return;
      setData(d); setReadError("");
      const a = await rpc("zella_offer_audience", { p_id: offerId });
      if (mine !== reads.current) return;
      setAudience(a);
    } catch (err) {
      if (mine !== reads.current) return;
      setReadError(friendly(err));
    }
  }, [offerId]);
  // `refresh` changes after an action in the hero above, so this detail reads the new state too
  useEffect(() => { load(); }, [load, refresh]);

  async function act(action, extraNote) {
    setBusy(true);
    setError("");
    setResult("");
    try {
      const res = await rpc("zella_offer_transition", { p_id: offerId, p_action: action, p_note: extraNote || null });
      if (res && res.ok === false) {
        setError("Fix these first: " + (res.problems ?? []).join(" "));
      } else {
        setResult(`Done. The offer is now ${offerStatus(res?.status).word.toLowerCase()}.`);
      }
      setAsk(null);
      setNote("");
      onChanged();   // the claims card above reloads at once, not after this detail's own reads
      await load();
    } catch (err) {
      setError(saveRefusal(err, friendly(err)));
    } finally {
      setBusy(false);
    }
  }

  async function apply() {
    setBusy(true);
    setError("");
    setResult("");
    try {
      const res = await rpc("zella_offer_apply_admin", { p_offer_id: offerId, p_business_id: applyTo, p_note: applyNote, p_idempotency_key: newIdempotencyKey("admin") });
      // only what the server confirmed; discounts are only recorded today, whatever the payments state (NN-11)
      if (res?.ok) setResult(res.repeat ? "This was already given. Nothing new was recorded." : "Given and recorded. No offer is taken off any charge yet.");
      // one_per_year: the database's own words (one discount a year); anything else in its words too
      else setError(`${res?.message ?? "Couldn't apply this offer"}. Nothing was changed.`.replace("..", "."));
      setApplyTo("");
      setApplyNote("");
      setConfirmApply(false);
      onChanged();   // the claims card above reloads at once, not after this detail's own reads
      await load();
    } catch (err) {
      setError(saveRefusal(err, /OWNER_ONLY/.test(String(err?.message)) ? "Only a Zella Voice owner can give a business a discount." : friendly(err)));
    } finally {
      setBusy(false);
    }
  }

  // a claim's change goes through ClaimDialog: a reason, then a second confirmation (SEC-18)
  async function changeClaim(id, status, why) {
    setBusy(true);
    setError("");
    try {
      await rpc("zella_offer_set_redemption", { p_id: id, p_status: status, p_note: why.trim() });
      setClaimAsk(null);
      setResult(status === "cancelled" ? "Claim canceled. Nothing was charged." : "Reversal recorded. No one was refunded by this.");
      onChanged();   // the claims card above reloads at once, not after this detail's own reads
      await load();
    } catch (err) {
      setError(saveRefusal(err, friendly(err)));
    } finally {
      setBusy(false);
    }
  }

  if (!data) {
    return (
      <section className="sp-preview sp-docpanel pd-panel" role="region" aria-labelledby="pd-offer-title">
        <header className="sp-doc-head">
          {onBack && <button type="button" className="op-back" onClick={onBack}><Icon name="arrow_back" size="sm" />Offers</button>}
          <h2 id="pd-offer-title" tabIndex={-1} ref={titleRef}>Offer</h2>
        </header>
        {readError ? <p className="owner-form-error" role="alert">This offer didn't load. {readError} <button type="button" className="op-link" onClick={load}>Try again</button></p>
          : <p className="op-muted" role="status" aria-busy="true">Loading the offer…</p>}
      </section>
    );
  }
  const o = data.offer;
  const s = o.status;
  const ownSubmission = Boolean(o.submitted_by) && o.submitted_by === me;
  const canApprove = mayChange && s === "pending_approval" && !ownSubmission;
  const OWNER_ACTIONS = new Set(["submit", "approve", "reject", "resume", "back_to_draft"]);
  const actions = [
    s === "draft" && { action: "submit", label: o.needs_approval_now ? "Submit for approval" : "Submit and schedule", primary: true },
    canApprove && { action: "approve", label: "Approve", primary: true },
    canApprove && { action: "reject", label: "Send back", needsNote: true },
    ["scheduled", "active"].includes(s) && { action: "pause", label: "Pause" },
    s === "paused" && { action: "resume", label: "Resume", primary: true },
    ["scheduled", "pending_approval"].includes(s) && { action: "back_to_draft", label: "Back to draft" },
    ["active", "paused", "scheduled"].includes(s) && { action: "end_now", label: "End now", danger: true },
    ["draft", "paused", "expired"].includes(s) && { action: "archive", label: "Archive" },
  ].filter(Boolean).filter((a) => (OWNER_ACTIONS.has(a.action) ? mayChange : mayRun));

  return (
    <section className="sp-preview sp-docpanel pd-panel" role="region" aria-labelledby="pd-offer-title">
      <header className="sp-doc-head">
        {onBack && <button type="button" className="op-back" onClick={onBack}><Icon name="arrow_back" size="sm" />Offers</button>}
        <h2 id="pd-offer-title" tabIndex={-1} ref={titleRef}>{heroAction !== null ? "Terms, claims and history" : o.name}</h2>
      </header>
      <div className="of-detail">
        {heroAction === null && (
          <div className="of-detail-top">
            {statusPill(s)}
            <span className="of-summary">{o.summary}</span>
            {o.code && <span className="of-code">Code {o.code}</span>}
          </div>
        )}
        {o.description && <p>{o.description}</p>}

        <dl className="op-facts">
          <div><dt>Runs</dt><dd>{o.start_local ? `${formatWallTime(o.start_local)} to ${formatWallTime(o.end_local)} (${o.timezone})` : "Not scheduled"}</dd></div>
          <div><dt>Limits</dt><dd>{o.max_redemptions ? `${o.max_redemptions} claims in total` : "No total limit"}, {o.max_per_business} per business{o.stackable ? ", can be combined" : ""}</dd></div>
          <div><dt>Who can get it</dt><dd>{describeEligibility(o.eligibility, lookups)}</dd></div>
          <div><dt>Where</dt><dd>{(o.channels ?? []).map((c) => CHANNELS.find((x) => x[0] === c)?.[1] ?? c).join(", ")}</dd></div>
          <div><dt>Approval</dt><dd>{o.approved_at ? `Approved ${formatDateTime(o.approved_at)}` : o.needs_approval_now ? "Needs a Zella Voice owner's approval" : "Not needed"}</dd></div>
          {audience && <div><dt>Reach today</dt><dd>{audience.eligible} of {audience.total} businesses{audience.missing_size ? ` (${audience.missing_size} have no size set)` : ""}{audience.names?.length ? `: ${audience.names.join(", ")}${audience.eligible > audience.names.length ? "…" : ""}` : ""}</dd></div>}
          {o.internal_note && <div><dt>Internal note</dt><dd>{o.internal_note}</dd></div>}
        </dl>

        {o.problems?.length > 0 && ["draft", "pending_approval", "scheduled", "paused"].includes(s) && (
          <div className="wiz-note">
            <strong>Before this can go live:</strong>
            <ul className="of-list">{o.problems.map((p) => <li key={p}>{p}</li>)}</ul>
          </div>
        )}
        {s === "pending_approval" && ownSubmission && <p className="op-muted">Waiting for another Zella Voice owner to approve this offer.</p>}
        {readError && <p className="owner-form-error" role="alert">The latest refresh of this offer failed ({readError}). It may be out of date. <button type="button" className="op-link" onClick={load}>Try again</button></p>}
        {error && <div className="owner-form-error" role="alert">{error}</div>}
        {result && <div className="owner-form-success" role="status">{result}</div>}

        {(mayChange || actions.length > 0) && (
        <details className="po-fold of-more" open={heroAction === null}>
        <summary>{heroAction === null ? "Actions" : "More actions"}</summary>
        <div className="ic-actions of-actions">
          {mayChange && (
            <button type="button" className="owner-secondary-button" onClick={() => onEdit(offerId)} disabled={busy || s === "archived"}>
              {s === "draft" ? "Edit" : "Edit wording"}
            </button>
          )}
          {actions.filter((a) => a.action !== heroAction).map((a) => (
            <button key={a.action} type="button" disabled={busy}
              className={a.danger ? "owner-secondary-button sp-quiet-danger" : "owner-secondary-button"}
              onClick={() => (a.needsNote || a.danger || a.action === "approve" || a.action === "submit" ? setAsk(a) : act(a.action))}>
              {a.label}
            </button>
          ))}
        </div>
        </details>
        )}

        {ask && mayRun && (
          <div className={`bd-confirm ${ask.danger ? "danger" : ""}`}>
            <h3>{ask.label}?</h3>
            <p>
              {ask.action === "end_now" && "New claims stop immediately. Businesses that already claimed keep their terms."}
              {ask.action === "approve" && `This approves ${o.summary} for ${audience ? `${audience.eligible} business${audience.eligible === 1 ? "" : "es"} today` : "the chosen businesses"}. It goes live at its start time.`}
              {ask.action === "submit" && (o.needs_approval_now
                ? "The terms are then locked and a Zella Voice owner has to approve it."
                : `The terms are then locked. It goes live at its start time and can reach ${audience?.eligible ?? "the chosen"} business${audience?.eligible === 1 ? "" : "es"} today.`)}
              {ask.action === "reject" && "It goes back to draft so it can be changed."}
            </p>
            {ask.needsNote && (
              <label className="owner-field">
                <span>Note *</span>
                <input value={note} onChange={(e) => setNote(e.target.value)} maxLength={300} />
              </label>
            )}
            <div className="ic-actions">
              <button type="button" className="owner-secondary-button" onClick={() => { setAsk(null); setNote(""); }} disabled={busy}>Go back</button>
              <button type="button" className={ask.danger ? "bd-danger-button" : "owner-primary-button"} disabled={busy || (ask.needsNote && !note.trim())}
                onClick={() => act(ask.action, note)}>{busy ? "Working…" : ask.label}</button>
            </div>
          </div>
        )}

        {mayChange && s === "active" && (o.channels ?? []).some((c) => c === "sales" || c === "dashboard") && (
          <div className="wiz-section">
            <div className="wiz-section-head"><div><h3>Give this offer to a business</h3><p>For a business that qualifies but couldn't claim it. For a negotiated price, use the setup discount in the business's setup.</p></div></div>
            {lookups.error && <p className="owner-form-error" role="alert">The list of businesses couldn't be loaded: {lookups.error}</p>}
            <div className="owner-form-grid">
              <label className="owner-field">
                <span>Business</span>
                <select value={applyTo} onChange={(e) => { setApplyTo(e.target.value); setConfirmApply(false); }}>
                  <option value="">Choose</option>
                  {lookups.businesses.map((b) => <option key={b.id} value={b.id}>{b.name}</option>)}
                </select>
              </label>
              <label className="owner-field">
                <span>Note (why)</span>
                <input value={applyNote} onChange={(e) => setApplyNote(e.target.value)} maxLength={500} />
              </label>
            </div>
            {confirmApply ? (
              <div className="bd-confirm" role="group" aria-labelledby="pd-apply-title">
                <h3 id="pd-apply-title">Give {o.name} to {lookups.businesses.find((b) => b.id === applyTo)?.name ?? "this business"}?</h3>
                <p>{o.summary}. The database checks the business still qualifies and records who gave it. No offer is taken off any charge yet.</p>
                <div className="ic-actions">
                  <button type="button" className="owner-secondary-button" onClick={() => setConfirmApply(false)} disabled={busy}>Go back</button>
                  <button type="button" className="owner-primary-button" disabled={busy || !applyTo} onClick={apply}>{busy ? "Giving…" : "Yes, give the offer"}</button>
                </div>
              </div>
            ) : (
              <div className="ic-actions">
                <button type="button" className="owner-secondary-button" disabled={busy || !applyTo} onClick={() => setConfirmApply(true)}>Give offer</button>
              </div>
            )}
          </div>
        )}

        <h3 className="of-h3">Claims ({data.redemptions.length})</h3>
        {data.redemptions.length === 0 ? <p className="op-muted">No business has claimed this offer yet.</p> : (
          <div className="owner-table-wrap" tabIndex={0}>
            <table className="owner-table">
              <thead><tr><th>Business</th><th>Status</th><th>Claimed</th><th>How</th><th /></tr></thead>
              <tbody>
                {data.redemptions.map((r) => {
                  const [label, tone] = REDEMPTION[r.status] ?? [r.status, "neutral"];
                  return (
                    <tr key={r.id}>
                      <td>{onOpenBusiness ? <button type="button" className="op-link" onClick={() => onOpenBusiness(r.business_id)}>{r.business}</button> : r.business}
                        {r.note && <div className="owner-table-secondary">{r.note}</div>}</td>
                      <td><Pill tone={tone}>{label}</Pill>{r.status === "pending" && r.hold_until && <div className="owner-table-secondary">Held until {formatDate(r.hold_until)}</div>}</td>
                      <td>{formatDateTime(r.created_at)}</td>
                      <td>{r.source === "admin" ? "Applied by Zella Voice" : r.source === "code" ? "Code" : "Dashboard"}</td>
                      <td>
                        {mayChange && r.status === "pending" && <button type="button" className="owner-secondary-button" disabled={busy} onClick={() => setClaimAsk({ claim: r, status: "cancelled" })}>Cancel claim</button>}
                        {mayChange && r.status === "confirmed" && <button type="button" className="owner-secondary-button" disabled={busy} onClick={() => setClaimAsk({ claim: r, status: "reversed" })}>Record a reversal</button>}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}

        {claimAsk && (
          <ClaimDialog ask={claimAsk} busy={busy} error={error}
            onClose={() => { if (!busy) { setClaimAsk(null); setError(""); } }}
            onConfirm={(why) => changeClaim(claimAsk.claim.id, claimAsk.status, why)} />
        )}

        <h3 className="of-h3">History</h3>
        <ul className="of-history">
          {data.events.map((e) => (
            <li key={e.id}>
              <span>{EVENT_TEXT[e.kind] ?? e.kind}{e.business ? `, ${e.business}` : ""}{e.detail?.reason ? ` (${humanize(e.detail.reason)})` : ""}{e.detail?.note ? `: ${e.detail.note}` : ""}</span>
              <span className="op-muted">{e.actor ?? "Zella Voice"}, {timeAgo(e.created_at)}</span>
              {e.detail?.problems && <span className="of-problem-line">{e.detail.problems.join(" ")}</span>}
            </li>
          ))}
        </ul>
      </div>
    </section>
  );
}

// Cancel a waiting claim, or record a reversal that already happened at Stripe: a reason first, then a second
// confirmation (SEC-18). A reversal here is a record by hand, not tied to a Stripe event; it never refunds anyone.
function ClaimDialog({ ask, busy, error, onClose, onConfirm }) {
  const [why, setWhy] = useState("");
  const [sure, setSure] = useState(false);
  const reversal = ask.status === "reversed";
  const title = reversal ? "Record a reversal from Stripe" : "Cancel this claim?";
  return (
    <Popup size="dialog" tint={reversal ? "apex" : "danger"} icon={reversal ? "undo" : "cancel"} title={title} eyebrow={<span>{ask.claim.business}</span>} busy={busy}
      dirty={Boolean(why.trim())} onClose={onClose}
      footer={<>
        <CloseButton disabled={busy}>Go back</CloseButton>
        <span className="zp-sp" />
        {sure
          ? <button type="button" className={reversal ? "zp-btn" : "zp-btn danger"} disabled={busy || !why.trim()} onClick={() => onConfirm(why)}>{busy ? <Saving /> : reversal ? "Yes, record reversal" : "Yes, cancel claim"}</button>
          : <button type="button" className="zp-btn ghost" disabled={!why.trim()} onClick={() => setSure(true)}>{reversal ? "Record reversal" : "Cancel claim"}</button>}
      </>}>
      <What danger={!reversal} items={reversal
        ? [["receipt_long", "This records a refund or dispute that already happened at Stripe"], ["money_off", "It doesn't refund anyone"], ["fact_check", "It isn't tied to a Stripe event, so check Stripe first"]]
        : [["redeem", `${ask.claim.business} no longer gets this offer`], ["payments", "Nothing was charged"], ["chat", "Give a reason for the audit record"]]} />
      <Field label="Reason" icon="chat" hint="Kept in the audit record.">
        <textarea data-autofocus rows={3} maxLength={300} value={why} disabled={sure && busy} onChange={(e) => { setWhy(e.target.value); setSure(false); }} />
      </Field>
      {sure && <Alert tone="w" role="status" title={reversal ? "Record this reversal?" : "Cancel this claim?"}>{reversal ? "It stays in the audit record." : "This can't be undone."}</Alert>}
      {error && <Alert tone="d" title="Not saved">{error}</Alert>}
    </Popup>
  );
}

function describeEligibility(el, lookups) {
  const rules = el?.rules ?? [];
  if (!rules.length) return "Every active business";
  const nameOf = (field, v) =>
    field === "industry" ? lookups.industries.find((i) => i.id === v)?.name ?? "an industry"
      : field === "business" ? lookups.businesses.find((b) => b.id === v)?.name ?? "a business"
      : (SIMPLE_VALUES[field] ?? []).find(([k]) => k === v)?.[1] ?? v;
  const parts = rules.map((r) =>
    r.field === "first_purchase" || r.field === "never_redeemed"
      ? `${RULE_FIELDS[r.field].toLowerCase()}: ${r.value ? "yes" : "no"}`
      : `${RULE_FIELDS[r.field]?.toLowerCase() ?? r.field}: ${(r.values ?? []).map((v) => nameOf(r.field, v)).join(" or ")}`);
  return parts.join(el.match === "any" ? "; or " : "; and ");
}
