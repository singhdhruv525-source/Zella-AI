// The Plans home (admin redesign, the owner-approved Plans and offers mock-up of 2 Dec 2026): "Waiting for you" from
// the approvers' queue, one request at a time (owner decision R1); four big numbers; the plan cards in their identity
// tints; the four discount rules in a row; the plan detail with its top tabs (Overview, What's included, Limits,
// Businesses; owner decision MA6); and, for the owner only, Approvers. Reads: pricing_catalog, plans_page, business_pricing_page,
// approvals_page, discount_report and admins_list (docs/admin/PLANS_OFFERS_BACKEND.md). Every read that isn't on this
// server yet shows as not shown, never as 0. Decisions are the server's: approve shows only where it said can_decide.
// Words and money: admin/plansHome.js.
import { useCallback, useEffect, useRef, useState } from "react";
import "./plansOffers.css";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { isUnknownAction } from "../businessList.js";
import { planFacts, readPriceList } from "./priceList.js";
import { EmptyValue } from "./adminOps";
import TopTabs from "../ui/TopTabs";
import {
  approvalReasonError, reasonPromptFor, approverCount, approverRows, bigNumbers, decideRefusal, decideText, grantText, nextWaiting, planBusinessRows, planCards, planDetailNav,
  approversRefresher, readApprovalsPage, readPlanBusinesses, reasonNeeded, waitingCards,
} from "./plansHome.js";

// a read that may not be on this server yet: null then, never an error
async function maybe(action, body) {
  try {
    const a = await callOwnerFunction(action, body);
    return a && a.available === false ? null : a;
  } catch (e) {
    if (isUnknownAction(e) || e?.status === 503 || e?.status === 404) return null;
    throw e;
  }
}

export function PlanArt({ tier }) {
  const ring = { fill: "none", stroke: "var(--po-ink)", strokeWidth: 4, strokeLinejoin: "round" };
  return (
    <svg viewBox="0 0 96 96" aria-hidden="true" focusable="false">
      <circle cx="60" cy="36" r="30" fill="var(--po-deep)" opacity=".45" />
      {tier === "core" && <circle cx="62" cy="34" r="14" {...ring} />}
      {tier === "nova" && <path d="M60 12l6 18 18 6-18 6-6 18-6-18-18-6 18-6z" {...ring} />}
      {tier === "apex" && <path d="M30 62l20-32 10 14 8-10 16 28z" {...ring} />}
      {tier !== "core" && tier !== "nova" && tier !== "apex" && <><rect x="40" y="18" width="20" height="20" rx="4" {...ring} /><rect x="58" y="36" width="20" height="20" rx="4" {...ring} /></>}
    </svg>
  );
}

// the slim head of a view: its title, one grey line and at most one action (the shell's section switch already says
// Plans or Offers, so this doesn't repeat it). `headingRef`: lets a page move keyboard focus to the title.
export function AreaTop({ title, sub, children, headingRef }) {
  return (
    <div className="po-top">
      <h2 ref={headingRef} tabIndex={headingRef ? -1 : undefined}>{title}</h2>
      <span className="po-sub po-muted">{sub}</span>
      {children}
    </div>
  );
}

const tierClass = (t) => `po-plan-${["core", "nova", "apex"].includes(t) ? t : "custom"}`;

export default function PlansHome({ me, isOwner, onEditPriceList, editLabel, onOpenBusiness }) {
  const [catalog, setCatalog] = useState(null);
  const [totals, setTotals] = useState(null);       // plans_page totals (by_tier)
  const [pricing, setPricing] = useState(null);     // business_pricing_page (totals)
  const [queue, setQueue] = useState(undefined);    // undefined: loading; null: not on this server; false: didn't load
  const [queueError, setQueueError] = useState("");
  const [qPage, setQPage] = useState(0);
  const [report, setReport] = useState(null);
  const [admins, setAdmins] = useState(null);
  const [refreshAdmins] = useState(approversRefresher);   // checking from the start of a refresh, stale if it fails
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);
  const [plan, setPlan] = useState(null);
  const ask = useRef(0);

  const load = useCallback(async () => {
    const mine = ++ask.current;
    setLoading(true);
    try {
      // each read stands on its own: a refused optional read (an approver without billing.view is refused the pricing
      // read) shows as not shown in its own place and never hides the approval queue
      const [c, pp, bp, ap, dr] = await Promise.allSettled([
        maybe("pricing_catalog"), maybe("plans_page", { view: "business", page: 0, size: 25 }), maybe("business_pricing_page", { page: 0, size: 25 }),
        maybe("approvals_page", { page: qPage, size: 25 }).then((a) => (a ? readApprovalsPage(a) : null)), maybe("discount_report").catch(() => null),
      ]);
      if (mine !== ask.current) return;
      const val = (r) => (r.status === "fulfilled" ? r.value : null);
      setTotals(val(pp)?.totals ?? null);
      setPricing(val(bp));
      setReport(val(dr));
      if (ap.status === "fulfilled") { setQueue(ap.value); setQueueError(""); } else { setQueue(false); setQueueError(ap.reason?.message || "What's waiting didn't load."); }
      // a malformed price list answer is an error in its own place; it never stops the queue and the rest above
      let cat = null, catError = "";
      try { cat = val(c) ? readPriceList(val(c)) : null; } catch (e) { catError = e?.message || "The price list answer wasn't valid."; }
      setCatalog(cat);
      const failed = c.status === "rejected" ? c : pp.status === "rejected" ? pp : null;
      setError(failed ? failed.reason?.message || "Plans didn't load. Try again." : catError);
    } finally {
      if (mine === ask.current) setLoading(false);
    }
  }, [qPage]);
  useEffect(() => { Promise.resolve().then(load); }, [load]);
  useEffect(() => {
    if (!isOwner) return;
    let live = true;
    callOwnerFunction("admins_list").then((a) => live && setAdmins(a)).catch(() => live && setAdmins(null));
    return () => { live = false; };
  }, [isOwner]);

  const approvers = admins ? approverCount(approverRows(admins)) : null;
  const cards = catalog ? planCards(catalog, totals, { approvals: queue }) : [];

  if (plan && catalog) {
    return <PlanDetail catalog={catalog} tier={plan} card={cards.find((c) => c.tier === plan)} onBack={() => setPlan(null)} onOpenBusiness={onOpenBusiness} />;
  }
  return (
    <div className="po-stack">
      <AreaTop title="Plans" sub={catalog?.catalog_version ? `Price list ${catalog.catalog_version}. Only a Zella Voice owner changes prices.` : "Only a Zella Voice owner changes prices."}>
        {isOwner && <button type="button" className="owner-secondary-button" onClick={() => onEditPriceList(catalog, totals?.by_tier)} disabled={!catalog}>{editLabel || "Edit price list"}</button>}
      </AreaTop>
      {error && (
        <div className="ic-warning" role="alert">
          <span>Plans didn't load. {error} Nothing was changed.</span>
          <button type="button" className="owner-secondary-button" onClick={load} disabled={loading}>Try again</button>
        </div>
      )}
      <Waiting queue={queue} queueError={queueError} me={me} isOwner={isOwner} approvers={approvers} onDecided={load} page={qPage} onPage={setQPage} />
      <div className="po-nums">
        {bigNumbers(pricing, queue || null, report).map((n) => (
          <div key={n.label} className={`po-num${n.need ? " is-need" : ""}`}><span>{n.label}</span><b>{loading && n.value === "Not shown" ? "…" : n.value}</b>{n.note && <small>{n.note}</small>}</div>
        ))}
      </div>
      {loading && !catalog ? <p className="po-muted" role="status">Loading plans…</p> : !catalog ? (
        // a failed or malformed answer says so above (with Try again); only no answer at all means not on this server
        error ? null : <p className="po-note" role="status">The price list isn't on this server yet, so the plans can't be shown.</p>
      ) : (
        <div className="po-pgrid">
          {cards.map((c) => (
            <button key={c.tier} type="button" className={`po-pcard ${tierClass(c.tier)}`} aria-label={c.aria} onClick={() => setPlan(c.tier)}>
              <PlanArt tier={c.tier} />
              <span className="po-pname">{c.name}</span>
              <span className="po-price">{c.from && <small>from </small>}{c.price}<small> a month</small></span>
              <span>{c.count}</span>
              {c.yearly && <span className="po-muted">{c.yearly}</span>}
              {c.flags.length > 0 && <span className="po-flags">{c.flags.map((f) => <span key={f.text} className={f.need ? "is-need" : ""}>{f.text}</span>)}</span>}
            </button>
          ))}
        </div>
      )}
      <div className="po-sect"><h3>How discounts work</h3></div>
      <div className="po-rules">
        <div><b>One at a time</b>A business with a setup discount can't also claim an offer. The setup discount wins and is its one discount this year.</div>
        <div><b>Above 10% waits</b>Up to 10% applies straight away. More than that waits for an approver, never the person who asked.</div>
        <div><b>Plan fee only</b>Never the setup fee, usage, packs or add ons.</div>
        <div><b>Prices are locked</b>Core, Nova and Apex follow the price list. Custom is priced per business, never below its starting price, and waits for an approver.</div>
      </div>
      {isOwner && <Approvers list={admins} onChanged={() => refreshAdmins(() => callOwnerFunction("admins_list"), setAdmins)} />}
    </div>
  );
}

// "Waiting for you": one request at a time, oldest first. The next card is found by request id; a decision refreshes
// the queue (the overview total and the Custom badge with it); pages past the server's page size are reachable.
function Waiting({ queue, queueError, isOwner, approvers, onDecided, page, onPage }) {
  const [passed, setPassed] = useState([]);   // request ids skipped with Next or just decided
  const [busy, setBusy] = useState(false);
  const [said, setSaid] = useState("");
  const [error, setError] = useState("");
  // the approver's written reason (owner, 4 Dec 2026, option A): asked for only after the server said one is needed
  const [reasonFor, setReasonFor] = useState(null);
  const [reason, setReason] = useState("");
  const [reasonError, setReasonError] = useState("");
  if (queue === undefined) return <div className="po-done" role="status"><span>Loading what's waiting…</span></div>;
  if (queue === null) return <div className="po-done"><span className="po-muted">Approvals aren't on this server yet.</span></div>;
  if (queue === false) return <div className="po-done" role="alert"><span className="po-error">What's waiting didn't load. {queueError} Nothing was changed.</span><button type="button" className="owner-secondary-button" onClick={onDecided}>Try again</button></div>;
  const items = waitingCards(queue, { isOwner, approvers: approvers ?? undefined });
  const { item, index } = nextWaiting(items, passed);
  const size = Number.isSafeInteger(queue.size) && queue.size > 0 ? queue.size : 25;
  const total = Number.isSafeInteger(queue.total) ? queue.total : items.length;
  const more = (page + 1) * size < total;
  const clearReason = () => { setReasonFor(null); setReason(""); setReasonError(""); };
  const turn = (to) => { setPassed([]); setSaid(""); setError(""); clearReason(); onPage(to); };
  async function decide(decision) {
    if (busy || !item) return;
    const withReason = decision === "approve" && item.type === "custom_plan" && reasonFor === item.id;
    if (withReason) {
      const problem = approvalReasonError(reason);
      setReasonError(problem);
      if (problem) return;
    }
    setBusy(true); setError("");
    try {
      const body = item.type === "custom_plan" ? { requestId: item.id, decision, ...(withReason ? { reason: reason.trim() } : {}) } : { approvalId: item.id, decision };
      const answer = await callOwnerFunction(item.type === "custom_plan" ? "custom_plan_decide" : "discount_decide", body);
      setSaid(decideText(answer, item) || "Done.");
      setPassed((p) => [...p, item.id]);
      clearReason();
      onDecided();
    } catch (e) {
      if (decision === "approve" && item.type === "custom_plan" && reasonNeeded(e)) {
        const next = reasonPromptFor({ reasonFor, reason, reasonError }, item.id);
        setReasonFor(next.reasonFor); setReason(next.reason); setReasonError(next.reasonError);
      }
      setError(decideRefusal(e));
    } finally {
      setBusy(false);
    }
  }
  const pager = !item && (more || page > 0) && (
    <span className="ic-actions">
      {page > 0 && <button type="button" className="owner-secondary-button" onClick={() => turn(page - 1)}>Previous page</button>}
      {more && <button type="button" className="owner-secondary-button" onClick={() => turn(page + 1)}>Next page</button>}
    </span>
  );
  if (said) {
    return (
      <div className="po-done" role="status">
        <span>{said}</span>
        {item ? <button type="button" className="owner-secondary-button" onClick={() => setSaid("")}>Next: {item.business}</button>
          : pager || <button type="button" className="owner-secondary-button" onClick={() => { setSaid(""); setPassed([]); onDecided(); }}>Refresh</button>}
      </div>
    );
  }
  if (!item) return <div className="po-done"><span>{total > 0 && passed.length ? "Nothing else on this page is waiting for you." : "Nothing is waiting for you."}</span>{pager}</div>;
  const following = nextWaiting(items, [...passed, item.id]).item;
  return (
    <section className="po-wait" aria-label="Waiting for you">
      <div>
        <div className="po-eyebrow">Waiting for you, {page * size + index + 1} of {total}</div>
        <h3>{item.business}</h3>
        <div className="po-what"><span className="po-big">{item.big}</span><span>{item.line}</span></div>
        <div className="po-muted">{item.kind}. {item.by}</div>
        {item.note && <p className="po-muted po-mt">{item.note}</p>}
        {error && (
          <p className="po-error" role="alert">{error} <button type="button" className="po-link" onClick={() => { setError(""); setPassed([]); clearReason(); onDecided(); }}>Refresh</button></p>
        )}
        {item.canDecide && reasonFor === item.id && (
          <label className="owner-field po-mt">
            <span>Why approve below the Custom minimum (required)</span>
            {/* 500 characters as the database counts them (code points), not a UTF-16 maxLength (CodeAnt on #227) */}
            <textarea rows={3} required value={reason} aria-invalid={reasonError ? true : undefined}
              aria-describedby={`po-reason-hint-${item.id}${reasonError ? ` po-reason-error-${item.id}` : ""}`}
              onChange={(e) => { const v = [...e.target.value]; setReason(v.length > 500 ? v.slice(0, 500).join("") : e.target.value); if (reasonError) setReasonError(""); }} />
            <small id={`po-reason-hint-${item.id}`} className="po-muted">5 to 500 characters. It is kept with the request and in the audit log, with your name.</small>
            {reasonError && <small id={`po-reason-error-${item.id}`} className="po-error" role="alert">{reasonError}</small>}
          </label>
        )}
      </div>
      <div className="po-acts">
        {item.canDecide ? (
          <>
            <button type="button" className="owner-secondary-button" onClick={() => decide("decline")} disabled={busy}>Decline</button>
            <button type="button" className="owner-primary-button" onClick={() => decide("approve")} disabled={busy}>{busy ? "Working…" : "Approve"}</button>
          </>
        ) : following ? <button type="button" className="owner-secondary-button" onClick={() => setPassed((p) => [...p, item.id])}>Next: {following.business}</button>
          : more && <button type="button" className="owner-secondary-button" onClick={() => turn(page + 1)}>Next page</button>}
      </div>
    </section>
  );
}

// Approvers (owner only): who can approve, and granting or revoking with a reason and a confirmation (R1, SEC-18)
function Approvers({ list, onChanged }) {
  const [ask, setAsk] = useState(null);   // { row, grant }
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [msg, setMsg] = useState("");
  const [error, setError] = useState("");
  // a list with nobody in it (not even you) is an unusable answer: shown as not loaded, never as no admins
  const all = list ? approverRows(list) : [];
  const rows = all.length ? all : null;
  async function confirm() {
    setBusy(true); setError("");
    try {
      const a = await callOwnerFunction("approver_grant", { userId: ask.row.id, approver: ask.grant, note: note.trim() });
      setMsg(grantText(a, ask.row.email) || "Done.");
      setAsk(null); setNote("");
      await onChanged();   // the list reads "Checking…" until the refresh answers; actions wait while busy
    } catch (e) {
      setError(decideRefusal(e).replace("decide this", "change approvers"));
    } finally {
      setBusy(false);
    }
  }
  const count = rows ? approverCount(rows) : null;   // null: some admin's status isn't known
  return (
    <details className="po-fold">
      <summary>Approvers{count !== null ? ` (${count} besides you)` : ""}</summary>
      <p className="po-muted po-m0">Approvers decide discounts above 10% and Custom prices. Nobody approves their own request. {count === 0 && rows?.some((r) => r.state === "Not an approver") ? "No other admin can approve yet, so your own requests wait. Make one an approver here." : ""}</p>
      {msg && <p role="status">{msg}</p>}
      {list?.stale && !list?.checking && (
        <div className="ic-warning po-warn" role="alert">
          <span>The list of admins didn't refresh after the change, so who can approve isn't shown.</span>
          <button type="button" className="owner-secondary-button" onClick={onChanged} disabled={busy}>Try again</button>
        </div>
      )}
      {!rows ? <p className="po-muted">The list of admins didn't load.</p> : (
        <div className="po-rows">
          {rows.map((r) => (
            <div key={r.id} className="po-row">
              <span className="po-badge" aria-hidden="true">{r.email.slice(0, 1).toUpperCase()}</span>
              <span><b>{r.email}{r.you ? " (you)" : ""}</b><small>{r.state}</small></span>
              <span className="po-st" />
              <span>{r.action && <button type="button" className="owner-secondary-button" onClick={() => { if (ask?.row.id !== r.id || ask?.grant !== (r.action === "grant")) setNote(""); setAsk({ row: r, grant: r.action === "grant" }); setError(""); setMsg(""); }} disabled={busy}>{r.action === "grant" ? "Make approver" : "Remove approver"}</button>}</span>
            </div>
          ))}
        </div>
      )}
      {ask && (
        <div className="bd-confirm" role="group" aria-labelledby="po-appr-title">
          <h3 id="po-appr-title">{ask.grant ? `Let ${ask.row.email} approve?` : `Stop ${ask.row.email} approving?`}</h3>
          <p>{ask.grant ? "They can then approve discounts above 10% and Custom prices, never their own requests." : "Requests they haven't decided wait for another approver."} The change is recorded with your reason.</p>
          <label className="po-field"><span>Reason</span><span className="po-inp"><input value={note} maxLength={500} onChange={(e) => setNote(e.target.value)} /></span></label>
          {error && <p className="po-error" role="alert">{error}</p>}
          <div className="ic-actions">
            <button type="button" className="owner-secondary-button" onClick={() => setAsk(null)} disabled={busy}>Go back</button>
            <button type="button" className="owner-secondary-button" onClick={confirm} disabled={busy || note.trim().length < 5}>{busy ? "Working…" : ask.grant ? "Yes, make approver" : "Yes, remove"}</button>
          </div>
        </div>
      )}
    </details>
  );
}

function FactRows({ rows }) {
  return (
    <dl className="po-kv">
      {rows.map((r) => (
        <div key={r.key}><dt>{r.label}</dt><dd className={r.muted || r.notBuilt ? "is-grey" : ""}>{r.value}{r.notBuilt ? ", not built yet" : ""}</dd></div>
      ))}
    </dl>
  );
}

function PlanDetail({ catalog, tier, card, onBack, onOpenBusiness }) {
  const [tab, setTab] = useState("overview");
  const nav = planDetailNav(catalog, tier);
  const summary = planFacts(catalog, tier, "summary");
  const pick = (k) => summary.find((r) => r.key === k)?.value ?? "Not set";
  const titleRef = useRef(null);
  useEffect(() => { titleRef.current?.focus(); }, []);
  const [biz, setBiz] = useState(undefined);
  const [bizPage, setBizPage] = useState(0);
  useEffect(() => {
    if (tab !== "businesses" || biz !== undefined) return;
    let live = true;
    // the selected tier goes with every page; an answer without a rows list is an error, never "no business"
    maybe("plans_page", { view: "business", page: bizPage, size: 25, tier }).then((a) => live && setBiz(a ? readPlanBusinesses(a) : null)).catch(() => live && setBiz(false));
    return () => { live = false; };
  }, [tab, tier, biz, bizPage]);
  const bizTurn = (to) => { setBizPage(to); setBiz(undefined); };
  const tierTint = ["core", "nova", "apex"].includes(tier) ? tier : "cust";
  return (
    <div className="po-stack">
      {/* the plan in the header band and its four sections as tabs (owner decision MA6, the price list's shell) */}
      <TopTabs tint={tierTint} titleTag="h2" titleRef={titleRef} label={card?.name ?? tier}
        back={{ label: "All plans", onClick: onBack }}
        mark={<PlanArt tier={tier} />}
        eyebrow="Plan"
        title={card?.name ?? tier}
        line={card ? [`${card.from ? "From " : ""}${card.price} a month`, card.yearly ? `or ${card.yearly}` : "", card.setup ? `Setup fee ${card.setup}, once` : ""].filter(Boolean).join(", ") : ""}
        chips={card ? [<span key="count">{card.count}</span>] : []}
        tabs={{
          label: `${card?.name ?? tier} sections`, idPrefix: "po", current: tab, onSelect: setTab, controls: () => "po-panel",
          groups: [{ key: "plan", label: "", tabs: nav.map((n) => ({ key: n.key, label: n.label, hint: n.hint })) }],
        }} />
      <section className="po-stack po-m0" id="po-panel" role="tabpanel" aria-labelledby={`po-tab-${tab}`}>
          {tab === "overview" && (
            <>
              <div className="po-nums">
                <div className="po-num"><span>Businesses</span><b>{card?.count.replace(/ business(es)?$/, "") ?? "Not shown"}</b><small>On this plan</small></div>
                <div className="po-num"><span>A month</span><b>{card?.price}</b><small>{card?.from ? "Starting price, set per business" : "List price, before discounts"}</small></div>
                <div className="po-num"><span>Setup fee</span><b>{card?.setup || <EmptyValue />}</b><small>Once, never discounted</small></div>
                <div className="po-num"><span>Ready in</span><b>{pick("activation").replace(/ business days?$/, "")}</b><small>Business days to activate</small></div>
              </div>
              <div className="po-two">
                <div className="po-card"><h3>What a business gets</h3><FactRows rows={summary.filter((r) => ["minutes", "texts", "emails", "automations"].includes(r.key))} /></div>
                <div className="po-card"><h3>Price</h3><FactRows rows={[...summary.filter((r) => ["monthly", "yearly", "setup"].includes(r.key)), { key: "disc", label: "Discounts", value: "A setup discount or one offer" }]} /></div>
              </div>
            </>
          )}
          {tab === "included" && (
            <>
              <div className="po-card"><h3>What's included</h3><FactRows rows={summary} /></div>
              <details className="po-fold"><summary>Service add ons</summary><FactRows rows={planFacts(catalog, tier, "service_addons")} /></details>
              <details className="po-fold"><summary>Automation add ons</summary><FactRows rows={planFacts(catalog, tier, "automation_addons")} /></details>
            </>
          )}
          {tab === "limits" && (
            <div className="po-card"><h3>Limits</h3><p className="po-muted po-mb">A limit marked not built yet is on the price list, but Zella Voice doesn't enforce it yet.</p><FactRows rows={planFacts(catalog, tier, "limits")} /></div>
          )}
          {tab === "businesses" && (
            <div className="po-card">
              <h3>Businesses on {card?.name}</h3>
              {biz === undefined ? <p className="po-muted" role="status">Loading businesses…</p>
                : biz === false ? <p className="po-error" role="alert">The businesses didn't load. Nothing was changed.</p>
                  : biz === null ? <p className="po-muted">The businesses on each plan aren't on this server yet.</p>
                    : (() => {
                      const rows = planBusinessRows(biz.rows);
                      if (!rows.length) return <p className="po-muted">No business is on {card?.name} yet.</p>;
                      return (
                        <>
                          <p className="po-muted po-mb">{rows.length} of {Number(biz.total ?? rows.length).toLocaleString("en-US")} shown. Fee is the plan fee after any discount in force.</p>
                          <div className="po-rows">
                            {rows.map((r) => (
                              <div key={r.id} className="po-row">
                                <span className="po-badge" aria-hidden="true">{r.initials}</span>
                                <span>{onOpenBusiness ? <button type="button" className="po-link" onClick={() => onOpenBusiness(r.id)}>{r.name}</button> : <b>{r.name}</b>}<small>{r.discount}</small></span>
                                <span className="po-st">{r.tag && <span className={`po-tag${r.tag === "Waiting for approval" ? " is-warn" : ""}`}>{r.tag}</span>}</span>
                                <span className="po-fee">{r.fee}</span>
                              </div>
                            ))}
                          </div>
                          {(bizPage > 0 || (bizPage + 1) * (Number(biz.size) || 25) < Number(biz.total)) && (
                            <div className="ic-actions po-mt">
                              <button type="button" className="owner-secondary-button" disabled={bizPage === 0} onClick={() => bizTurn(bizPage - 1)}>Previous</button>
                              <button type="button" className="owner-secondary-button" disabled={(bizPage + 1) * (Number(biz.size) || 25) >= Number(biz.total)} onClick={() => bizTurn(bizPage + 1)}>Next</button>
                            </div>
                          )}
                        </>
                      );
                    })()}
            </div>
          )}
      </section>
    </div>
  );
}
