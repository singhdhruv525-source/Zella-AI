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
import { Popup, FootNote, Saving } from "../ui/Popup";
import { Alert, CheckRow, DocSheet, Field, Fill, IconRow, IconRows, Tag, What } from "../ui/PopupParts";
import { friendlyError } from "./adminOps";
import { isUnknownAction } from "../businessList.js";
import { documentRequestNotice } from "../businessLifecycle.js";
import VerificationQueue from "../VerificationQueue";
import MissingDocuments from "../MissingDocuments";
import IndustryBadge from "./spaces/IndustryBadge.jsx";
import { identityOf } from "./spaces/identity.js";
import { useMedia } from "./spaces/media.js";
import { CHECKS, ageTone, ageWords, checksComplete, decideError, deskState, kindLabel, listOutdated, outcomeUnknown, previewKind, sameBusiness } from "./verification.js";
import { formatInstant, viewerZone } from "../lib/time";

const TABS = [["pending_review", "Waiting"], ["rejected", "Rejected"], ["verified", "Verified"], ["all", "All"], ["missing", "Missing documents"]];
const STATUS = { pending_review: ["warning", "Waiting for review"], verified: ["success", "Verified"], rejected: ["danger", "Rejected"] };
const SIZE = 25;
const when = (v) => (v ? formatInstant(v, viewerZone(), { label: true }) : "");   // the viewer's zone, labelled (AA23)
const kb = (n) => (typeof n === "number" ? `${Math.max(1, Math.round(n / 1024)).toLocaleString("en-US")} KB` : "");

export default function VerificationDesk({ onOpenBusiness, onOpenSetup }) {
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
  // a decision that closes the document: the page's notice, focused. While the document stays open, its pop-up shows
  // the notice and focus stays in it (tell); the page shows it once the pop-up is closed.
  const say = (message) => { focusNotice.current = true; setNotice(message); };
  const tell = (message) => setNotice(message);
  const decided = async (message) => { say(message); setChosenId(null); await loadRef.current(); };
  // the answer was lost: say so, reload, and keep the document open so its status shows (I5)
  const unsure = async (message) => { tell(message); await loadRef.current(); };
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
      {notice && !shown && <div className="ic-notice op-gap" role="status" tabIndex={-1} ref={noticeRef}>{notice}</div>}
      {error && <div className="owner-form-error op-gap" role="alert">{state === "stale" ? "The list couldn't be refreshed. It shows what was there before." : "Documents didn't load."} {error} <button type="button" className="op-link" onClick={load}>Try again</button></div>}

      {status === "missing" ? <MissingDocuments key={refreshKey} onOpenBusiness={onOpenBusiness} /> : (
        <div className="sp-desk">
          {(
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
          {shown && (
            <DocumentPanel key={shown.id} doc={shown} onBack={back} onOpenBusiness={onOpenBusiness}
              onDecided={decided} onUnsure={unsure} onNotice={tell} notice={notice} />
          )}
        </div>
      )}
    </section>
  );
}

// One document: its details, the file (images inline; any other file opens in a new tab with a link asked for when
// the admin opens it, I6, since each link is recorded and works for a minute), and for one waiting for review, the
// checklist and the decision. A rejected document can ask the owner for a new copy (I7).
function DocumentPanel({ doc, onBack, onOpenBusiness, onDecided, onUnsure, onNotice, notice }) {
  const kind = previewKind(doc.mime_type);
  const [view, setView] = useState({ url: "", error: "", loading: kind === "image" });
  const [checks, setChecks] = useState({});
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  const [rejecting, setRejecting] = useState(false);
  const inFlight = useRef(false);
  const waiting = doc.status === "pending_review";
  // what happened while the pop-up stays open is shown in it, and focus goes there (the button that asked waited and
  // lost focus); never to the page under the pop-up
  const noticeBox = useRef(null);
  useEffect(() => { if (notice) noticeBox.current?.focus(); }, [notice]);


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
      if (listOutdated(e)) await onDecided(words);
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
  const cantShow = <Alert tone="d">The document can&apos;t be shown right now. Nothing was changed. <button type="button" className="zp-link" onClick={showAgain}>Try again</button></Alert>;
  const [tone, word] = { pending_review: ["w", "Waiting"], verified: ["ok", "Verified"], rejected: ["d", "Rejected"] }[doc.status] ?? ["", STATUS[doc.status]?.[1] ?? "Unknown"];
  const ticked = CHECKS.filter((c) => checks[c.key] === true).length;
  const fileChip = [doc.file_name, doc.size_bytes ? kb(doc.size_bytes) : ""].filter(Boolean).join(", ");
  return (
    <Popup size="narrow" tint="cust" icon="description" eyebrow={<span>Verification desk</span>} title={kindLabel(doc.kind)} busy={busy} onClose={onBack}
      sub={<><Tag tone={tone}>{word}</Tag><span>{doc.business_name}, uploaded {when(doc.created_at)}</span></>}
      footer={waiting ? (
        <>
          <button type="button" className="zp-btn quiet" disabled={busy} onClick={() => setRejecting(true)}>Reject</button>
          <FootNote>{checksComplete(checks) ? "Verify records who checked and when." : `Tick all ${CHECKS.length} to verify.`}</FootNote>
          <button type="button" className="zp-btn" disabled={busy || !checksComplete(checks)} onClick={() => decide("verify")}>{busy ? <Saving /> : "Verify"}</button>
        </>
      ) : (
        <>
          <button type="button" className="zp-btn ghost" onClick={onBack}>Back to documents</button>
          <span className="zp-sp" />
          <button type="button" className="zp-btn" onClick={() => onOpenBusiness(doc.business_id)}>Open business</button>
        </>
      )}>
      {notice && <div tabIndex={-1} ref={noticeBox}><Alert tone="n" role="status">{notice}</Alert></div>}
      {view.loading ? <div className="zp-doc" role="status" aria-busy="true"><Tag>Loading</Tag><span className="zp-muted">Getting the document. This takes a moment.</span></div>
        : view.error ? cantShow
        : kind === "image" ? <div className="zp-doc"><img className="zp-docimg" src={view.url} alt={`${kindLabel(doc.kind)} for ${doc.business_name}`} onError={() => setView({ url: "", error: "failed", loading: false })} />{fileChip && <Tag tone="plain">{fileChip}</Tag>}</div>
        : (
          <DocSheet name={doc.file_name || kindLabel(doc.kind)} size={doc.size_bytes ? kb(doc.size_bytes) : ""}>
            {view.url ? <><a className="zp-btn ghost sm" href={view.url} target="_blank" rel="noopener noreferrer">Open document</a><span className="zp-muted">Your browser blocked the new tab. This link works for one minute.</span></>
              : <><button type="button" className="zp-btn ghost sm" onClick={openFile}><Icon name="open_in_new" size="sm" />Open document</button><span className="zp-muted">It opens in a new tab. Each opening is recorded.</span></>}
          </DocSheet>
        )}
      {waiting ? (
        <>
          <Fill label="Before you verify" value={`${ticked} of ${CHECKS.length} checks`} part={ticked / CHECKS.length} />
          <fieldset className="zp-fg" style={{ gap: "var(--zella-space-2)" }}>
            <legend className="zp-sr">Before you verify</legend>
            {CHECKS.map((c) => (
              <CheckRow key={c.key} checked={checks[c.key] === true} disabled={busy} onChange={(v) => setChecks((x) => ({ ...x, [c.key]: v }))}>{c.label}</CheckRow>
            ))}
          </fieldset>
          {problem && !rejecting && <Alert tone="d" title="Not decided">{problem}</Alert>}
          <p className="zp-muted">Reject asks for a reason the owner sees.</p>
        </>
      ) : (
        <>
          <IconRows>
            <IconRow icon="flag" label="Decision" value={STATUS[doc.status]?.[1] ?? doc.status} right={<Tag tone={tone}>{word}</Tag>} />
            {doc.reviewed_at && <IconRow icon="event" label="Decided" value={when(doc.reviewed_at)} />}
            {doc.review_note && <IconRow icon="chat" label="Reason" value={doc.review_note} />}
          </IconRows>
          {doc.status === "rejected" && (
            <div><button type="button" className="zp-btn ghost" disabled={busy} onClick={askForCopy}>{busy ? <Saving>Asking</Saving> : "Ask for a new copy"}</button></div>
          )}
          {problem && <Alert tone="d" title="Not done">{problem}</Alert>}
        </>
      )}
      <IconRows>
        <IconRow icon="storefront" label="Business" value={<button type="button" className="zp-link" onClick={() => onOpenBusiness(doc.business_id)}>{doc.business_name}</button>} />
      </IconRows>
      {rejecting && <RejectDialog busy={busy} problem={problem} onClose={() => { setRejecting(false); setProblem(""); }} onReject={(reason) => decide("reject", reason)} />}
    </Popup>
  );
}

function RejectDialog({ busy, problem, onClose, onReject }) {
  const [reason, setReason] = useState("");
  const short = reason.trim().length < 10;
  return (
    <Popup size="dialog" tint="danger" icon="gpp_bad" title="Reject this document" eyebrow={<Tag tone="d">The owner sees the reason</Tag>} busy={busy} dirty={Boolean(reason.trim())} onClose={onClose}
      footer={<>
        <button type="button" className="zp-btn ghost" data-safe onClick={onClose} disabled={busy}>Keep it waiting</button>
        <span className="zp-sp" />
        <button type="button" className="zp-btn danger" disabled={busy || short} onClick={() => onReject(reason.trim())}>{busy ? <Saving /> : "Reject"}</button>
      </>}>
      <What danger items={[["visibility", "The owner sees your reason in setup"], ["upload_file", "They can't finish setup until a new copy is uploaded"]]} />
      <Field label="Reason the owner sees" icon="chat" hint="10 to 500 characters. Say what's wrong and what to upload instead.">
        <textarea rows={4} maxLength={500} value={reason} onChange={(e) => setReason(e.target.value)} />
      </Field>
      {problem && <Alert tone="d" title="Not rejected">{problem}</Alert>}
    </Popup>
  );
}
