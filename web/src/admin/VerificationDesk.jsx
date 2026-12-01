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
import VerificationQueue from "../VerificationQueue";
import MissingDocuments from "../MissingDocuments";
import IndustryBadge from "./spaces/IndustryBadge.jsx";
import { identityOf } from "./spaces/identity.js";
import { useMedia } from "./spaces/media.js";
import { CHECKS, ageTone, ageWords, checksComplete, decideError, kindLabel, previewKind } from "./verification.js";

const TABS = [["pending_review", "Waiting"], ["rejected", "Rejected"], ["verified", "Verified"], ["all", "All"], ["missing", "Missing documents"]];
const STATUS = { pending_review: ["warning", "Waiting for review"], verified: ["success", "Verified"], rejected: ["danger", "Rejected"] };
const SIZE = 25;
const when = (v) => (v ? new Date(v).toLocaleString(undefined, { dateStyle: "medium", timeStyle: "short" }) : "");
const kb = (n) => (typeof n === "number" ? `${Math.max(1, Math.round(n / 1024)).toLocaleString("en-US")} KB` : "");

export default function VerificationDesk({ onOpenBusiness, onOpenSetup }) {
  const wide = useMedia("(min-width: 900px)");
  const [status, setStatus] = useState("pending_review");
  const [page, setPage] = useState(0);
  const [answer, setAnswer] = useState(null);
  const [error, setError] = useState("");
  const [loading, setLoading] = useState(true);
  const [chosenId, setChosenId] = useState(null);
  const [notice, setNotice] = useState("");
  const request = useRef(0);

  const load = useCallback(async () => {
    const mine = ++request.current;
    setLoading(true);
    try {
      const a = await callOwnerFunction("documents_page", { status: status === "missing" ? "pending_review" : status, page, size: SIZE });
      if (mine !== request.current) return;
      setAnswer(a); setError("");
    } catch (e) {
      if (mine !== request.current) return;
      setError(friendlyError(e));
    } finally {
      if (mine === request.current) setLoading(false);
    }
  }, [status, page]);
  useEffect(() => { load(); }, [load]);

  if (answer && answer.available === false) return <VerificationQueue onOpenBusiness={onOpenBusiness} onOpenSetup={onOpenSetup} />;

  const rows = Array.isArray(answer?.rows) ? answer.rows : [];
  // nothing is opened until the admin chooses a document: opening one asks for a link, which is recorded
  const shown = rows.find((r) => r.id === chosenId) ?? null;
  const totals = answer?.totals ?? {};
  const total = typeof answer?.total === "number" ? answer.total : null;
  const choose = (id) => { setChosenId(id); setNotice(""); };
  const decided = async (message, reload = true) => { setNotice(message); setChosenId(null); if (reload) await load(); };

  return (
    <section className="owner-page sp-vdesk">
      <div className="sp-bpage-head sp-vdesk-head">
        <div className="sp-vdesk-title">
          <h1 className="sp-bpage-title">Verification</h1>
          {typeof totals.pending_review === "number" && <Pill tone={totals.pending_review ? "warning" : "success"}>{totals.pending_review.toLocaleString("en-US")} waiting</Pill>}
          {answer?.oldestPendingAt && <span className="op-muted">Oldest waiting since {when(answer.oldestPendingAt)}</span>}
        </div>
        <button type="button" className="owner-secondary-button" onClick={load} disabled={loading}>{loading ? "Loading…" : <><Icon name="refresh" size="sm" />Refresh</>}</button>
      </div>

      <div className="sp-stages" role="radiogroup" aria-label="Documents">
        {TABS.map(([key, label]) => (
          <button key={key} type="button" role="radio" aria-checked={status === key} tabIndex={status === key ? 0 : -1}
            className={`sp-stage${status === key ? " is-on" : ""}`} onClick={() => { setStatus(key); setPage(0); setChosenId(null); setNotice(""); }}>
            <span>{label}</span>{typeof totals[key] === "number" && <b>{totals[key].toLocaleString("en-US")}</b>}
          </button>
        ))}
      </div>
      {notice && <div className="ic-notice op-gap" role="status">{notice}</div>}
      {error && <div className="owner-form-error op-gap" role="alert">Documents didn't load: {error} <button type="button" className="op-link" onClick={load}>Try again</button></div>}

      {status === "missing" ? <MissingDocuments onOpenBusiness={onOpenBusiness} /> : (
        <div className="sp-desk" data-wide={wide ? "true" : "false"}>
          {(wide || !shown) && (
            <section className="sp-desk-list" aria-label="Documents">
              {!answer && loading ? <div className="owner-empty-state" role="status" aria-busy="true"><strong>Loading documents…</strong></div>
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
                          <button type="button" className="sp-brow" aria-current={r.id === chosenId ? "true" : undefined} onClick={() => choose(r.id)}>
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
            <DocumentPanel key={shown.id} doc={shown} onBack={wide ? null : () => setChosenId(null)} onOpenBusiness={onOpenBusiness}
              onDecided={decided} onReload={load} />
          ) : wide && rows.length > 0 && (
            <section className="sp-preview sp-preview-empty" aria-label="Document"><p className="sp-preview-msg">Choose a document to see it and decide.</p></section>
          )}
        </div>
      )}
    </section>
  );
}

// One document: its details, the file (images inline, other files in a new tab with a link that works for a minute),
// and for one waiting for review, the checklist and the decision.
function DocumentPanel({ doc, onBack, onOpenBusiness, onDecided, onReload }) {
  const [view, setView] = useState({ url: "", error: "", loading: true });
  const [checks, setChecks] = useState({});
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  const [rejecting, setRejecting] = useState(false);
  const inFlight = useRef(false);
  const waiting = doc.status === "pending_review";

  // the one minute link (document_view, recorded); asked for again with Try again
  const [attempt, setAttempt] = useState(0);
  useEffect(() => {
    let live = true;
    callOwnerFunction("document_view", { documentId: doc.id })
      .then(({ url }) => { if (live) setView({ url, error: "", loading: false }); })
      .catch((e) => { console.error("Document view failed", e); if (live) setView({ url: "", error: "failed", loading: false }); });
    return () => { live = false; };
  }, [doc.id, attempt]);
  const showAgain = () => { setView({ url: "", error: "", loading: true }); setAttempt((n) => n + 1); };

  async function decide(decision, reason = "") {
    if (inFlight.current) return;   // a second click while the first is saving does nothing
    inFlight.current = true; setBusy(true); setProblem("");
    try {
      await callOwnerFunction("document_decide", { documentId: doc.id, decision, expectedStatus: doc.status, reason, checks });
      await onDecided(`${decision === "verify" ? "Verified" : "Rejected"}: ${kindLabel(doc.kind)} for ${doc.business_name}.`);
    } catch (e) {
      const words = decideError(e);
      if (["STALE", "REPLACED", "NOT_FOUND"].includes(e?.code)) await onDecided(words);
      else { setProblem(words); if (e?.code === undefined) onReload(); }
    } finally { inFlight.current = false; setBusy(false); }
  }

  return (
    <section className="sp-preview sp-docpanel" role="region" aria-labelledby="sp-doc-title">
      <header className="sp-doc-head">
        {onBack && <button type="button" className="op-back" onClick={onBack}><Icon name="arrow_back" size="sm" />Documents</button>}
        <h2 id="sp-doc-title">{kindLabel(doc.kind)}</h2>
        <p className="op-muted">
          <button type="button" className="op-link" onClick={() => onOpenBusiness(doc.business_id)}>{doc.business_name}</button>
          {", uploaded "}{when(doc.created_at)}{doc.file_name ? `, ${doc.file_name}` : ""}{doc.size_bytes ? `, ${kb(doc.size_bytes)}` : ""}
        </p>
      </header>
      <div className="sp-doc-view">
        {view.loading ? <p className="op-muted" role="status" aria-busy="true">Getting the document…</p>
          : view.error ? <p className="owner-form-error" role="alert">The document can't be shown right now. Nothing was changed. <button type="button" className="op-link" onClick={showAgain}>Try again</button></p>
          : previewKind(doc.mime_type) === "image" ? <img src={view.url} alt={`${kindLabel(doc.kind)} for ${doc.business_name}`} />
          : <p><a className="owner-secondary-button" href={view.url} target="_blank" rel="noopener noreferrer">Open document</a> <span className="op-muted">The link works for one minute.</span></p>}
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
          {problem && <p className="owner-form-error" role="alert">{problem}</p>}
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
        </div>
      )}
      {rejecting && <RejectDialog busy={busy} problem={problem} onClose={() => setRejecting(false)} onReject={(reason) => decide("reject", reason)} />}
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
