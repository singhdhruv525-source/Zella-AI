// The Plans desk (/plans, admin redesign page 5): a slim head, the plans on the left and the chosen one beside them at
// 1100 px and wider, or on its own with Back on a phone. Nothing is chosen until the admin chooses. The list reads
// plans_page once the server has it (branch claude/plans-backend) and today's business_plans_list until then. The
// shared plan editor and its save (plan_save, plans.manage) are today's, unchanged; the server checks the permission
// again. Payments aren't connected, so nothing here charges anyone. Words and money rules: admin/plans.js.
import { useCallback, useEffect, useRef, useState } from "react";
import "./OwnerPages.css";
import "./admin/spaces/spaces.css";
import "./PlansPage.css";
import { Icon } from "./BusinessUI";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { Pill } from "./OwnerOverview";
import { formatDate } from "./ownerFormat";
import { Facts, PAGE, can, friendlyError, rpc } from "./admin/adminOps";
import BillingRecords from "./admin/BillingRecords";
import PriceList from "./admin/PriceList";
import PlansHome from "./admin/PlansHome";
import PriceDraft from "./admin/PriceDraft";
import { SECTION_KEYS } from "./admin/priceList.js";
import { planAllowances, planFeatures } from "./copy/planAllowances";
import { balanceText, money, planFromGet, tierName } from "./businessPlans.js";
import { isUnknownAction } from "./businessList.js";
import { useMedia } from "./admin/spaces/media.js";
import { addLeaveGuard } from "./router";
import { NOT_BUILT, keyedAnswer, paymentsNote, planChipFilter, chipMove, deskState, planChips, planCountText, planFactRows, planRows, readPlansPage, saveRefusal, usageAlerts } from "./admin/plans.js";

const EMPTY_PLAN = { planId: "", name: "", description: "", isActive: true };
const WIDE = "(min-width: 1100px)";
const clock = (d) => d.toLocaleTimeString("en-US", { hour: "numeric", minute: "2-digit" });

// One empty value, in the muted style every table and drawer uses: a few words, never a blank cell or "None".
function EmptyValue({ label = "Not set" }) {
  return <span className="empty-value">{label}</span>;
}

// The two views of the Plans area: each business's plan, and the owner's price list (read only)
const VIEWS = [["home", "Overview"], ["businesses", "Businesses"], ["prices", "Price list"]];

export default function PlansPage({ onOpenBusiness }) {
  const wide = useMedia(WIDE);
  // a link to a price list section (/plans#limits) opens the Price list tab there
  const [view, setView] = useState(() => { try { return SECTION_KEYS.includes(window.location.hash.slice(1)) ? "prices" : "home"; } catch { return "home"; } });
  const viewKeys = (e) => {
    const to = chipMove(VIEWS.findIndex(([k]) => k === view), VIEWS.length, e.key);
    if (to === null) return;
    e.preventDefault();
    setView(VIEWS[to][0]);
    e.currentTarget.querySelectorAll('[role="tab"]')[to]?.focus();
  };
  const prices = view !== "businesses";   // the head's count, Refresh and payments line belong to the Businesses view
  const [draftOf, setDraftOf] = useState(null);   // { catalog, counts } while the owner edits the price list (O5)
  const [homeKey, setHomeKey] = useState(0);
  const [homeSaid, setHomeSaid] = useState("");
  const [me, setMe] = useState(null);
  const keepDraft = Boolean(draftOf) && me?.role === "zella_owner";
  // CFG-19: the shared plan editor shows only to roles that may save it (the server checks the same permission)
  const canEditCatalog = can(me, "plans.manage");
  useEffect(() => {
    let live = true;
    callOwnerFunction("me_admin").then((m) => live && setMe(m)).catch(() => live && setMe(null));
    return () => { live = false; };
  }, []);

  // The list: one page at a time; only the latest request's answer is kept.
  const [offset, setOffset] = useState(0);
  const [search, setSearch] = useState("");
  const [query, setQuery] = useState("");
  const [chip, setChip] = useState("all");
  const [answer, setAnswer] = useState(null);
  const [failed, setFailed] = useState({ key: null, error: "" });   // the error belongs to the request it answered
  const [reloading, setReloading] = useState(false);
  const [loadedAt, setLoadedAt] = useState(null);
  const legacy = useRef(false);   // this server has no plans_page: today's business_plans_list from now on
  const request = useRef(0);
  // no state changes before the first answer: loading is read from which request the screen holds an answer for
  const loadList = useCallback(async () => {
    const mine = ++request.current;
    const asked = `${offset}|${query}|${chip}`;
    try {
      let next = null;
      if (!legacy.current) {
        try {
          // null: this server's database hasn't got plans_page yet (docs/admin/PLANS_BACKEND.md)
          next = readPlansPage(await callOwnerFunction("plans_page", { view: "business", search: query, page: Math.floor(offset / PAGE), size: PAGE, ...planChipFilter(chip) }));
        } catch (e) {
          if (!isUnknownAction(e)) throw e;
        }
        if (!next) legacy.current = true;
      }
      if (!next) next = readPlansPage(await callOwnerFunction("business_plans_list", { offset, limit: PAGE, search: query }));
      if (mine !== request.current) return;
      setAnswer({ ...next, key: asked }); setFailed({ key: null, error: "" }); setLoadedAt(new Date());
    } catch (e) {
      if (mine !== request.current) return;
      setFailed({ key: asked, error: friendlyError(e) });
    }
  }, [offset, query, chip]);
  const reloadList = () => { setReloading(true); loadList().finally(() => setReloading(false)); };
  // the read starts after this render (its answers set state only once they arrive)
  useEffect(() => { Promise.resolve().then(loadList); }, [loadList]);

  // Shared plans (fallback limits): today's read and editor.
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const loadId = useRef(0);
  const load = useCallback(async () => {
    const id = ++loadId.current;
    setLoading(true);
    try {
      const result = await callOwnerFunction("plans_list");
      if (id === loadId.current) { setData(result); setError(""); }
    } catch (err) {
      if (id === loadId.current) setError(friendlyError(err));
    } finally {
      if (id === loadId.current) setLoading(false);
    }
  }, []);
  useEffect(() => { load(); }, [load]);

  const [editing, setEditing] = useState(null);
  const [editStart, setEditStart] = useState("");
  const [busy, setBusy] = useState(false);
  const [saveError, setSaveError] = useState("");
  const [notice, setNotice] = useState("");
  const dirty = Boolean(editing) && JSON.stringify(editing) !== editStart;
  // unsaved changes are guarded on navigation, Back and closing the tab (UX-5)
  const dirtyRef = useRef(false);
  useEffect(() => { dirtyRef.current = dirty; });
  useEffect(() => addLeaveGuard(() => dirtyRef.current), []);
  const nameRef = useRef(null);
  const noticeRef = useRef(null);
  const startEdit = (plan) => {
    // a save in flight closes the editor when it ends: opening another plan now would lose its changes
    if (busy) return;
    if (dirtyRef.current && !window.confirm("You have unsaved changes. Leave them and edit another plan?")) return;
    setEditing(plan); setEditStart(JSON.stringify(plan)); setSaveError(""); setNotice("");
    requestAnimationFrame(() => nameRef.current?.focus());
  };
  const stopEdit = () => {
    if (dirty && !window.confirm("You have unsaved changes. Leave them?")) return;
    setEditing(null); setSaveError("");
  };
  async function save(event) {
    event.preventDefault();
    if (busy) return;
    setBusy(true); setSaveError("");
    try {
      await callOwnerFunction("plan_save", editing);
      // the server confirmed it: only now say so (UX-2)
      const name = editing.name.trim();
      setEditing(null);
      setNotice(`Shared plan saved: ${name}.`);
      requestAnimationFrame(() => noticeRef.current?.focus());
      await load();
    } catch (err) {
      setSaveError(saveRefusal(err, friendlyError(err)));
    } finally {
      setBusy(false);
    }
  }

  const key = `${offset}|${query}|${chip}`;
  // rows of an earlier page, search or chip are never shown under a new one; a failed refresh of this same read keeps
  // its rows, marked stale
  const held = keyedAnswer(answer, key);
  const current = Boolean(held);
  const listError = failed.key === key ? failed.error : "";
  const listLoading = reloading || (!current && !listError);
  const state = deskState({ rows: held ? planRows(held) : null, error: listError, loading: listLoading });
  const rows = held ? planRows(held) : [];
  const [chosenId, setChosenId] = useState(null);
  // nothing is chosen until the admin chooses; a choice that leaves the list is dropped
  const shown = rows.find((r) => r.id === chosenId) ?? null;
  const rowRefs = useRef(new Map());
  const focusRow = useRef(null);
  useEffect(() => {
    if (focusRow.current && !shown) { const id = focusRow.current; focusRow.current = null; rowRefs.current.get(id)?.focus(); }
  });
  const back = () => { focusRow.current = chosenId; setChosenId(null); };
  // Refresh reads the open plan's panel again too (another admin may have saved a newer version)
  const [generation, setGeneration] = useState(0);
  const refresh = () => { reloadList(); load(); setGeneration((n) => n + 1); };
  const chips = planChips(answer?.mode === "page" ? answer.totals : null);
  const pickChip = (k) => { setChip(k); setOffset(0); setChosenId(null); };
  const chipKeys = (e) => {
    const to = chipMove(Math.max(0, chips.findIndex((c) => c.key === chip)), chips.length, e.key);
    if (to === null) return;
    e.preventDefault();
    pickChip(chips[to].key);
    e.currentTarget.querySelectorAll('[role="radio"]')[to]?.focus();
  };
  // Up and Down move focus through the rows
  const move = (e) => {
    if (e.key !== "ArrowDown" && e.key !== "ArrowUp") return;
    const ids = rows.map((r) => r.id);
    const at = ids.indexOf(document.activeElement?.dataset?.id);
    if (at < 0) return;
    e.preventDefault();
    rowRefs.current.get(ids[Math.min(ids.length - 1, Math.max(0, at + (e.key === "ArrowDown" ? 1 : -1)))])?.focus();
  };
  const total = current ? answer.total : null;
  const go = (n) => { setOffset(n); setChosenId(null); };

  return (
    <section className="owner-page sp-vdesk pp-page pd-page">
      <div className="sp-bpage-head sp-vdesk-head">
        <div className="sp-vdesk-title">
          <h1 className="sp-bpage-title">Plans and offers</h1>
          {/* the business count and the payments line belong to the Businesses view, not the price list */}
          {!prices && <span className="op-muted" aria-live="polite">{answer ? `Plans: ${planCountText(answer)}` : "Plans"}</span>}
        </div>
        {!prices && <div className="pd-head-actions">
          {loadedAt && <span className="pp-updated">{state === "stale" ? "Last updated" : "Updated"} {clock(loadedAt)}</span>}
          <button type="button" className="owner-secondary-button" onClick={refresh} disabled={listLoading}>
            <Icon name="refresh" size="sm" />{listLoading ? "Loading…" : "Refresh"}
          </button>
          {canEditCatalog && !editing && (
            <button type="button" className="owner-primary-button" onClick={() => startEdit({ ...EMPTY_PLAN })} disabled={busy}><Icon name="add" size="sm" />New shared plan</button>
          )}
        </div>}
      </div>

      {/* the one payments line; plans_page will say whether payments are on (today's list can't, and they are off) */}
      {!prices && <p className={`pd-payments${answer?.payments === "on" ? " is-on" : ""}`} role="note">{paymentsNote(answer?.payments)}</p>}
      {notice && <div className="ic-notice op-gap" role="status" tabIndex={-1} ref={noticeRef}>{notice}</div>}

      <div className="op-tabs op-gap pd-tabs" role="tablist" aria-label="Plans area" onKeyDown={viewKeys}>
        {VIEWS.map(([k, label]) => (
          <button key={k} type="button" role="tab" id={`pd-view-${k}`} aria-controls="pd-view" aria-selected={view === k} tabIndex={view === k ? 0 : -1}
            className={view === k ? "active" : ""} onClick={() => setView(k)}>{label}</button>
        ))}
      </div>

      {/* a price list draft stays mounted (hidden) while another tab shows: it keeps its catalog and saved state and is
          never reopened on an older catalog; leaving it still asks first (its own leave guard) */}
      {(view === "home" || keepDraft) && <div id={view === "home" ? "pd-view" : undefined} role="tabpanel" aria-labelledby="pd-view-home" hidden={view !== "home"}>
        {homeSaid && <div className="ic-notice op-gap" role="status">{homeSaid}</div>}
        {keepDraft
          ? <PriceDraft catalog={draftOf.catalog} counts={draftOf.counts} onClose={(said) => { setDraftOf(null); setHomeSaid(said); setHomeKey((k) => k + 1); }} />
          : <PlansHome key={homeKey} me={me} isOwner={me?.role === "zella_owner"} onOpenBusiness={onOpenBusiness}
            onEditPriceList={(catalog, counts) => { setHomeSaid(""); setDraftOf({ catalog, counts }); }} />}
      </div>}
      {view === "home" ? null : view === "prices" ? <div id="pd-view" role="tabpanel" aria-labelledby="pd-view-prices"><PriceList /></div> : <div id="pd-view" role="tabpanel" aria-labelledby="pd-view-businesses">

      {editing && (
        <form className="wiz-section op-gap pd-editor" onSubmit={save} aria-labelledby="pd-editor-title">
          <div className="wiz-section-head"><div>
            <h2 id="pd-editor-title">{editing.planId ? "Edit shared plan" : "New shared plan"}</h2>
            <p className="op-muted">A shared plan's limits apply only to a business that subscribes to it and has no plan of its own. A business with neither has no limit from a plan.</p>
          </div></div>
          <div className="owner-form-grid">
            <label className="owner-field">
              <span>Plan name *</span>
              <input ref={nameRef} required value={editing.name} onChange={(e) => setEditing({ ...editing, name: e.target.value })} />
            </label>
            <label className="owner-field">
              <span>Accepted from the payment provider</span>
              <select value={editing.isActive ? "yes" : "no"} onChange={(e) => setEditing({ ...editing, isActive: e.target.value === "yes" })}>
                <option value="yes">Yes</option>
                <option value="no">No</option>
              </select>
            </label>
            <label className="owner-field wiz-field-full">
              <span>Description</span>
              <input value={editing.description} onChange={(e) => setEditing({ ...editing, description: e.target.value })} />
            </label>
          </div>
          {saveError && <p className="owner-form-error" role="alert">{saveError}</p>}
          <div className="ic-actions">
            {dirty && !busy && <span className="op-muted pd-unsaved">Unsaved changes</span>}
            <button type="button" className="owner-secondary-button" onClick={stopEdit} disabled={busy}>Cancel</button>
            <button type="submit" className="owner-primary-button" disabled={busy || !editing.name.trim()}>{busy ? "Saving…" : "Save plan"}</button>
          </div>
        </form>
      )}

      {chips.length > 0 && (
        <div className="sp-stages pd-chips" role="radiogroup" aria-label="Plans" onKeyDown={chipKeys}>
          {chips.map((c) => (
            <button key={c.key} type="button" role="radio" aria-checked={chip === c.key} tabIndex={chip === c.key ? 0 : -1}
              className={`sp-stage pd-chip${chip === c.key ? " is-on" : ""}`} onClick={() => pickChip(c.key)}>
              <span>{c.label}</span>{c.count !== null && <b>{c.count.toLocaleString("en-US")}</b>}
            </button>
          ))}
        </div>
      )}
      {state === "stale" && (
        <div className="ic-warning op-gap" role="status">
          <span>The latest refresh failed ({listError}). Showing plans from {clock(loadedAt)}; they may be out of date.</span>
          <button type="button" className="owner-secondary-button" onClick={reloadList} disabled={listLoading}>Try again</button>
        </div>
      )}

      <div className="sp-desk pd-desk" data-wide={wide ? "true" : "false"}>
        {(wide || !shown) && (
          <section className="sp-desk-list" aria-label="Plans">
            <div className="sp-desk-tools">
              <form className="sp-desk-search" role="search" onSubmit={(e) => { e.preventDefault(); go(0); setQuery(search.trim()); }}>
                <input className="pd-search" type="search" value={search} onChange={(e) => setSearch(e.target.value)} placeholder="Search business" aria-label="Search business" />
              </form>
            </div>
            {state === "loading" ? <div className="owner-empty-state" role="status" aria-busy="true"><strong>Loading plans…</strong></div>
              : state === "error" ? (
                <div className="owner-empty-state" role="alert">
                  <strong>Plans didn't load</strong>
                  <p>{listError} Nothing was changed.</p>
                  <button type="button" className="owner-secondary-button" onClick={reloadList} disabled={listLoading}>Try again</button>
                </div>
              ) : state === "empty" ? (
                <div className="owner-empty-state">
                  <strong>{query ? "No business matches this search" : "No plans yet"}</strong>
                  <p>{query ? "Try another name." : "Each business's plan shows here once it's saved in the business's setup."}</p>
                </div>
              ) : (
                <ul className="sp-blist" role="list" onKeyDown={move}>
                  {rows.map((r) => (
                    <li key={r.id}>
                      <button type="button" className="sp-brow pd-row" data-id={r.id} ref={(el) => (el ? rowRefs.current.set(r.id, el) : rowRefs.current.delete(r.id))}
                        aria-current={r.id === chosenId ? "true" : undefined} onClick={() => setChosenId(r.id)}>
                        <span className="sp-brow-text">
                          <b>{r.name}</b>
                          <small>{[r.plan, r.version, r.price].filter(Boolean).join(", ")}</small>
                          {r.state && <small>{r.state}</small>}
                          {r.businesses && <small>{r.businesses} on it</small>}
                        </span>
                        <Pill tone={r.status.tone}>{r.status.word}</Pill>
                      </button>
                    </li>
                  ))}
                </ul>
              )}
            {typeof total === "number" && total > PAGE && (
              <div className="sp-desk-foot">
                <span>Showing {(offset + 1).toLocaleString("en-US")} to {Math.min(total, offset + PAGE).toLocaleString("en-US")} of {total.toLocaleString("en-US")}</span>
                <div className="bl-pager">
                  <button type="button" className="owner-secondary-button" disabled={listLoading || offset === 0} onClick={() => go(Math.max(0, offset - PAGE))}>Previous</button>
                  <button type="button" className="owner-secondary-button" disabled={listLoading || offset + PAGE >= total} onClick={() => go(offset + PAGE)}>Next</button>
                </div>
              </div>
            )}
          </section>
        )}
        {shown ? (
          <PlanPanel key={shown.id} row={shown} generation={generation} onBack={wide ? null : back} onOpenBusiness={onOpenBusiness} />
        ) : wide && rows.length > 0 && (
          <section className="sp-preview sp-preview-empty" aria-label="Plan"><p className="sp-preview-msg">Choose a plan to see its price, versions and this period's balances.</p></section>
        )}
      </div>

      <section className="owner-panel op-gap pd-shared" aria-labelledby="pd-shared-title">
        <div className="owner-panel-heading">
          <div>
            <h2 id="pd-shared-title">Shared plans</h2>
            <p>Their limits apply only to a business that subscribes to one and has no plan of its own; a business with neither has no limit from a plan. Their prices aren't used: each business's price is on its own plan.</p>
          </div>
        </div>
        {error && data && (
          <div className="ic-warning" role="status">
            <span>The latest refresh failed ({error}). Showing what was there before.</span>
            <button type="button" className="owner-secondary-button" onClick={load} disabled={loading}>Try again</button>
          </div>
        )}
        <div className="pl-grid">
          {(data?.plans ?? []).map((p) => {
            const features = planFeatures(p.features);
            const allowances = planAllowances(p.limits);
            return (
              <section key={p.id} className={`owner-panel pl-card ${p.is_active ? "" : "off"}`}>
                <div className="pl-head">
                  <div>
                    <h3>{p.name}</h3>
                    {p.description && <p>{p.description}</p>}
                  </div>
                  <Pill tone={p.is_active ? "success" : "neutral"}>{p.is_active ? "Accepted" : "Not accepted"}</Pill>
                </div>
                <div className="op-muted">Payment provider name: {p.slug}</div>
                {features.length > 0 && (
                  <div className="op-rule-block"><h4>Features</h4><ul className="op-bullets">{features.map(([label, value]) => <li key={label}>{label}: <strong>{value}</strong></li>)}</ul></div>
                )}
                <div className="op-rule-block"><h4>Allowances</h4><ul className="op-bullets">{allowances.map(([label, value]) => <li key={label}>{label}: <strong>{value}</strong></li>)}</ul></div>
                <div className="pl-foot">
                  <span className="op-muted">{p.subscriptions} {p.subscriptions === 1 ? "business" : "businesses"} linked</span>
                  {canEditCatalog && (
                    <button type="button" className="owner-secondary-button" aria-label={`Edit ${p.name}`} disabled={busy}
                      onClick={() => startEdit({ planId: p.id, name: p.name, description: p.description || "", isActive: p.is_active })}>
                      Edit
                    </button>
                  )}
                </div>
              </section>
            );
          })}
        </div>
        {!data?.plans?.length && (
          loading ? <div className="owner-empty-state" role="status" aria-busy="true"><strong>Loading shared plans…</strong></div>
            : !data ? (
              <div className="owner-empty-state" role="alert">
                <strong>Shared plans didn't load</strong><p>{error}</p>
                <button type="button" className="owner-secondary-button" onClick={load}>Try again</button>
              </div>
            ) : <div className="owner-empty-state"><strong>No shared plans yet</strong><p>A shared plan sets limits for a business that subscribes to it and has no plan of its own.</p></div>
        )}
      </section>

      </div>}

      {/* Payments (invoices, refunds, disputes) stays reachable here until Stripe is connected, folded away */}
      {!prices && <details className="owner-panel op-gap pd-payments-records">
        <summary>Payment records from Stripe</summary>
        <BillingRecords onOpenBusiness={onOpenBusiness} me={me} />
      </details>}
    </section>
  );
}

// CFG-14: the chosen plan, its saved versions and this period's balances (zella_admin_plan_get and
// zella_billing_overview, both billing.view). Read only: plans are changed in the business's Plan and pricing step.
function PlanPanel({ row, generation = 0, onBack, onOpenBusiness }) {
  const business = row.businessId;
  const listPlan = row.row?.plan ?? null;
  const [state, setState] = useState({ loading: Boolean(business) });
  const [attempt, setAttempt] = useState(0);
  const titleRef = useRef(null);
  // on a phone the list is gone once a plan opens: focus its title so the reader starts here
  const phone = Boolean(onBack);   // once when it opens, not on every render (onBack is a new function each time)
  useEffect(() => { if (phone) titleRef.current?.focus(); }, [phone]);
  useEffect(() => {
    if (!business) return undefined;
    let live = true;
    Promise.all([rpc("zella_admin_plan_get", { p_business_id: business }), rpc("zella_billing_overview", { p_business_id: business })])
      // a missing or malformed answer is an error, never "no plan" or "no allowances"
      .then(([plan, overview]) => {
        if (!live) return;
        const ok = plan && typeof plan === "object" && Array.isArray(plan.versions) && overview && typeof overview === "object"
          && (overview.balances === undefined || Array.isArray(overview.balances));
        setState(ok ? { plan, overview } : { error: "This plan's details didn't load." });
      })
      .catch((e) => live && setState({ error: friendlyError(e) }));
    return () => { live = false; };
  }, [business, attempt, generation]);
  const retry = () => { setState({ loading: true }); setAttempt((n) => n + 1); };
  const versions = state.plan?.versions ?? [];
  const balances = state.overview?.balances ?? [];
  const period = state.overview?.period;
  const alerts = usageAlerts(balances);
  // once loaded, the facts come from the plan just read (another admin may have saved a newer version)
  const current = state.plan ? planFromGet(state.plan.plan, versions.length, listPlan) : listPlan;
  const currency = current?.currency || listPlan?.currency || "USD";
  return (
    <section className="sp-preview sp-docpanel pd-panel" role="region" aria-labelledby="pd-plan-title">
      <header className="sp-doc-head">
        {onBack && <button type="button" className="op-back" onClick={onBack}><Icon name="arrow_back" size="sm" />Plans</button>}
        <h2 id="pd-plan-title" tabIndex={-1} ref={titleRef}>{row.name}</h2>
        <div className="pd-panel-status"><Pill tone={row.status.tone}>{row.status.word}</Pill>{row.state && <span className="op-muted">{row.state}</span>}</div>
        {listPlan?.nextPeriod && <p className="op-muted">{row.version}.</p>}
      </header>
      <Facts rows={(current ? planFactRows(current) : planFactRows(null, { noPlan: true })).map(([k, v]) => [k, v === NOT_BUILT ? <EmptyValue key={k} label={NOT_BUILT} /> : v])} />
      {business && (state.loading ? <p className="op-muted" role="status" aria-busy="true">Loading balances…</p>
        : state.error ? <p className="owner-form-error" role="alert">{state.error} Nothing was changed. <button type="button" className="op-link" onClick={retry}>Try again</button></p>
        : (
          <>
            <section className="drawer-section">
              <h3>This period</h3>
              {period ? <p className="op-muted">{formatDate(period.from)} to {formatDate(period.to)}{period.trial ? " (trial)" : ""}, {period.days_left} days left</p>
                : <p className="op-muted">No billing period is open yet.</p>}
              {balances.length ? <Facts rows={balances.map(balanceText)} /> : <p className="op-muted">No allowances recorded for this period yet.</p>}
            </section>
            {alerts.length > 0 && (
              <section className="drawer-section">
                <h3>Usage this period</h3>
                <ul className="pd-usage">
                  {alerts.map((a) => (
                    <li key={a.resource}><span>{a.resource}</span><span className="op-muted">{a.used}{a.percent !== null ? `, ${a.percent}%` : ""}</span><Pill tone={a.tone}>{a.word}</Pill></li>
                  ))}
                </ul>
                <p className="op-muted">The business's owner is told at 80% and 100%.</p>
              </section>
            )}
            <section className="drawer-section">
              <h3>Saved versions</h3>
              {versions.length ? (
                <div className="pp-versions-wrap" tabIndex={0} role="region" aria-label="Saved versions">
                  <table className="owner-table pp-versions">
                    <thead><tr><th>Version</th><th>Plan</th><th className="num">Price</th><th className="num">Setup fee</th><th>Saved</th></tr></thead>
                    <tbody>
                      {versions.map((v) => (
                        <tr key={v.version}>
                          <td className="pp-tabular">{v.version}</td>
                          <td>{tierName(v.tier)}</td>
                          <td className="num">{money(v.price_cents, currency)}{v.billing_interval === "yearly" ? " a year" : v.billing_interval === "monthly" ? " a month" : ""}</td>
                          <td className="num">{money(v.setup_fee_cents, currency)}</td>
                          <td className="pp-nowrap">{formatDate(v.saved_at)}</td>
                        </tr>
                      ))}
                    </tbody>
                  </table>
                </div>
              ) : <p className="op-muted">No plan saved yet.</p>}
            </section>
          </>
        ))}
      <p className="op-muted pd-panel-note">Change this plan in the business's setup, at the Plan and pricing step.</p>
      {business && (
        <div className="pd-panel-actions">
          <button type="button" className="owner-secondary-button" onClick={() => onOpenBusiness(business)}>{listPlan ? "Open business" : "Set up a plan"}</button>
        </div>
      )}
    </section>
  );
}
