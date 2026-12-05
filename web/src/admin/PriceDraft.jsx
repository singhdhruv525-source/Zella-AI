// Edit price list (owner only, owner decision O5; the owner-approved mock-up of 2 Dec 2026): a draft of the next
// version, saved as the owner types; a review of every change with the businesses on each plan; publishing with the
// two choices (new businesses now and current ones keep their price, or everyone moves), the version typed again
// (SEC-18); and the history, where an earlier version can be restored. The database checks the owner and keeps every
// version (docs/admin/PLANS_OFFERS_BACKEND.md section 3). A value that wasn't saved says so; nothing is shown as
// published until the server says it was (UX-2). Words and amounts: admin/priceDraft.js.
import { useCallback, useEffect, useRef, useState } from "react";
import "./plansOffers.css";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { addLeaveGuard } from "../router";
import { AreaTop } from "./PlansHome";
import { DRAFT_FIELDS, applyReview, draftBase, draftDiff, draftDirty, draftErrors, draftPayload, draftRefusal, draftSaveQueue, historyRows, keepStored, publishBody, publishText, reviewRows } from "./priceDraft.js";

const tierOf = (code) => code.replace(/^plan_/, "");
const nextVersion = (v) => { const m = /^v(\d+)$/.exec(String(v ?? "")); return m ? `v${Number(m[1]) + 1}` : ""; };

export default function PriceDraft({ catalog, counts, onClose }) {
  const [base] = useState(() => draftBase(catalog));
  const [draft, setDraft] = useState(() => structuredClone(base));
  const [stored, setStored] = useState(() => structuredClone(base));   // what the server holds (draftErrors)
  const [opening, setOpening] = useState(true);   // no typing until the draft has opened, so it can't overwrite edits
  const [version, setVersion] = useState(null);           // the server's draft version, once it exists
  const [status, setStatus] = useState({ text: "Opening the draft…", bad: false });
  const [step, setStep] = useState("edit");               // edit | review | done
  const [review, setReview] = useState(null);
  const [scope, setScope] = useState("new_only");
  const [typed, setTyped] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [done, setDone] = useState("");
  const [history, setHistory] = useState(undefined);
  const touched = useRef(new Set());
  const saveTimer = useRef(null);
  // one save at a time, the latest values next; counts edits, so a late answer can't overwrite a newer edit's status
  const [saves] = useState(() => draftSaveQueue({ onStatus: setStatus, onSaved: (next) => setStored((st) => keepStored(st, next)) }));
  const label = version || nextVersion(catalog?.catalog_version) || "the next version";

  // open: an existing draft continues; otherwise a new one is made
  useEffect(() => {
    let live = true;
    (async () => {
      try {
        const h = await callOwnerFunction("pricing_history");
        if (!live) return;
        setHistory(h);
        const open = (h?.versions ?? []).find((v) => v.status === "draft");
        if (open) {
          const r = await callOwnerFunction("pricing_review", { version: open.version });
          if (!live) return;
          setVersion(open.version);
          setDraft(applyReview(base, r));
          setStored(applyReview(base, r));
          for (const c of r?.changes ?? []) touched.current.add(c.plan_code);
          setStatus({ text: `Draft ${open.version} reopened. Changes save as you type.`, bad: false });
          return;
        }
        const made = await callOwnerFunction("pricing_draft_create", {});
        if (!live) return;
        setVersion(made.version);
        setStatus({ text: `Draft ${made.version} started. Changes save as you type.`, bad: false });
      } catch (e) {
        if (live) setStatus({ text: `The draft wasn't started, so nothing you type here is saved. ${draftRefusal(e)}`, bad: true });
      } finally {
        if (live) setOpening(false);
      }
    })();
    return () => { live = false; };
  }, [base]);

  const changes = draftDiff(base, draft);
  const bad = draftErrors(draft, stored);
  const dirty = useRef(false);
  useEffect(() => { dirty.current = draftDirty({ base, stored, draft, step, saving: saves.pending() }); });
  useEffect(() => addLeaveGuard(() => dirty.current), []);

  const save = useCallback(async (next) => {
    if (!version) return;
    if (draftErrors(next, stored).length) { setStatus({ text: "Not saved yet: fix the values marked first.", bad: true }); return; }
    setStatus({ text: "Saving…", bad: false });
    // the payload is built when the request is sent, from the latest values and every plan touched by then
    await saves.save(next, (values) => callOwnerFunction("pricing_draft_save", { version, ...draftPayload(base, values, touched.current) }));
  }, [version, base, stored, saves]);

  const edit = (code, key, value) => {
    touched.current.add(code);
    saves.edited();
    setDraft((d) => {
      const next = { ...d, [code]: { ...d[code], [key]: value } };
      clearTimeout(saveTimer.current);
      saveTimer.current = setTimeout(() => save(next), 700);
      return next;
    });
  };

  async function toReview() {
    setError("");
    if (bad.length) { setError(`Fix ${bad.join(", ")} before you review.`); return; }
    if (!version) { setReview(null); setStep("review"); return; }
    setBusy(true);
    try {
      // publication binds to what is reviewed: every save on its way or waiting finishes first, then the whole draft is
      // saved and read back; editing waits while this runs, and the review step has no inputs
      clearTimeout(saveTimer.current);
      await saves.idle();
      await callOwnerFunction("pricing_draft_save", { version, ...draftPayload(base, draft, touched.current) });
      setStored((st) => keepStored(st, draft));
      setReview(await callOwnerFunction("pricing_review", { version }));
      setStep("review");
    } catch (e) {
      setError(draftRefusal(e));
    } finally { setBusy(false); }
  }

  async function publish() {
    const body = publishBody(version, scope, typed, review?.review_hash);
    if (!body) { setError(review?.review_hash ? `Type ${version} to publish it.` : "This review can't be published. Go back and review the draft again."); return; }
    setBusy(true); setError("");
    try {
      const a = await callOwnerFunction("pricing_publish", body);
      // success only on a status the server confirmed (published or scheduled); anything else stays in review
      const text = publishText(a);
      if (!text) {
        setError("We couldn't confirm the publication. It may or may not have been published. Check the version history before trying again.");
        callOwnerFunction("pricing_history").then(setHistory).catch(() => {});
        return;
      }
      setDone(text);
      setStep("done");
      callOwnerFunction("pricing_history").then(setHistory).catch(() => {});
    } catch (e) {
      setError(draftRefusal(e));
    } finally { setBusy(false); }
  }

  async function discard() {
    if (!window.confirm(`Discard draft ${label}? The changes in it are lost. Published versions don't change.`)) return;
    if (!version) { dirty.current = false; onClose(""); return; }
    setBusy(true); setError("");
    try {
      await callOwnerFunction("pricing_draft_discard", { version });
      dirty.current = false;
      onClose(`Draft ${version} discarded.`);
    } catch (e) {
      setError(draftRefusal(e));
    } finally { setBusy(false); }
  }

  const leave = () => { if (dirty.current && !window.confirm("Leave the draft? It stays saved where it says Saved.")) return; dirty.current = false; onClose(""); };

  if (step === "edit") {
    return (
      <div className="po-stack">
        <AreaTop title={`Price list ${label}, draft`} sub="Only a Zella Voice owner can edit this. Nothing changes for businesses while it's a draft.">
          <button type="button" className="po-link" onClick={leave}>Back to plans</button>
          <button type="button" className="owner-secondary-button" onClick={discard} disabled={busy}>Discard draft</button>
        </AreaTop>
        <p className="po-note"><b>Add ons, packs and overage</b> aren't edited in a draft yet. Plan fees and the main limits are.</p>
        <div className="po-epgrid">
          {Object.keys(base).map((code) => {
            const name = catalog.plans.find((p) => p.code === code)?.name ?? tierOf(code);
            const n = counts?.[tierOf(code)];
            return (
              <section key={code} className={`po-ep po-plan-${["core", "nova", "apex"].includes(tierOf(code)) ? tierOf(code) : "custom"}`} aria-label={name}>
                <div className="po-ephead"><b>{name}</b><small>{Number.isSafeInteger(n) ? `${n.toLocaleString("en-US")} ${n === 1 ? "business" : "businesses"} on it` : "Businesses on it not shown"}</small></div>
                <div className="po-epf">
                  {DRAFT_FIELDS.map((f) => {
                    const ch = changes.find((c) => c.code === code && c.key === f.key);
                    const wrong = bad.includes(`${name} ${f.label.toLowerCase()}`);
                    const fl = code === "plan_custom" && f.key === "monthly" ? "From price a month" : f.label;
                    return (
                      <label key={f.key} className={`po-field${ch ? " is-changed" : ""}${wrong ? " is-bad" : ""}`}>
                        <span>{fl}</span>
                        <span className="po-inp">{f.money && <i>$</i>}<input value={draft[code][f.key]} inputMode={f.unlimited ? "text" : "decimal"} aria-label={`${name}, ${fl}`}
                          aria-invalid={wrong || undefined} disabled={opening || busy} onChange={(e) => edit(code, f.key, e.target.value)} /></span>
                        <small className="po-was">{ch ? `Was ${ch.from}` : ""}</small>
                      </label>
                    );
                  })}
                </div>
              </section>
            );
          })}
        </div>
        {/* Restore makes a new version, which the server refuses while a draft is open (DRAFT_EXISTS) */}
        <HistoryFold history={history} canRestore={false} onRestored={(t) => onClose(t)} />
        <div className="po-savebar">
          <span className={`po-msg${status.bad || error ? " is-bad" : ""}`} role="status">{error || `${changes.length} ${changes.length === 1 ? "change" : "changes"} in the draft. ${status.text}`}</span>
          <button type="button" className="owner-primary-button" onClick={toReview} disabled={busy || opening}>{busy ? "Working…" : "Review changes"}</button>
        </div>
      </div>
    );
  }

  if (step === "review") {
    const rows = review ? reviewRows(review, catalog) : [];
    const local = !review;
    const planCount = local ? new Set(changes.map((c) => c.code)).size : rows.length;
    const n = local ? changes.length : (review.changes ?? []).length;
    return (
      <div className="po-stack">
        <AreaTop title={`Review ${label}`} sub={`${n} ${n === 1 ? "change" : "changes"} on ${planCount} ${planCount === 1 ? "plan" : "plans"}.`}>
          <button type="button" className="po-link" onClick={() => { setStep("edit"); setError(""); }}>Back to the draft</button>
        </AreaTop>
        {local && <p className="po-note" role="alert"><b>Not saved.</b> The draft wasn't started on the server, so these changes can't be published. {status.text.replace(/^The draft wasn't started, so nothing you type here is saved\. /, "")}</p>}
        {n === 0 ? <div className="po-card"><h3>No changes yet</h3><p className="po-muted po-m0">Go back to the draft and change a value first.</p></div>
          : local ? groupLocal(changes).map((g) => <ChangeCard key={g.code} code={g.code} title={g.plan} sub={businessLine(counts, g.code)} changes={g.changes} />)
            : rows.map((r) => <ChangeCard key={r.code} code={r.code} title={r.plan} sub={r.businesses} changes={r.changes} />)}
        <section className="po-card">
          <h3>When do businesses get the new prices?</h3>
          <fieldset className="po-choice">
            <legend className="po-sr">When businesses get the new prices</legend>
            <label><input type="radio" name="po-scope" value="new_only" checked={scope === "new_only"} onChange={() => setScope("new_only")} /><b>New businesses get the new prices now</b>
              <small>Current businesses keep their price for 12 months, with 30 days' notice before it changes. This is what the price list says.</small></label>
            <label><input type="radio" name="po-scope" value="move_all" checked={scope === "move_all"} onChange={() => setScope("move_all")} /><b>Move every business</b>
              <small>Each current business whose price differs gets a price change notice, effective after its 12 month hold and at least 30 days later. Nothing is sent yet.</small></label>
          </fieldset>
          <label className="po-field po-mt"><span>Type {label} to publish it</span><span className="po-inp"><input value={typed} onChange={(e) => setTyped(e.target.value)} autoComplete="off" disabled={local} /></span></label>
        </section>
        <div className="po-savebar">
          <span className={`po-msg${error ? " is-bad" : ""}`} role="status">{error || `Publishing records who published ${label} and when. ${catalog?.catalog_version ?? "The current version"} stays in the history.`}</span>
          <button type="button" className="owner-primary-button" onClick={publish} disabled={busy || local || n === 0 || typed.trim() !== version}>{busy ? "Publishing…" : `Publish ${label}`}</button>
        </div>
      </div>
    );
  }

  return (
    <div className="po-stack">
      <AreaTop title={`Price list ${label}, published`} sub="Recorded with your name and the time." />
      <div className="po-pub" role="status"><span className="po-v">{label}</span><div><b>Published</b><p className="po-m0">{done}</p></div></div>
      <HistoryFold history={history} open onRestored={(t) => onClose(t)} />
      <div className="po-savebar"><span className="po-msg">Plan cards show the new prices once you're back.</span><button type="button" className="owner-primary-button" onClick={() => { dirty.current = false; onClose(done); }}>Back to plans</button></div>
    </div>
  );
}

const businessLine = (counts, code) => { const n = counts?.[tierOf(code)]; return Number.isSafeInteger(n) ? `${n.toLocaleString("en-US")} ${n === 1 ? "business" : "businesses"} on it` : "Businesses on it not shown"; };
function groupLocal(changes) {
  const m = new Map();
  for (const c of changes) { if (!m.has(c.code)) m.set(c.code, { code: c.code, plan: c.plan, changes: [] }); m.get(c.code).changes.push(c); }
  return [...m.values()];
}

function ChangeCard({ code, title, sub, changes }) {
  const t = tierOf(code);
  return (
    <section className={`po-card po-affect po-plan-${["core", "nova", "apex"].includes(t) ? t : "custom"}`}>
      <h3>{title}</h3>
      <p className="po-muted po-mb">{sub}</p>
      {changes.map((c) => (
        <div key={c.label} className="po-chg"><span>{c.label}</span><span><s>{c.from}</s> <span aria-hidden="true">to</span><span className="po-sr"> changes to </span> <span className="po-to">{c.to}</span></span></div>
      ))}
    </section>
  );
}

// every version, newest first; an earlier one can be restored with its version typed again
function HistoryFold({ history, open = false, canRestore = true, onRestored }) {
  const [ask, setAsk] = useState(null);
  const [typed, setTyped] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const rows = history ? historyRows(history) : [];
  async function restore() {
    setBusy(true); setError("");
    try {
      const a = await callOwnerFunction("pricing_restore", { version: ask, confirm: typed.trim() });
      onRestored(`Restored ${a?.restored_from ?? ask} as ${a?.version ?? "a new version"}.`);
    } catch (e) {
      setError(draftRefusal(e));
    } finally { setBusy(false); }
  }
  return (
    <details className="po-fold" open={open}>
      <summary>Version history</summary>
      {!canRestore && <p className="po-muted po-m0">Discard or publish this draft first to restore an earlier version.</p>}
      {history === undefined ? <p className="po-muted" role="status">Loading the history…</p> : !rows.length ? <p className="po-muted">The history isn't on this server yet.</p> : (
        <div className="po-hist">
          {rows.map((r) => (
            <div key={r.version}>
              <b>{r.version}</b><span>{r.line}</span>
              {r.restore ? <button type="button" className="owner-secondary-button" disabled={!canRestore} onClick={() => { setAsk(r.version); setTyped(""); setError(""); }}>Restore</button>
                : <span className={`po-tag${r.state === "Current" ? " is-live" : ""}`}>{r.state}</span>}
            </div>
          ))}
        </div>
      )}
      {ask && (
        <div className="bd-confirm" role="group" aria-labelledby="po-restore-title">
          <h3 id="po-restore-title">Restore {ask}?</h3>
          <p>Its prices become a new current version. New businesses get them now; current businesses keep their price. Every version stays in the history.</p>
          <label className="po-field"><span>Type {ask} to restore it</span><span className="po-inp"><input value={typed} onChange={(e) => setTyped(e.target.value)} autoComplete="off" /></span></label>
          {error && <p className="po-error" role="alert">{error}</p>}
          <div className="ic-actions">
            <button type="button" className="owner-secondary-button" onClick={() => setAsk(null)} disabled={busy}>Go back</button>
            <button type="button" className="owner-secondary-button" onClick={restore} disabled={busy || typed.trim() !== ask}>{busy ? "Restoring…" : `Restore ${ask}`}</button>
          </div>
        </div>
      )}
    </details>
  );
}

