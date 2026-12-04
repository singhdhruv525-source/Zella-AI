// The Verification desk (owner approved the mock-up, 1 Dec 2026, screen 2): the queue on the left, the chosen document
// beside it, a checklist before Verify and a reason before Reject. Reads one page at a time with exact totals
// (documents_page) and decides through document_decide, which refuses a decision when the document changed since the
// admin saw it (STALE) and stores the checklist with the decision (sql/zella_admin_documents.sql). A server without
// those functions gets the earlier screen, unchanged.
import { useCallback, useEffect, useRef, useState } from "react";
import "../OwnerPages.css";
import "./spaces/spaces.css";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { Pill } from "../OwnerOverview";
import { Icon } from "../BusinessUI";
import { useDialogFocus } from "../useDialogFocus";
import { SheetGrip } from "../navigation/SheetGrip";
import { friendlyError } from "./adminOps";
import { isUnknownAction } from "../businessList.js";
import { documentRequestNotice } from "../businessLifecycle.js";
import VerificationQueue from "../VerificationQueue";
import MissingDocuments from "../MissingDocuments";
import IndustryBadge from "./spaces/IndustryBadge.jsx";
import { identityOf } from "./spaces/identity.js";
import { useMedia } from "./spaces/media.js";
import { CHECKS, ageTone, ageWords, checksComplete, decideError, deskState, kindLabel, outcomeUnknown, previewKind, sameBusiness } from "./verification.js";
import { formatInstant, viewerZone } from "../lib/time";

const TABS = [["pending_review", "Waiting"], ["rejected", "Rejected"], ["verified", "Verified"], ["all", "All"], ["missing", "Missing documents"]];
const STATUS = { pending_review: ["warning", "Waiting for review"], verified: ["success", "Verified"], rejected: ["danger", "Rejected"] };
const SIZE = 25;
const when = (v) => (v ? formatInstant(v, viewerZone(), { label: true }) : "");   // the viewer's zone, labelled (AA23)
const kb = (n) => (typeof n === "number" ? `${Math.max(1, Math.round(n / 1024)).toLocaleString("en-US")} KB` : "");

export default function VerificationDesk({ onOpenBusiness, onOpenSetup }) {
  const wide = useMedia("(min-width: 900px)");
  const [status, setStatus] = useState("pending_review");
  const [page, setPage] = useState(0);
  // opened from a business's page with ?business=<id>: only that business, until Show all (BIZ-31)
  const [business, setBusiness] = useState(() => new URLSearchParams(window.location.search).get("business"));
  const [reply, setAnswer] = useState(null);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);
  const [chosenId, setChosenId] = useState(null);
  const [notice, setNotice] = useState("");
  const [refreshKey, setRefreshKey] = useState(0);
  const request = useRef(0);
  const rowRefs = useRef(new Map());
  const focusRow = useRef(null);
  const noticeRef = useRef(null);
  const focusNotice = useRef(false);

  const load = useCallback(async () => {
    const mine = ++request.current;
    setLoading(true);
    try {
      const a = await callOwnerFunction("documents_page", { status: status === "missing" ? "pending_review" : status, page, size: SIZE, ...(business ? { businessId: business } : {}) });
      if (mine !== request.current) return;
      setAnswer(a);
      setError(sameBusiness(a, business) ? "" : "This list couldn't be limited to one business. Use Show all.");
    } catch (e) {
      if (mine !== request.current) return;
      // an older server doesn't know documents_page: it gets the earlier screen, not an error
      if (isUnknownAction(e)) { setAnswer({ available: false }); setError(""); return; }
      setError(friendlyError(e));
    } finally {
      if (mine === request.current) setLoading(false);
    }
  }, [status, page, business]);
  useEffect(() => { load(); }, [load]);
  // a decision that ends after the admin chose another list reloads the list chosen now, never the one it started on
  const loadRef = useRef(load);
  useEffect(() => { loadRef.current = load; }, [load]);
  // focus after the screen changes (I4): back to the row the admin left, or to what a decision did
  useEffect(() => {
    if (focusRow.current && !chosenId) { const id = focusRow.current; focusRow.current = null; rowRefs.current.get(id)?.focus(); }
    if (focusNotice.current && notice) { focusNotice.current = false; noticeRef.current?.focus(); }
  });

  // an answer for another business (or for every business while one was asked for) is never shown as this one
  const answer = sameBusiness(reply, business) ? reply : null;
  if (answer && answer.available === false) return <VerificationQueue onOpenBusiness={onOpenBusiness} onOpenSetup={onOpenSetup} />;

  // rows from the previous list can't be opened while the next one loads (M1)
  const asked = status === "missing" ? "pending_review" : status;
  const current = answer?.status === undefined || answer.status === asked;
  const rows = current && Array.isArray(answer?.rows) ? answer.rows : [];
  const state = deskState({ answer: current ? answer : null, error, loading });
  // nothing is opened until the admin chooses a document: opening one asks for a link, which is recorded
  const shown = rows.find((r) => r.id === chosenId) ?? null;
  const totals = answer?.totals ?? {};
  const total = typeof answer?.total === "number" ? answer.total : null;
  const choose = (id) => { setChosenId(id); setNotice(""); };
  const back = () => { focusRow.current = chosenId; setChosenId(null); };
  const say = (message) => { focusNotice.current = true; setNotice(message); };
  const decided = async (message) => { say(message); setChosenId(null); await loadRef.current(); };
  // the answer was lost: say so, reload, and keep the document open so its status shows (I5)
  const unsure = async (message) => { say(message); await loadRef.current(); };
  const showAll = () => {
    setBusiness(null); setPage(0); setChosenId(null); setNotice("");
    window.history.replaceState(null, "", window.location.pathname);
  };
  const refresh = () => { setRefreshKey((k) => k + 1); load(); };
  const pick = (key) => { setStatus(key); setPage(0); setChosenId(null); setNotice(""); };
  const chipKeys = (e) => {
    const i = TABS.findIndex(([k]) => k === status);
    const to = { ArrowRight: i + 1, ArrowDown: i + 1, ArrowLeft: i - 1, ArrowUp: i - 1, Home: 0, End: TABS.length - 1 }[e.key];
    if (to === undefined) return;
    e.preventDefault();
    const n = (to + TABS.length) % TABS.length;
    pick(TABS[n][0]);
    e.currentTarget.querySelectorAll('[role="radio"]')[n]?.focus();
  };

  return (
    <section className="owner-page sp-vdesk">
      <div className="sp-bpage-head sp-vdesk-head">
        <div className="sp-vdesk-title">
          <h1 className="sp-bpage-title">Verification</h1>
          {typeof totals.pending_review === "number" && <Pill tone={totals.pending_review ? "warning" : "success"}>{totals.pending_review.toLocaleString("en-US")} waiting</Pill>}
          {answer?.oldestPendingAt && <span className="op-muted">Oldest waiting since {when(answer.oldestPendingAt)}</span>}
        </div>
        <button type="button" className="owner-secondary-button" onClick={refresh} disabled={loading}>{loading ? "Loading…" : <><Icon name="refresh" size="sm" />Refresh</>}</button>
      </div>

      <div className="sp-stages" role="radiogroup" aria-label="Documents" onKeyDown={chipKeys}>
        {TABS.map(([key, label]) => (
          <button key={key} type="button" role="radio" aria-checked={status === key} tabIndex={status === key ? 0 : -1}
            className={`sp-stage${status === key ? " is-on" : ""}`} onClick={() => pick(key)}>
            <span>{label}</span>{typeof totals[key] === "number" && <b>{totals[key].toLocaleString("en-US")}</b>}
          </button>
        ))}
      </div>
      {/* the one business filter, with Show all, on every list and also when the list failed, so it can always be cleared */}
      {business && (
        <div className="ic-notice op-gap" role="status">
          <span>{status === "missing" ? "The counts are for one business. Missing documents lists every business."
            : answer && rows.length ? `Showing one business: ${rows[0].business_name}.` : "Showing one business."}</span>{" "}
          <button type="button" className="owner-secondary-button op-small" onClick={showAll}>Show all</button>
        </div>
      )}
      {notice && <div className="ic-notice op-gap" role="status" tabIndex={-1} ref={noticeRef}>{notice}</div>}
      {error && <div className="owner-form-error op-gap" role="alert">{state === "stale" ? "The list couldn't be refreshed. It shows what was there before." : "Documents didn't load."} {error} <button type="button" className="op-link" onClick={load}>Try again</button></div>}

      {status === "missing" ? <MissingDocuments key={refreshKey} onOpenBusiness={onOpenBusiness} /> : (
        <div className="sp-desk" data-wide={wide ? "true" : "false"}>
          {(wide || !shown) && (
            <section className="sp-desk-list" aria-label="Documents">
              {state === "loading" ? <div className="owner-empty-state" role="status" aria-busy="true"><strong>Loading documents…</strong></div>
                : state === "error" ? <div className="owner-empty-state"><strong>Documents didn't load</strong><p>Nothing is shown until the list loads. Try again above.</p></div>
                : !rows.length ? (
                  <div className="owner-empty-state">
                    <strong>{status === "pending_review" ? "Nothing is waiting for review" : "No documents here"}</strong>
                    <p>{status === "pending_review" ? "Documents owners upload in setup appear here, oldest first." : "Choose another list above."}</p>
                  </div>
                ) : (
                  <ul className="sp-blist" role="list">
                    {rows.map((r) => {
                      const [tone, label] = STATUS[r.status] ?? ["neutral", r.status];
                      return (
                        <li key={r.id}>
                          <button type="button" className="sp-brow" ref={(el) => (el ? rowRefs.current.set(r.id, el) : rowRefs.current.delete(r.id))} aria-current={r.id === chosenId ? "true" : undefined} onClick={() => choose(r.id)}>
                            <IndustryBadge identity={identityOf(r)} name={r.business_name} />
                            <span className="sp-brow-text"><b>{r.business_name}</b><small>{kindLabel(r.kind)}, {r.industry_name ?? "No industry"}</small></span>
                            {r.status === "pending_review" ? <Pill tone={ageTone(r.age_seconds)}>{ageWords(r.age_seconds)}</Pill> : <Pill tone={tone}>{label}</Pill>}
                          </button>
                        </li>
                      );
                    })}
                  </ul>
                )}
              {total !== null && total > SIZE && (
                <div className="sp-desk-foot">
                  <span>Showing {(answer.page * SIZE + 1).toLocaleString("en-US")} to {Math.min(total, (answer.page + 1) * SIZE).toLocaleString("en-US")} of {total.toLocaleString("en-US")}</span>
                  <div className="bl-pager">
                    <button type="button" className="owner-secondary-button sm" disabled={loading || answer.page === 0} onClick={() => setPage(answer.page - 1)}>Previous</button>
                    <button type="button" className="owner-secondary-button sm" disabled={loading || (answer.page + 1) * SIZE >= total} onClick={() => setPage(answer.page + 1)}>Next</button>
                  </div>
                </div>
              )}
            </section>
          )}
          {shown ? (
            <DocumentPanel key={shown.id} doc={shown} onBack={wide ? null : back} onOpenBusiness={onOpenBusiness}
              onDecided={decided} onUnsure={unsure} onNotice={say} />
          ) : wide && rows.length > 0 && (
            <section className="sp-preview sp-preview-empty" aria-label="Document"><p className="sp-preview-msg">Choose a document to see it and decide.</p></section>
          )}
        </div>
      )}
    </section>
  );
}

// One document: its details, the file (images inline; any other file opens in a new tab with a link asked for when
// the admin opens it, I6, since each link is recorded and works for a minute), and for one waiting for review, the
// checklist and the decision. A rejected document can ask the owner for a new copy (I7).
function DocumentPanel({ doc, onBack, onOpenBusiness, onDecided, onUnsure, onNotice }) {
  const kind = previewKind(doc.mime_type);
  const [view, setView] = useState({ url: "", error: "", loading: kind === "image" });
  const [checks, setChecks] = useState({});
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  const [rejecting, setRejecting] = useState(false);
  const inFlight = useRef(false);
  const titleRef = useRef(null);
  const waiting = doc.status === "pending_review";

  // on a phone the list is gone once a document opens: focus its title so the reader starts here (I4)
  useEffect(() => { if (onBack) titleRef.current?.focus(); }, [onBack]);

  // an image's one minute link (document_view, recorded), asked for again with Try again
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    if (kind !== "image") return undefined;
    let live = true;
    callOwnerFunction("document_view", { documentId: doc.id })
      .then(({ url }) => { if (live) setView({ url, error: "", loading: false }); })
      .catch((e) => { console.error("Document view failed", e); if (live) setView({ url: "", error: "failed", loading: false }); });
    return () => { live = false; };
  }, [doc.id, kind, attempt]);
  const retryImage = () => { setView({ url: "", error: "", loading: true }); setAttempt((n) => n + 1); };

  // other files: the tab opens on the click (so it isn't blocked), then goes to the link once it arrives
  async function openFile() {
    if (inFlight.current) return;
    inFlight.current = true; setView({ url: "", error: "", loading: true });
    const tab = window.open("", "_blank");
    try {
      const { url } = await callOwnerFunction("document_view", { documentId: doc.id });
      if (tab) { tab.opener = null; tab.location.href = url; setView({ url: "", error: "", loading: false }); }
      else setView({ url, error: "", loading: false });   // the tab was blocked: offer the link itself
    } catch (e) {
      console.error("Document view failed", e);
      tab?.close();
      setView({ url: "", error: "failed", loading: false });
    } finally { inFlight.current = false; }
  }

  async function decide(decision, reason = "") {
    if (inFlight.current) return;   // a second click while the first is saving does nothing
    inFlight.current = true; setBusy(true); setProblem("");
    try {
      await callOwnerFunction("document_decide", { documentId: doc.id, decision, expectedStatus: doc.status, reason, checks });
      await onDecided(`${decision === "verify" ? "Verified" : "Rejected"}: ${kindLabel(doc.kind)} for ${doc.business_name}.`);
    } catch (e) {
      const words = decideError(e);
      if (["STALE", "REPLACED", "NOT_FOUND"].includes(e?.code)) await onDecided(words);
      else if (outcomeUnknown(e)) { setRejecting(false); await onUnsure(words); }
      else setProblem(words);
    } finally { inFlight.current = false; setBusy(false); }
  }

  async function askForCopy() {
    if (inFlight.current) return;
    inFlight.current = true; setBusy(true); setProblem("");
    try {
      const r = await callOwnerFunction("document_request", { businessId: doc.business_id });
      onNotice(documentRequestNotice(r));
    } catch (e) { setProblem(friendlyError(e)); }
    finally { inFlight.current = false; setBusy(false); }
  }

  const showAgain = kind === "image" ? retryImage : openFile;
  const cantShow = <p className="owner-form-error" role="alert">The document can't be shown right now. Nothing was changed. <button type="button" className="op-link" onClick={showAgain}>Try again</button></p>;
  return (
    <section className="sp-preview sp-docpanel" role="region" aria-labelledby="sp-doc-title">
      <header className="sp-doc-head">
        {onBack && <button type="button" className="op-back" onClick={onBack}><Icon name="arrow_back" size="sm" />Documents</button>}
        <h2 id="sp-doc-title" tabIndex={-1} ref={titleRef}>{kindLabel(doc.kind)}</h2>
        <p className="op-muted">
          <button type="button" className="op-link" onClick={() => onOpenBusiness(doc.business_id)}>{doc.business_name}</button>
          {", uploaded "}{when(doc.created_at)}{doc.file_name ? `, ${doc.file_name}` : ""}{doc.size_bytes ? `, ${kb(doc.size_bytes)}` : ""}
        </p>
      </header>
      <div className="sp-doc-view">
        {view.loading ? <p className="op-muted" role="status" aria-busy="true">Getting the document…</p>
          : view.error ? cantShow
          : kind === "image" ? <img src={view.url} alt={`${kindLabel(doc.kind)} for ${doc.business_name}`} onError={() => setView({ url: "", error: "failed", loading: false })} />
          : view.url ? <p><a className="owner-secondary-button" href={view.url} target="_blank" rel="noopener noreferrer">Open document</a> <span className="op-muted">Your browser blocked the new tab. This link works for one minute.</span></p>
          : <p><button type="button" className="owner-secondary-button" onClick={openFile}><Icon name="open_in_new" size="sm" />Open document</button> <span className="op-muted">It opens in a new tab. Each opening is recorded.</span></p>}
      </div>
      {waiting ? (
        <>
          <fieldset className="sp-doc-checks">
            <legend>Before you verify</legend>
            {CHECKS.map((c) => (
              <label key={c.key}><input type="checkbox" checked={checks[c.key] === true} disabled={busy}
                onChange={(e) => setChecks((x) => ({ ...x, [c.key]: e.target.checked }))} /> {c.label}</label>
            ))}
          </fieldset>
          {problem && !rejecting && <p className="owner-form-error" role="alert">{problem}</p>}
          <div className="sp-doc-decide">
            <span className="op-muted">Verify records who checked and when. Reject asks for a reason the owner sees.</span>
            <span className="sp-doc-buttons">
              <button type="button" className="owner-secondary-button sp-quiet-danger" disabled={busy} onClick={() => setRejecting(true)}>Reject</button>
              <button type="button" className="owner-primary-button" disabled={busy || !checksComplete(checks)} onClick={() => decide("verify")}>{busy ? "Saving…" : "Verify"}</button>
            </span>
          </div>
        </>
      ) : (
        <div className="sp-doc-done">
          <Pill tone={STATUS[doc.status]?.[0] ?? "neutral"}>{STATUS[doc.status]?.[1] ?? doc.status}</Pill>
          {doc.reviewed_at && <span className="op-muted">Decided {when(doc.reviewed_at)}</span>}
          {doc.review_note && <p>Reason: {doc.review_note}</p>}
          {doc.status === "rejected" && (
            <button type="button" className="owner-secondary-button" disabled={busy} onClick={askForCopy}>{busy ? "Asking…" : "Ask for a new copy"}</button>
          )}
          {problem && <p className="owner-form-error" role="alert">{problem}</p>}
        </div>
      )}
      {rejecting && <RejectDialog busy={busy} problem={problem} onClose={() => { setRejecting(false); setProblem(""); }} onReject={(reason) => decide("reject", reason)} />}
    </section>
  );
}

function RejectDialog({ busy, problem, onClose, onReject }) {
  const [reason, setReason] = useState("");
  const ref = useDialogFocus(onClose, busy);
  const short = reason.trim().length < 10;
  return (
    <div className="owner-modal-overlay" onMouseDown={(e) => e.target === e.currentTarget && !busy && onClose()}>
      <div className="bd-confirm owner-modal danger" ref={ref} tabIndex={-1} role="dialog" aria-modal="true" aria-labelledby="sp-reject-title">
        <SheetGrip />
        <h2 id="sp-reject-title">Reject this document</h2>
        <label className="owner-field"><span>Reason the owner sees</span>
          <textarea data-autofocus rows={4} maxLength={500} value={reason} onChange={(e) => setReason(e.target.value)} />
        </label>
        <p className="op-muted">10 to 500 characters. Say what's wrong and what to upload instead.</p>
        {problem && <p className="owner-form-error" role="alert">{problem}</p>}
        <div className="ic-actions">
          <button type="button" className="owner-secondary-button" onClick={onClose} disabled={busy}>Keep it waiting</button>
          <button type="button" className="owner-primary-button" disabled={busy || short} onClick={() => onReject(reason.trim())}>{busy ? "Saving…" : "Reject"}</button>
        </div>
      </div>
    </div>
  );
}
