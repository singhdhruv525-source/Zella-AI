import { useCallback, useEffect, useRef, useState } from "react";
import { Icon } from "./BusinessUI";
import { CloseButton, FootNote, Popup, Saving } from "./ui/Popup";
import { Alert, Field, What } from "./ui/PopupParts";
import "./OwnerPages.css";
import "./admin/spaces/spaces.css";
import "./PlansPage.css";
import { supabase } from "./supabase";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { Pill } from "./OwnerOverview";
import { formatDate, formatDateTime, timeAgo } from "./ownerFormat";
import { formatWallTime } from "./lib/format";
import { humanize } from "./copy/labels";
import { statValueClass } from "./admin/adminOps";
import { dayRangeOf, pickedRange, viewerZone } from "./lib/time";
import { useZones } from "./lib/useZones";
import { useZoneDay } from "./lib/useZoneDay";
import { latestOnly } from "./lib/latest";
import { isUnknownAction } from "./businessList.js";
import { AreaTop } from "./admin/PlansHome";
import { NewOffer, OfferCards, OfferTop, PaymentsNote } from "./admin/OffersDesk";
import { copyStart, offerFromDetail, offerValue, stateAction } from "./admin/offersDesk.js";
import { addLeaveGuard } from "./router";
import { decimalText, moneyText } from "./lib/money.js";
import { blankOffer, offerReady, offerCountsFrom, offerViews, paymentsState, readAllOffers, readOfferRules, chipMove, deskState, offerCountText, offerCounts, offerRows, offerStatus, saveRefusal } from "./admin/plans.js";
import { isPlatformOwner } from "./lib/platformOwner.js";

// Offers & Promotions. Every rule (eligibility, limits, approvals, start and end) is enforced in the
// database; this page only asks for changes and shows what the database decided.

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
// exactly from integer cents (lib/money.js); a value that can't be trusted says so, never $0
const money = (cents, currency = "usd") => moneyText(cents, String(currency).toUpperCase());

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

// ------------------------------------------------------------------ page
// The Offers desk (admin redesign page 5): a slim head, chips with exact counts, the offers on the left and the chosen
// one beside them at 1100 px and wider, or on its own with Back on a phone. Nothing is chosen until the admin chooses.
// The list reads offers_page once the server has it (branch claude/plans-backend) and zella_offers_list until then.
const TABS = ["Offers", "Automation rules", "Monitoring", "Reports"];

export default function OffersPage({ onOpenBusiness }) {
  const [tab, setTab] = useState("Offers");
  const [list, setList] = useState(null);
  const [lookups, setLookups] = useState({ businesses: [], industries: [] });
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);
  const [editing, setEditing] = useState(null);
  const [openId, setOpenId] = useState(null);
  const [notice, setNotice] = useState("");
  const [view, setView] = useState(0);   // which 1,000 offers: offers past 1,000 are reached with Previous and Next
  const legacy = useRef(false);   // this server has no offers_page: zella_offers_list from now on
  const request = useRef(0);

  const load = useCallback(async () => {
    const mine = ++request.current;
    setLoading(true);
    try {
      let next = null;
      if (!legacy.current) {
        // null: this server's database hasn't got offers_page yet (docs/admin/PLANS_BACKEND.md)
        // every page of 100, so no offer is out of reach (admin/plans.js readAllOffers)
        try { next = await readAllOffers((page, size) => callOwnerFunction("offers_page", { status: "all", page, size }), { view }); }
        catch (err) { if (!isUnknownAction(err)) throw err; }
        if (!next) {
          // only the latest refresh may switch to the older read: an earlier one can still say "unavailable"
          if (mine !== request.current) return;
          legacy.current = true;
        }
      }
      if (!next) next = await rpc("zella_offers_list");
      // an answer without a list of offers is an error, never "no offers"
      if (!next || !Array.isArray(next.offers)) throw new Error("Offers didn't load. Try again.");
      if (mine !== request.current) return;
      setList(next); setError("");
    } catch (err) {
      if (mine !== request.current) return;
      // keep what was shown before (stale); with nothing shown yet, the list is an error, never "no offers"
      setError(friendly(err));
    } finally {
      if (mine === request.current) setLoading(false);
    }
  }, [view]);

  // who is signed in: a Zella Voice owner creates and changes offers; billing.manage may pause, end and archive
  const [meAdmin, setMeAdmin] = useState(null);
  const [userId, setUserId] = useState(null);
  useEffect(() => {
    let live = true;
    callOwnerFunction("me_admin").then((m) => live && setMeAdmin(m)).catch(() => live && setMeAdmin(null));
    supabase.auth.getSession().then(({ data }) => live && setUserId(data?.session?.user?.id ?? null)).catch(() => {});
    return () => { live = false; };
  }, []);

  useEffect(() => {
    load();
    callOwnerFunction("dashboard_data")
      .then((d) => setLookups({
        businesses: (d.businesses ?? []).map((b) => ({ id: b.id, name: b.name })).sort((a, b) => a.name.localeCompare(b.name)),
        industries: (d.industries ?? []).map((i) => ({ id: i.id, name: i.name })),
      }))
      .catch((err) => setLookups((l) => ({ ...l, error: friendly(err) })));
  }, [load]);

  const all = list?.offers ?? null;
  const counts = list?.totals ? offerCountsFrom(list.totals) : offerCounts(all ?? []);
  const rows = all ? offerRows(all, "all") : null;
  const codes = (all ?? []).map((o) => o.code).filter(Boolean);
  const newOffer = editing && !editing.id ? editing : null;
  const state = deskState({ rows, error, loading });
  const caps = list?.capabilities ?? {};
  // on, off or unknown: "off" only when the server said so (UX-1, NN-11)
  // after a failed refresh the last answer may be old: unknown on every tab, never the old on or off
  const payments = paymentsState(caps.billing, { stale: Boolean(error) });
  const views = offerViews(list ?? {});
  // BIL-1: creating, approving and changing offers is a Zella Voice owner's; the server refuses anyone else too
  const isOwner = list?.is_owner === true || isPlatformOwner(meAdmin);
  const canManageBilling = isOwner || Boolean(meAdmin?.permissions?.includes("billing.manage"));
  // an offer opened by id (Monitoring, a save) that isn't among the offers loaded: read by id, never a placeholder
  const listed = openId ? (rows?.find((r) => r.id === openId) ?? null) : null;
  const [byId, setById] = useState(null);   // { id, attempt, row, error }: the answer to the latest read by id
  const [byIdTry, setByIdTry] = useState(0);
  // counts up after a change to the open offer: it is read again, the last answer staying on screen meanwhile
  const [byIdTick, setByIdTick] = useState(0);
  const isListed = Boolean(listed);
  useEffect(() => {
    // zella_offer_detail reads by id on its own, so a failed or loading list doesn't stop it
    if (!openId || isListed) return undefined;
    let live = true;
    const done = (row, err) => live && setById((was) => (
      // a refresh that failed keeps the offer it had (the error shows only when there is nothing to show)
      !row && was?.id === openId && was.attempt === byIdTry && was.row ? was : { id: openId, attempt: byIdTry, row, error: row ? "" : err }));
    rpc("zella_offer_detail", { p_id: openId }).then((d) => done(offerFromDetail(d), "This offer didn't load.")).catch((err) => done(null, friendly(err)));
    return () => { live = false; };
  }, [openId, isListed, byIdTry, byIdTick]);
  // only the answer for this offer and this attempt; anything else is still loading
  const fromId = !listed && byId?.id === openId && byId.attempt === byIdTry ? byId : null;
  const shown = listed ?? (fromId?.row ? { id: openId, name: fromId.row.name, offer: fromId.row } : null);
  const noticeRef = useRef(null);
  // keyboard focus: the offer's heading when it opens; on Back the card it was opened from, else the Offers heading
  const detailHead = useRef(null);
  const offersHead = useRef(null);
  const focusTo = useRef(null);   // "detail", or the id of the card to return to
  useEffect(() => {
    const f = focusTo.current;
    if (!f) return;
    if (f === "detail") { if (!detailHead.current || (!shown && !fromId?.error)) return; detailHead.current.focus(); }
    else {
      const card = [...document.querySelectorAll("[data-offer-open]")].find((el) => el.getAttribute("data-offer-open") === f);
      const to = card ?? offersHead.current;
      if (!to) return;
      to.focus();
    }
    focusTo.current = null;
  });
  const openOffer = (id) => { focusTo.current = "detail"; setOpenId(id); window.scrollTo?.(0, 0); };
  const back = () => { focusTo.current = openId; setOpenId(null); };
  // a hero action (OfferTop) also refreshes the lower detail, which keeps its own form state; a claim given, canceled
  // or reversed in the lower detail reloads the hero's claims card; either change reads an offer opened by id again
  const [detailTick, setDetailTick] = useState(0);
  const [claimsTick, setClaimsTick] = useState(0);
  const tabKeys = (e) => {
    const to = chipMove(TABS.indexOf(tab), TABS.length, e.key === "ArrowUp" || e.key === "ArrowDown" ? "" : e.key);
    if (to === null) return;
    e.preventDefault();
    setTab(TABS[to]);
    e.currentTarget.querySelectorAll('[role="tab"]')[to]?.focus();
  };
  const say = (msg) => { setNotice(msg); requestAnimationFrame(() => noticeRef.current?.focus()); };

  return (
    <section className="owner-page sp-vdesk pd-page">
      <div className="sp-bpage-head sp-vdesk-head">
        <div className="sp-vdesk-title">
          <h1 className="sp-bpage-title">Plans and offers</h1>
          <span className="op-muted" aria-live="polite">{all ? `Offers: ${offerCountText(all, { total: list?.total, waiting: list?.totals?.pending_approval, from: list?.from })}` : "Offers"}</span>
        </div>
        <div className="pd-head-actions">
          <button type="button" className="owner-secondary-button" onClick={load} disabled={loading}>
            <Icon name="refresh" size="sm" />{loading ? "Loading…" : "Refresh"}
          </button>
        </div>
      </div>

      {/* the one payments line, from the server's switch (zella_offer_capabilities) */}
      {list && tab !== "Offers" && <PaymentsNote state={payments} />}

      {list && !isOwner && <p className="op-muted pd-note">Only a Zella Voice owner can create, approve or change offers. You can see them here.</p>}
      {notice && <div className="ic-notice op-gap" role="status" tabIndex={-1} ref={noticeRef}>{notice}</div>}

      <div className="op-tabs op-gap pd-tabs" role="tablist" aria-label="Offers" onKeyDown={tabKeys}>
        {TABS.map((name) => (
          <button key={name} type="button" role="tab" aria-selected={tab === name} tabIndex={tab === name ? 0 : -1} className={tab === name ? "active" : ""} onClick={() => setTab(name)}>
            {name}{name === "Offers" && counts.pending_approval ? ` (${counts.pending_approval} to approve)` : ""}
          </button>
        ))}
      </div>

      {/* a new offer stays mounted while another tab shows, so what was typed is there on return; leaving the page
          still asks first (addLeaveGuard in NewOffer) */}
      {newOffer && isOwner && (
        <div hidden={tab !== "Offers" || Boolean(openId)}>
          <NewOffer taken={codes} start={newOffer.start} onCancel={() => setEditing(null)}
            onCreated={async (id, msg) => { setEditing(null); say(msg); await load(); setOpenId(id); }} />
        </div>
      )}
      {tab === "Offers" && (
        // an offer opened while a new one is being written (from Monitoring, say) shows; the draft stays mounted, hidden,
        // and is back after Back to all offers
        newOffer && isOwner && !openId ? null : shown ? (
          <div className="po-stack">
            <AreaTop title={shown.name} sub={`${offerValue(shown.offer).big} ${offerValue(shown.offer).on}`.trim()} headingRef={detailHead}>
              <button type="button" className="po-link" onClick={back}>Back to all offers</button>
            </AreaTop>
            <OfferTop key={shown.id} row={shown.offer} me={list?.me ?? userId} isOwner={isOwner} canManage={canManageBilling} payments={payments}
              refresh={claimsTick}
              onChanged={() => { load(); setDetailTick((n) => n + 1); setByIdTick((n) => n + 1); }}
              onCopy={(o) => (newOffer ? say("Finish or cancel the new offer you started first. Nothing was changed.") : (setOpenId(null), setEditing({ start: copyStart(o) })))} />
            <OfferDetail
              key={`d-${shown.id}`}
              offerId={shown.id}
              me={list?.me ?? userId}
              isOwner={isOwner}
              canManageBilling={canManageBilling}
              lookups={lookups}
              onBack={null}
              refresh={detailTick}
              heroAction={stateAction(shown.offer, { isOwner, canManage: canManageBilling })?.action ?? ""}
              onEdit={(id) => setEditing({ id })}
              onChanged={() => { load(); setClaimsTick((n) => n + 1); setByIdTick((n) => n + 1); }}
              onOpenBusiness={onOpenBusiness}
            />
          </div>
        ) : openId ? (
          <div className="po-stack">
            <AreaTop title="Offer" headingRef={detailHead}>
              <button type="button" className="po-link" onClick={back}>Back to all offers</button>
            </AreaTop>
            {fromId?.error ? (
              <div className="owner-empty-state" role="alert">
                <strong>This offer isn't available</strong>
                <p>{fromId.error} Nothing was changed.</p>
                <button type="button" className="owner-secondary-button" onClick={() => setByIdTry((n) => n + 1)}>Try again</button>
              </div>
            ) : <div className="owner-empty-state" role="status" aria-busy="true"><strong>Loading the offer…</strong></div>}
          </div>
        ) : (
          <div className="po-stack">
            <AreaTop title="Offers" sub="Promotions for many businesses. One discount a year each." headingRef={offersHead}>
              {isOwner && (
                <button type="button" className="owner-primary-button" onClick={() => setEditing({})}><Icon name="add" size="sm" />New offer</button>
              )}
            </AreaTop>
            {list && <PaymentsNote state={payments} />}
            {state === "stale" && (
              <div className="ic-warning" role="status">
                <span>The latest refresh failed ({error}). Showing offers from before; they may be out of date.</span>
                <button type="button" className="owner-secondary-button" onClick={load} disabled={loading}>Try again</button>
              </div>
            )}
            {state === "loading" ? <div className="owner-empty-state" role="status" aria-busy="true"><strong>Loading offers…</strong></div>
              : state === "error" ? (
                <div className="owner-empty-state" role="alert">
                  <strong>Offers didn't load</strong>
                  <p>{error} Nothing was changed.</p>
                  <button type="button" className="owner-secondary-button" onClick={load} disabled={loading}>Try again</button>
                </div>
              ) : !all.length ? (
                <div className="owner-empty-state">
                  <strong>No offers yet</strong>
                  <p>An offer is a promotion for many businesses: money off the plan fee, claimed in the dashboard or with a code.</p>
                </div>
              ) : <OfferCards offers={all} onOpen={openOffer} />}
            {views && (
              <div className="sp-desk-foot">
                <span>{offerCountText(all, { total: list.total, from: list.from, waiting: 0 })}</span>
                <div className="bl-pager">
                  <button type="button" className="owner-secondary-button" disabled={loading || views.previous === null} onClick={() => setView(views.previous)}>Previous</button>
                  <button type="button" className="owner-secondary-button" disabled={loading || views.next === null} onClick={() => setView(views.next)}>Next</button>
                </div>
              </div>
            )}
          </div>
        )
      )}

      {tab === "Automation rules" && <RulesTab onChanged={load} />}
      {tab === "Monitoring" && <MonitorTab onOpenOffer={(id) => { setTab("Offers"); openOffer(id); }} />}
      {tab === "Reports" && <ReportsTab payments={payments} />}

      {editing?.id && isOwner && (
        <OfferEditor
          offerId={editing.id}
          caps={caps}
          lookups={lookups}
          onClose={() => setEditing(null)}
          onSaved={async (id, msg) => { setEditing(null); say(msg); await load(); setOpenId(id); }}
        />
      )}
    </section>
  );
}

// ------------------------------------------------------------------ editor
// every amount and limit starts empty (BIZ-7): admin/plans.js
const blank = blankOffer;

function OfferEditor({ offerId, caps, lookups, onClose, onSaved }) {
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
        end_local: o.end_local ?? "", max_redemptions: o.max_redemptions === null ? "" : String(o.max_redemptions),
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
    if (f.discount_kind === "percent" && (pct === null || pct < 1 || pct > 10000)) throw new Error("Enter a percentage between 0.01 and 100.");
    if (f.discount_kind === "fixed" && (cents === null || cents < 1)) throw new Error("Enter the amount off, for example 25 or 19.99.");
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
function OfferDetail({ offerId, me, isOwner, canManageBilling, lookups, heroAction = null, refresh = 0, onBack, onEdit, onChanged, onOpenBusiness }) {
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

// ------------------------------------------------------------------ automation rules
const RULES = {
  auto_activate: ["Start offers on time", "Scheduled offers go live at their start time, after a last check that they're valid.", []],
  auto_expire: ["End offers on time", "Offers stop taking claims at their end time. Claims already made keep their terms.", []],
  approval_thresholds: ["Approval for big offers", "Offers above these limits need a Zella Voice owner's approval before they can go live.", [["percent_bp", "Percent off at or above (in hundredths of a percent, 3000 = 30%)"], ["amount_cents", "Amount off at or above (in cents, 10000 = $100)"], ["max_redemptions", "Total claims above"]]],
  claim_hold: ["Release unpaid claims", "A claim that isn't paid within this many days is released, so it stops counting toward limits.", [["days", "Days to hold a claim"]]],
  expiry_warning: ["Ending soon alert", "Alerts Zella Voice admins before an offer ends.", [["days_before", "Days before the end"]]],
  limit_warning: ["Limit nearly reached", "Alerts Zella Voice admins when this share of the claims has been used.", [["percent", "Percent used"]]],
  unusual_activity: ["Unusual claims", "Alerts Zella Voice admins when an offer gets this many claims in one hour.", [["claims_per_hour", "Claims in one hour"]]],
  completion_report: ["Offer ended summary", "When an offer ends, admins get its claims, payments and what's still waiting.", []],
  abandoned_checkout: ["Abandoned checkout reminder", "Remind a business that started checkout but didn't finish.", [["delay_hours", "Wait (hours)"], ["max_reminders", "Most reminders"]]],
  intro_renewal: ["Introductory price renewal", "Move a business from its introductory price to the agreed renewal price.", []],
  referral: ["Referral rewards", "Reward a business when someone they referred pays for the first time.", []],
  win_back: ["Win back offers", "Offer former customers a way back, within consent and contact limits.", [["inactive_days", "Days since they left"], ["max_contacts", "Most contacts"]]],
  promo_email: ["Promotional emails", "Email eligible business owners about an offer.", []],
};

function ruleState(r, lastRun) {
  if (r.missing?.length) return ["Unavailable", "neutral"];
  if (!r.enabled) return ["Paused", "warning"];
  if (["auto_activate", "auto_expire"].includes(r.key) && lastRun?.status === "failed") return ["Failed", "danger"];
  return ["Active", "success"];
}

export function RulesTab({ onChanged }) {
  const [data, setData] = useState(null);
  const [edit, setEdit] = useState({});
  const [busy, setBusy] = useState("");
  const [error, setError] = useState("");          // a save or run that failed
  const [loadError, setLoadError] = useState("");  // the settings read; cleared by a read that works
  const [msg, setMsg] = useState("");

  const load = useCallback(async () => {
    try { setData(readOfferRules(await rpc("zella_offer_rules_list"))); setLoadError(""); } catch (err) { setLoadError(friendly(err)); }
  }, []);
  useEffect(() => { load(); }, [load]);

  async function save(r, enabled) {
    setBusy(r.key);
    setError("");
    setMsg("");
    try {
      const cfg = {};
      for (const [k] of RULES[r.key]?.[2] ?? []) {
        const v = edit[r.key]?.[k];
        if (v !== undefined) {
          if (!/^\d+$/.test(String(v).trim())) throw new Error("BAD_CONFIG");
          cfg[k] = Number(v);
        }
      }
      await rpc("zella_offer_rule_save", { p_key: r.key, p_enabled: enabled, p_config: cfg });
      setEdit((e) => ({ ...e, [r.key]: undefined }));
      setMsg("Saved.");
      await load();
      onChanged();
    } catch (err) {
      setError(friendly(err));
    } finally {
      setBusy("");
    }
  }

  async function runNow() {
    setBusy("run");
    setError("");
    setMsg("");
    try {
      const res = await rpc("zella_offer_retry");
      setMsg(res.status === "skipped" ? "Another run was already in progress." : `Checked. ${res.changed} offer${res.changed === 1 ? "" : "s"} changed, ${res.lapsed} unpaid claim${res.lapsed === 1 ? "" : "s"} released.`);
      await load();
      onChanged();
    } catch (err) {
      setError(friendly(err));
    } finally {
      setBusy("");
    }
  }

  if (!data) {
    return loadError
      ? <div className="owner-empty-state op-gap" role="alert"><strong>Offer settings didn't load</strong><p>{loadError} Nothing was changed.</p><button type="button" className="owner-secondary-button" onClick={load}>Try again</button></div>
      : <div className="owner-empty-state op-gap" role="status" aria-busy="true"><strong>Loading offer settings…</strong></div>;
  }

  return (
    <div className="op-gap">
      <div className={data.scheduler_on ? "owner-form-success" : "wiz-note"}>
        {data.scheduler_on
          ? `The schedule runs every 5 minutes. Last run ${data.last_run ? timeAgo(data.last_run.started_at) : "not yet"}.`
          : "The automatic schedule isn't switched on yet (it starts at go live). Until then, offers go live and end when you press Run now, when an admin changes an offer, or when someone tries to claim one after it has ended."}
        {" "}<button type="button" className="op-link" onClick={runNow} disabled={busy === "run"}>{busy === "run" ? "Running…" : "Run now"}</button>
      </div>
      {!data.is_owner && <p className="op-muted">Only a Zella Voice owner can change these rules.</p>}
      {loadError && <div className="owner-form-error" role="alert">The latest refresh of these settings failed ({loadError}). They may be out of date. <button type="button" className="op-link" onClick={load}>Try again</button></div>}
      {error && <div className="owner-form-error" role="alert">{error}</div>}
      {msg && <div className="owner-form-success" role="status">{msg}</div>}

      {!(data.rules ?? []).length && (
        <div className="owner-empty-state" role="status"><strong>No offer settings found</strong><p>No offer settings found. Nothing was changed. Reload, and if this stays empty, report it.</p></div>
      )}
      <div className="of-rule-grid">
        {(data.rules ?? []).map((r) => {
          const [title, text, fields] = RULES[r.key] ?? [r.key, "", []];
          const [label, tone] = ruleState(r, data.last_run);
          const unavailable = r.missing?.length > 0;
          return (
            <section key={r.key} className="owner-panel of-rule-card">
              <div className="of-rule-card-head">
                <h3>{title}</h3>
                <Pill tone={tone}>{label}</Pill>
              </div>
              <p>{text}</p>
              {unavailable && <p className="op-muted">Needs {missingText(r.missing)}.</p>}
              {fields.length > 0 && (
                <div className="of-rule-fields">
                  {fields.map(([k, lab]) => (
                    <label key={k} className="owner-field">
                      <span>{lab}</span>
                      <input inputMode="numeric" disabled={!data.is_owner || unavailable}
                        value={edit[r.key]?.[k] ?? String(r.config?.[k] ?? "")}
                        onChange={(e) => setEdit((cur) => ({ ...cur, [r.key]: { ...(cur[r.key] ?? {}), [k]: e.target.value } }))} />
                    </label>
                  ))}
                </div>
              )}
              {data.is_owner && !unavailable && (
                <div className="ic-actions">
                  {edit[r.key] && <button type="button" className="owner-primary-button op-small" disabled={busy === r.key} onClick={() => save(r, r.enabled)}>Save settings</button>}
                  <button type="button" className="owner-secondary-button op-small" disabled={busy === r.key} onClick={() => save(r, !r.enabled)}>
                    {r.enabled ? "Pause" : "Turn on"}
                  </button>
                </div>
              )}
              {r.updated_by && <p className="op-muted of-small">Changed by {r.updated_by}, {timeAgo(r.updated_at)}</p>}
            </section>
          );
        })}
      </div>
    </div>
  );
}

// ------------------------------------------------------------------ monitoring
const REASON = {
  not_found: "Wrong or unknown code", paused: "Offer paused", expired: "Offer ended", not_started: "Not started yet",
  not_available_here: "Not offered there", code_required: "Needed a code", not_eligible: "Business didn't qualify",
  already_claimed: "Already claimed", limit_reached: "Limit reached", cannot_combine: "Couldn't be combined",
  too_many_attempts: "Too many code tries",
};

export function MonitorTab({ onOpenOffer }) {
  const [filter, setFilter] = useState("all");
  const [data, setData] = useState(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  const load = useCallback(async () => {
    try { setData(await rpc("zella_offer_monitor", { p_filter: filter, p_limit: 100 })); } catch (err) { setError(friendly(err)); }
  }, [filter]);
  useEffect(() => { load(); }, [load]);

  async function retry() {
    setBusy(true);
    setError("");
    try { await rpc("zella_offer_retry"); await load(); } catch (err) { setError(friendly(err)); } finally { setBusy(false); }
  }

  return (
    <div className="op-gap">
      <div className="of-filters">
        {[["all", "All runs"], ["failed", "Failed"], ["succeeded", "Succeeded"], ["retried", "Retried"], ["pending", "Running"]].map(([k, l]) => (
          <button key={k} type="button" className={`of-chip ${filter === k ? "on" : ""}`} onClick={() => setFilter(k)}>{l}</button>
        ))}
        <button type="button" className="owner-secondary-button op-small" onClick={retry} disabled={busy}>{busy ? "Trying again…" : "Try again now"}</button>
      </div>
      {error && <div className="owner-form-error op-gap" role="alert">{error}</div>}
      {!data ? <div className="owner-loading op-gap">Loading…</div> : (
        <>
          {data.failures.length > 0 && (
            <div className="owner-panel op-gap of-pad">
              <h3>Offers that couldn't go live</h3>
              <ul className="of-history">
                {data.failures.map((f) => (
                  <li key={f.id}>
                    <span><button type="button" className="op-link" onClick={() => onOpenOffer(f.offer_id)}>{f.offer ?? "Offer"}</button></span>
                    <span className="of-problem-line">{(f.detail?.problems ?? [f.detail?.error]).filter(Boolean).join(" ")}</span>
                    <span className="op-muted">{timeAgo(f.created_at)}</span>
                  </li>
                ))}
              </ul>
            </div>
          )}

          <div className="owner-table-wrap op-gap" tabIndex={0}>
            <table className="owner-table">
              <thead><tr><th>Job</th><th>Started by</th><th>When</th><th>Status</th><th>Changed</th><th>Problem</th></tr></thead>
              <tbody>
                {data.runs.length === 0 && <tr><td colSpan={6} className="op-muted">No runs yet.</td></tr>}
                {data.runs.map((r) => (
                  <tr key={r.id}>
                    <td>Offer schedule</td>
                    <td>{r.trigger === "schedule" ? "Schedule" : r.trigger === "retry" ? `Retry (${r.started_by ?? "admin"})` : r.started_by ?? "Admin"}</td>
                    <td>{formatDateTime(r.started_at)}</td>
                    <td><Pill tone={r.status === "succeeded" ? "success" : r.status === "skipped" ? "neutral" : r.status === "running" ? "info" : "danger"}>{r.status}</Pill></td>
                    <td>{r.processed}{r.failures ? `, ${r.failures} failed` : ""}</td>
                    <td className="owner-table-secondary">{r.error ?? ""}</td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>

          <div className="owner-panel op-gap of-pad">
            <h3>Refused claims, last 7 days</h3>
            {data.rejections.length === 0 ? <p className="op-muted">None.</p> : (
              <ul className="of-history">
                {data.rejections.map((r) => <li key={r.reason}><span>{REASON[r.reason] ?? r.reason}</span><span>{r.count}</span></li>)}
              </ul>
            )}
          </div>
        </>
      )}
    </div>
  );
}

// ------------------------------------------------------------------ reports
// the platform admin's report days are the viewer's own (their profile's zone, else the device's; AA23), whole days
// from local midnight to local midnight (F24). The report follows that zone: when the profile's zone loads after the tab
// opened, the untouched default days and the day bounds are rebuilt in it (a picked day stays as picked).
// `payments` is "on", "off" or "unknown"; money shows only when on, and "off" only when the server said so
export function ReportsTab({ payments = "unknown" }) {
  const paymentsOn = payments === "on";
  const notShown = payments === "off" ? "Payments are off" : "Not shown";
  useZones();
  const zone = viewerZone();
  const today = useZoneDay(zone);   // today on that zone's clock, again at its midnight and when the zone changes
  const [picked, setPicked] = useState({});
  const { from, to } = pickedRange(today, 30, picked);
  const setFrom = (v) => setPicked((p) => ({ ...p, from: v }));
  const setTo = (v) => setPicked((p) => ({ ...p, to: v }));
  // data is kept with the dates and zone it was asked for: while a newer request is out, or after it failed, the
  // figures on screen are marked as for the earlier dates, and the CSV waits; a late answer for earlier dates is dropped
  const [report, setReport] = useState({ data: null, key: "" });
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [seq] = useState(latestOnly);
  const key = `${from}|${to}|${zone}`;
  const data = report.data;
  const stale = Boolean(data) && (loading || report.key !== key);

  const load = useCallback(async () => {
    const t = seq.ticket();
    setError(""); setLoading(true);
    try {
      const next = await rpc("zella_offer_report", dayRangeOf(from, to, zone));
      if (seq.isLatest(t)) setReport({ data: next, key: `${from}|${to}|${zone}` });
    } catch (err) {
      if (seq.isLatest(t)) setError(friendly(err));
    } finally {
      if (seq.isLatest(t)) setLoading(false);
    }
  }, [from, to, zone, seq]);   // the day bounds are in zone: a new zone is a new request
  useEffect(() => { load(); }, [load]);

  function exportCsv() {
    const rows = [["Offer", "Claims", "Paid", "Gross paid", "Discount recorded, not taken off a charge"],
      ...(data?.by_offer ?? []).map((r) => [r.offer_name, r.claims, r.paid, decimalText(r.gross_paid_cents, reportCurrency), decimalText(r.discount_cents, reportCurrency)])];
    const csv = rows.map((r) => r.map((c) => `"${String(c).replace(/"/g, '""')}"`).join(",")).join("\n");
    const url = URL.createObjectURL(new Blob([csv], { type: "text/csv" }));
    const a = document.createElement("a");
    a.href = url;
    a.download = `zella-voice-offers-${from}-to-${to}.csv`;
    a.click();
    URL.revokeObjectURL(url);
  }

  const t = data?.totals;
  // the report's amounts are in its own currency when it says one; offers are priced in US dollars today
  const reportCurrency = String(data?.currency ?? "USD").toUpperCase();
  const rate = t && t.claims > 0 ? `${Math.round((t.paid / t.claims) * 100)}%` : "Not enough claims";

  return (
    <div className="op-gap">
      <div className="of-filters">
        <label className="owner-field of-inline"><span>From</span><input type="date" value={from} onChange={(e) => setFrom(e.target.value)} /></label>
        <label className="owner-field of-inline"><span>To</span><input type="date" value={to} onChange={(e) => setTo(e.target.value)} /></label>
        <button type="button" className="owner-secondary-button op-small" onClick={exportCsv} disabled={stale || !data?.by_offer?.length}>Download CSV</button>
      </div>
      {error && <div className="owner-form-error op-gap" role="alert">{error}</div>}
      {stale && <p className="op-muted op-gap of-small" role="status">{loading ? "Updating for the dates above." : "Not updated."} The figures below are for the earlier dates.</p>}
      {t && (
        <>
          <div className="owner-stat-grid op-gap">
            <Stat label="Claims" value={t.claims} note={`${t.pending} waiting for payment`} />
            <Stat label="Paid" value={t.paid} note={`Claim to paid: ${rate}`} />
            {paymentsOn ? (
              <>
                <Stat label="Gross paid" value={money(t.gross_paid_cents, reportCurrency)} note={t.refunded_cents ? `${money(t.refunded_cents, reportCurrency)} refunded` : "Payments that confirmed a claim"} />
                <Stat label="Discount recorded" value={money(t.discount_cents, reportCurrency)} note={t.discount_unknown ? `${t.discount_unknown.toLocaleString("en-US")} paid ${t.discount_unknown === 1 ? "claim" : "claims"} without a known plan price` : "On paid claims. Not taken off any charge yet."} />
              </>
            ) : payments === "off" ? <Stat label="Money" value="Payments are off" note="Payments are off, so there's nothing to report yet." />
              : <Stat label="Money" value="Not shown" note="Whether payments are on didn't load, so amounts aren't shown. Refresh the page to check." />}
          </div>
          <p className="op-muted op-gap of-small">
            Claims are counted by the day they were made. "Paid" means a verified Stripe payment confirmed the claim.
            Each payment counts once. Offer views aren't tracked, so there is no view to claim rate.
          </p>
          <div className="of-report-grid op-gap">
            <ReportTable title="By offer" cols={["Offer", "Claims", "Paid", "Gross paid"]}
              rows={(data.by_offer ?? []).map((r) => [r.offer_name, r.claims, r.paid, paymentsOn ? money(r.gross_paid_cents, reportCurrency) : notShown])} />
            <ReportTable title="By business size" cols={["Size", "Claims", "Paid"]} rows={(data.by_size ?? []).map((r) => [r.size, r.claims, r.paid])} />
            <ReportTable title="By industry" cols={["Industry", "Claims", "Paid"]} rows={(data.by_industry ?? []).map((r) => [r.industry, r.claims, r.paid])} />
            <ReportTable title="By how it was claimed" cols={["Source", "Claims", "Paid"]}
              rows={(data.by_source ?? []).map((r) => [r.source === "admin" ? "Applied by Zella Voice" : r.source === "code" ? "Code" : "Dashboard", r.claims, r.paid])} />
          </div>
        </>
      )}
    </div>
  );
}

function Stat({ label, value, note }) {
  return (
    <div className="owner-stat-card">
      <div className="owner-stat-label">{label}</div>
      <div className={statValueClass(value)}>{value}</div>
      <div className="owner-stat-note">{note}</div>
    </div>
  );
}

function ReportTable({ title, cols, rows }) {
  return (
    <section className="owner-panel of-pad">
      <h3>{title}</h3>
      {rows.length === 0 ? <p className="op-muted">No claims in these dates.</p> : (
        <table className="owner-table">
          <thead><tr>{cols.map((c) => <th key={c}>{c}</th>)}</tr></thead>
          <tbody>{rows.map((r, i) => <tr key={i}>{r.map((c, j) => <td key={j}>{c}</td>)}</tr>)}</tbody>
        </table>
      )}
    </section>
  );
}
