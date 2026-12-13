// The Verification page (/verification), as the shadcn UI Kit's Orders page (owner approved mock-up, 13 Dec 2026:
// /dev/mockups/verification-kit; it replaces the desk layout approved 1 Dec 2026, screen 2): the title, one card with the
// four counts, then a card with the tabs, search, Filters and Refresh above the documents table, each row with Review.
// The reads and the review flow are unchanged: one page at a time with exact totals (documents_page), decisions through
// document_decide, which refuses a decision when the document changed since the admin saw it (STALE) and stores the
// checklist with the decision (sql/zella_admin_documents.sql, applied 9 Dec 2026). Review opens the same document pop-up
// as before. The earlier screen for a server without those functions is gone: every server has them now.
import { useCallback, useEffect, useRef, useState } from "react";
import "../OwnerPages.css";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { Icon } from "../BusinessUI";
import { Popup, FootNote, Saving } from "../ui/Popup";
import { Alert, CheckRow, DocSheet, Field, Fill, IconRow, IconRows, Tag, What } from "../ui/PopupParts";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Notice } from "@/components/zv/Notice.jsx";
import { PageHeader } from "@/components/zv/PageHeader.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { friendlyError } from "./adminOps";
import { isUnknownAction } from "../businessList.js";
import { documentRequestNotice } from "../businessLifecycle.js";
import MissingDocuments from "../MissingDocuments";
import { DocumentsTable, DocumentTabs, ListFooter, ListMessage, ListToolbar, Pager, VerificationStats } from "./VerificationKit.jsx";
import {
  CHECKS, checksComplete, decidedWords, decideError, deskState, emptyWords, fileSize, kindLabel, listFooter, listOutdated, matchesDocument,
  outcomeUnknown, PAGE_SUMMARY, previewKind, reviewLabel, sameBusiness, statCells, statusBadge,
} from "./verification.js";
import { formatInstant, viewerZone } from "../lib/time";

const SIZE = 25;
// a server without the desk's functions, said in words, never an empty list (UX-1); there is no earlier screen now
const OUTDATED = "The Verification desk needs the latest Zella Voice update. Nothing was changed.";
const when = (v) => (v ? formatInstant(v, viewerZone(), { label: true }) : "");   // the viewer's zone, labelled (AA23)

export default function VerificationDesk({ onOpenBusiness }) {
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
  // search and the kind filter work on what is loaded: neither read searches on the server (said on screen)
  const [query, setQuery] = useState("");
  const [kind, setKind] = useState("");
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
      // an edge function whose database lacks zella_admin_documents_page answers { available: false }
      if (a?.available === false) { setAnswer(null); setError(OUTDATED); return; }
      setAnswer(a);
      setError(sameBusiness(a, business) ? "" : "This list couldn't be limited to one business. Use Show all.");
    } catch (e) {
      if (mine !== request.current) return;
      // a server without documents_page is said in words, never an empty list (UX-1); there is no earlier screen now
      setError(isUnknownAction(e) ? OUTDATED : friendlyError(e));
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

  // rows from the previous list can't be opened while the next one loads (M1)
  const asked = status === "missing" ? "pending_review" : status;
  const current = answer?.status === undefined || answer.status === asked;
  const rows = current && Array.isArray(answer?.rows) ? answer.rows : [];
  const state = deskState({ answer: current ? answer : null, error, loading });
  // nothing is opened until the admin chooses a document: opening one asks for a link, which is recorded
  const shown = rows.find((r) => r.id === chosenId) ?? null;
  const total = typeof answer?.total === "number" ? answer.total : null;
  // the four numbers and the tab counts: the server's exact totals, for one business when one is asked for
  const cells = statCells({ totals: answer?.totals, oldestPendingAt: answer?.oldestPendingAt });
  const filtering = Boolean(query.trim() || kind);
  const visible = rows.filter((r) => matchesDocument(r, { query, kind }));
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
  const clear = () => { setQuery(""); setKind(""); };
  const missing = status === "missing";

  return (
    <section className="owner-page zv tw:flex tw:flex-col">
      <PageHeader title="Verification" summary={PAGE_SUMMARY} />
      <div className="tw:flex tw:flex-col tw:gap-4">
        {/* the one business filter, with Show all, on every list and also when the list failed, so it can always be cleared */}
        {business && (
          <Notice icon="filter_alt" action={<Button type="button" variant="outline" size="sm" onClick={showAll}>Show all</Button>}>
            <span>{missing ? "The counts are for one business. Missing documents lists every business."
              : answer && rows.length ? `Showing one business: ${rows[0].business_name}.` : "Showing one business."}</span>
          </Notice>
        )}

        <VerificationStats cells={cells} loading={!answer && loading} />

        <Card className="zv tw:gap-0 tw:overflow-clip tw:py-0 tw:shadow-[var(--zella-shadow-md)]">
          <ListToolbar tabs={<DocumentTabs status={status} totals={answer?.totals} onPick={pick} idBase="verif" />}
            query={query} onQuery={setQuery} searchLabel={missing ? "Search businesses" : "Search this page"}
            kind={kind} onKind={setKind} filterHint={missing ? "Shows the businesses still missing that kind." : "Filters the documents loaded on this page."}
            onRefresh={refresh} loading={loading} />

          <div id="verif-panel" role="tabpanel" tabIndex={0} aria-labelledby={`verif-tab-${status}`} className="tw:flex tw:min-w-0 tw:flex-col tw:border-t tw:border-border">
            {((notice && !shown) || state === "stale" || (missing && error)) && (
              <div className="tw:flex tw:flex-col tw:gap-3 tw:px-5 tw:py-4">
                {notice && !shown && <Notice icon="info" tabIndex={-1} ref={noticeRef}>{notice}</Notice>}
                {/* a refresh that failed keeps the rows it had, said to be out of date (UX-1) */}
                {!missing && state === "stale" && (
                  <Notice tone="warning" icon="history" role="alert"
                    action={<Button type="button" variant="outline" size="sm" onClick={load} disabled={loading}>{loading ? "Trying again…" : "Try again"}</Button>}>
                    <span>The list couldn&apos;t be refreshed. It shows what was there before. {error}</span>
                  </Notice>
                )}
                {/* Missing documents has its own list; the counts above it come from the documents read */}
                {missing && error && (
                  <Notice tone="warning" icon="history" role="alert"
                    action={<Button type="button" variant="outline" size="sm" onClick={load} disabled={loading}>{loading ? "Trying again…" : "Try again"}</Button>}>
                    <span>The counts didn&apos;t load. {error}</span>
                  </Notice>
                )}
              </div>
            )}

            {missing ? <MissingDocuments key={refreshKey} onOpenBusiness={onOpenBusiness} query={query} kind={kind} onClear={clear} />
              : state === "loading" ? <StateView state="loading" rows={5} />
              : state === "error" ? <StateView state="error" title="Documents didn't load" detail={error || undefined} onRetry={load} retrying={loading} />
              : !visible.length ? (
                <ListMessage icon="inbox" {...emptyWords(status, filtering)}
                  action={filtering ? <Button type="button" variant="outline" className="tw:mt-2" onClick={clear}>Clear search and filters</Button> : null} />
              ) : (
                <DocumentsTable rows={visible} status={status}
                  renderAction={(r) => (
                    <Button type="button" variant="outline" size="sm" ref={(el) => (el ? rowRefs.current.set(r.id, el) : rowRefs.current.delete(r.id))}
                      aria-label={`${reviewLabel(r.status)} ${kindLabel(r.kind)} for ${r.business_name}`} onClick={() => choose(r.id)}>
                      {reviewLabel(r.status)}
                    </Button>
                  )} />
              )}

            {!missing && rows.length > 0 && (state === "ready" || state === "stale") && (
              <ListFooter text={listFooter({ status, total, from: (answer.page ?? 0) * SIZE + 1, pageRows: rows.length, shown: visible.length, filtering })}>
                {total !== null && total > SIZE && <Pager page={answer.page ?? 0} total={total} size={SIZE} disabled={loading} onPage={setPage} />}
              </ListFooter>
            )}
          </div>
        </Card>
      </div>

      {shown && (
        <DocumentPanel key={shown.id} doc={shown} onBack={back} onOpenBusiness={onOpenBusiness}
          onDecided={decided} onUnsure={unsure} onNotice={tell} notice={notice} />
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
      const answer = await callOwnerFunction("document_decide", { documentId: doc.id, decision, expectedStatus: doc.status, reason, checks });
      await onDecided(decidedWords(decision, answer, doc));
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
  const [tone, word] = { pending_review: ["w", "Waiting"], verified: ["ok", "Verified"], rejected: ["d", "Rejected"] }[doc.status] ?? ["", statusBadge(doc.status)[1]];
  const ticked = CHECKS.filter((c) => checks[c.key] === true).length;
  const fileChip = [doc.file_name, fileSize(doc.size_bytes)].filter(Boolean).join(", ");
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
          <DocSheet name={doc.file_name || kindLabel(doc.kind)} size={fileSize(doc.size_bytes)}>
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
            <IconRow icon="flag" label="Decision" value={statusBadge(doc.status)[1]} right={<Tag tone={tone}>{word}</Tag>} />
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
