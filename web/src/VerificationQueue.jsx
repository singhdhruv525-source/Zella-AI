import { useCallback, useEffect, useRef, useState } from "react";
import { Popup, Saving } from "./ui/Popup";
import { Alert, BeforeAfter, CheckRow, Field, Fill, IconRow, IconRows, Tag, What } from "./ui/PopupParts";
import "./OwnerPages.css";
import { callOwnerFunction } from "./CreateBusinessWizard";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Notice } from "@/components/zv/Notice.jsx";
import { PageHeader } from "@/components/zv/PageHeader.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { friendlyError } from "./admin/adminOps";
import { isCount } from "./admin/loadStatus";
import MissingDocuments from "./MissingDocuments";
import { DocumentsTable, DocumentTabs, ListFooter, ListMessage, ListToolbar, VerificationStats } from "./admin/VerificationKit.jsx";
import { CHECKS, checksComplete, decideError, emptyWords, listFooter, listOutdated, matchesDocument, PAGE_SUMMARY, queueTotals, statCells } from "./admin/verification.js";

// The earlier Verification screen, shown when the server has no documents_page (admin/VerificationDesk.jsx falls back to
// it), laid out with the same kit parts as the desk (admin/VerificationKit.jsx, the kit's Orders page, owner approved
// mock-up 13 Dec 2026); its reads, actions and dialogs are unchanged.
// Every business's verification documents in one place: the business registration and the owner's photo ID
// collected in the Create Business wizard. Files are private; "View" asks the server for a link that works for one
// minute and is written to the audit log. Verifying and rejecting are audited too; a rejection needs a reason, which
// the setup wizard shows next to the document.

const KIND = {
  business_registration: "Business registration",
  owner_identity: "Owner's photo ID",
  tax_registration: "Tax registration",
  professional_license: "Professional license",
};

export default function VerificationQueue({ onOpenBusiness, onOpenSetup }) {
  const [status, setStatus] = useState("pending_review");
  // BIZ-31: opened from a business's page with ?business=<id>: only that business, until "Show all"
  const [business, setBusiness] = useState(() => new URLSearchParams(window.location.search).get("business"));
  const [data, setData] = useState(null);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState("");
  const [notice, setNotice] = useState("");
  const [rejecting, setRejecting] = useState(null);
  const [reason, setReason] = useState("");
  // Verify asks first (B2-06): business, document, file and what will happen; one request per confirmation.
  const [verifying, setVerifying] = useState(null);
  const [dialogError, setDialogError] = useState("");
  // the checklist the server requires before a verify (document_review refuses one without all three)
  const [checks, setChecks] = useState({});
  // search and the kind filter work on the list loaded (documents_queue doesn't search)
  const [query, setQuery] = useState("");
  const [kind, setKind] = useState("");
  const inFlight = useRef(false);
  const returnFocus = useRef(null);
  const heading = useRef(null);
  const openDialog = (setter, doc) => { returnFocus.current = document.activeElement; setDialogError(""); setChecks({}); setter(doc); };
  const closeDialog = useCallback(() => {
    setVerifying(null); setRejecting(null); setDialogError("");
    const el = returnFocus.current; returnFocus.current = null;
    if (el && typeof el.focus === "function") setTimeout(() => el.focus(), 0);
  }, []);

  const request = useRef(0);
  const [refreshes, setRefreshes] = useState(0);   // Refresh also reloads the Missing documents list
  const load = useCallback(async () => {
    const id = ++request.current;
    setLoading(true);
    setError("");
    try {
      // Missing documents has its own list (MissingDocuments); the counts above it still come from the queue
      const queueStatus = status === "missing" ? "pending_review" : status;
      const result = await callOwnerFunction("documents_queue", business ? { status: queueStatus, businessId: business } : { status: queueStatus });
      if (id === request.current) setData(result);
    } catch (err) {
      if (id === request.current) { setData(null); setError(friendlyError(err)); }
    } finally {
      if (id === request.current) setLoading(false);
    }
  }, [status, business]);

  useEffect(() => {
    setData(null);
    load();
    return () => { ++request.current; };
  }, [load]);

  async function view(doc) {
    setError("");
    try {
      const { url } = await callOwnerFunction("document_view", { documentId: doc.id });
      window.open(url, "_blank", "noopener,noreferrer");
    } catch (err) {
      setError(friendlyError(err));
    }
  }

  async function review(doc, next, note = "") {
    if (inFlight.current) return;   // a second click while the first is still saving does nothing
    inFlight.current = true;
    setBusy(doc.id);
    setError("");
    setDialogError("");
    setNotice("");
    try {
      await callOwnerFunction("document_review", { documentId: doc.id, status: next, note, expectedStatus: doc.status, checks });
      setNotice(`${KIND[doc.kind] ?? doc.kind} for ${doc.business_name} marked ${next}.`);
      setReason("");
      inFlight.current = false;
      returnFocus.current = heading.current;
      closeDialog();
      await load();
    } catch (err) {
      // The document changed under the admin (decided by someone else, replaced, deleted): reload the list and close
      // the dialog, so a retry never sends the same stale expectedStatus. Otherwise the dialog stays open with the reason.
      if (listOutdated(err)) {
        const words = decideError(err);
        setReason(""); returnFocus.current = heading.current; closeDialog();
        await load();
        setError((cur) => (cur ? `${words} ${cur}` : words));
        return;
      }
      setDialogError(err?.code ? decideError(err) : friendlyError(err));
    } finally {
      inFlight.current = false;
      setBusy("");
    }
  }

  // One business only when the server says the answer is for it (businessId in the answer). An older server ignores
  // the filter: its list and totals are for every business, so they are not shown as this business's.
  const scopeUnsupported = Boolean(business && data?.available && data.businessId !== business);
  const docs = scopeUnsupported ? [] : data?.documents ?? [];
  const totals = scopeUnsupported ? {} : queueTotals(data?.totals);
  const missing = status === "missing";
  // this read has no stale state: a failed load clears the list, so it is an error, never an empty list (UX-1)
  const state = data ? "ready" : error && !loading ? "error" : "loading";
  // waiting documents come oldest first, so the first one is the oldest (when this list is the Waiting one)
  const oldest = status === "pending_review" && docs.length ? docs[0].created_at : null;
  const cells = statCells({ totals, oldestPendingAt: oldest });
  const filtering = Boolean(query.trim() || kind);
  const visible = docs.filter((d) => matchesDocument(d, { query, kind }));
  const clear = () => { setQuery(""); setKind(""); };
  const pick = (key) => { setStatus(key); setNotice(""); };

  return (
    <section className="owner-page zv tw:flex tw:flex-col">
      <PageHeader title="Verification" summary={PAGE_SUMMARY} titleRef={heading} />
      <div className="tw:flex tw:flex-col tw:gap-4">
        {data && !data.available && (
          <Notice icon="info"><span title="Needs sql/zella_onboarding.sql applied">Document review isn&apos;t switched on yet. Documents uploaded during setup appear here once it is.</span></Notice>
        )}
        {/* The one business filter, with Show all, on every view and also when the list failed to load, so it can always be
            cleared. The text says what is scoped: the queue and the counts, never Missing documents (every business). */}
        {business && (
          <Notice icon="filter_alt" action={<Button type="button" variant="outline" size="sm" onClick={() => {
            setBusiness(null);
            window.history.replaceState(null, "", window.location.pathname);
          }}>Show all</Button>}>
            <span>{missing
              ? "The counts are for one business. Missing documents lists every business."
              : data?.available && !scopeUnsupported ? `Showing one business: ${docs[0]?.business_name ?? "this business"}.` : "Filtered to one business."}</span>
          </Notice>
        )}

        {!(data && !data.available) && (
          <>
            <VerificationStats cells={cells} loading={!data && loading} />

            <Card className="zv tw:gap-0 tw:overflow-clip tw:py-0 tw:shadow-[var(--zella-shadow-md)]">
              <ListToolbar tabs={<DocumentTabs status={status} totals={totals} onPick={pick} idBase="vq" />}
                query={query} onQuery={setQuery} searchLabel={missing ? "Search businesses" : "Search this list"}
                kind={kind} onKind={setKind} filterHint={missing ? "Shows the businesses still missing that kind." : "Filters the documents loaded in this list."}
                onRefresh={() => { setRefreshes((n) => n + 1); load(); }} loading={loading} />

              <div id="vq-panel" role="tabpanel" aria-labelledby={`vq-tab-${status}`} className="tw:flex tw:min-w-0 tw:flex-col tw:border-t tw:border-border">
                {/* an error with a list on screen (a failed View, a refused decision), or on Missing documents, whose own list
                    is separate: said above it. A first load that failed is the error state below instead. */}
                {((error && (data || missing)) || notice) && (
                  <div className="tw:flex tw:flex-col tw:gap-3 tw:px-5 tw:py-4">
                    {error && (data || missing) && <Notice tone="warning" icon="error" role="alert">{error}</Notice>}
                    {notice && <Notice icon="info">{notice}</Notice>}
                  </div>
                )}

                {missing ? <MissingDocuments onOpenBusiness={onOpenBusiness} refreshKey={refreshes} query={query} kind={kind} onClear={clear} />
                  : state === "loading" ? <StateView state="loading" rows={5} />
                  : state === "error" ? <StateView state="error" title="Documents didn't load" detail={error || undefined} onRetry={load} retrying={loading} />
                  : scopeUnsupported ? <ListMessage icon="filter_alt_off" title="Showing one business's documents isn't switched on yet" detail="Use Show all for now." />
                  : !visible.length ? (
                    <ListMessage icon="inbox" {...emptyWords(status, filtering)}
                      action={filtering ? <Button type="button" variant="outline" className="tw:mt-2" onClick={clear}>Clear search and filters</Button> : null} />
                  ) : (
                    <DocumentsTable rows={visible} status={status} onOpenBusiness={onOpenBusiness} showNote actionClass="tw:w-[124px]"
                      renderAction={(doc) => {
                        const what = `${KIND[doc.kind] ?? doc.kind} for ${doc.business_name}`;
                        return (
                          <div className="tw:flex tw:flex-col tw:items-end tw:gap-2">
                            <Button type="button" variant="outline" size="sm" aria-label={`View ${what}`} onClick={() => view(doc)}>View</Button>
                            {doc.status !== "verified" && <Button type="button" variant="outline" size="sm" aria-label={`Verify ${what}`} disabled={busy === doc.id} onClick={() => openDialog(setVerifying, doc)}>Verify</Button>}
                            {doc.status !== "rejected" && <Button type="button" variant="outline" size="sm" className="tw:text-[var(--zella-danger)]" aria-label={`Reject ${what}`} disabled={busy === doc.id} onClick={() => { openDialog(setRejecting, doc); setReason(""); }}>Reject</Button>}
                            {doc.status === "rejected" && <Button type="button" variant="outline" size="sm" aria-label={`Ask for a new copy of ${what}`} onClick={() => onOpenSetup(doc.business_id)}>New copy</Button>}
                          </div>
                        );
                      }} />
                  )}

                {!missing && state === "ready" && docs.length > 0 && (
                  <ListFooter text={listFooter({ status, total: isCount(totals[status]) ? totals[status] : null, from: 1, pageRows: docs.length, shown: visible.length, filtering })} />
                )}
              </div>
            </Card>
          </>
        )}
      </div>

      {/* the pop-up system (Popup): focus, Tab, Escape and the scrim; nothing closes while a review is saving */}
      {rejecting && (
        <Popup size="dialog" tint="danger" icon="gpp_bad" title={`Reject ${KIND[rejecting.kind] ?? "document"}?`} label="Reject document"
          eyebrow={<Tag tone="d">Setup waits for a new copy</Tag>} busy={Boolean(busy)} dirty={Boolean(reason.trim())} onClose={closeDialog}
          footer={<>
            <button type="button" className="zp-btn ghost" data-safe onClick={closeDialog} disabled={Boolean(busy)}>Go back</button>
            <span className="zp-sp" />
            <button type="button" className="zp-btn danger" disabled={reason.trim().length < 10 || Boolean(busy)} onClick={() => review(rejecting, "rejected", reason.trim())}>
              {busy ? <Saving>Rejecting</Saving> : "Reject document"}
            </button>
          </>}>
          <What danger items={[["storefront", `${rejecting.business_name} can't finish setup until a new copy is uploaded`], ["chat", "Say what's wrong so it can be fixed"]]} />
          {dialogError && <Alert tone="d" title="Not rejected">{dialogError}</Alert>}
          <Field label="Reason" icon="chat" hint="10 to 500 characters. The owner sees it in setup. Kept in the audit log.">
            <input value={reason} maxLength={500} onChange={(e) => setReason(e.target.value)} placeholder="For example, the name doesn't match the business" />
          </Field>
        </Popup>
      )}

      {verifying && (
        <Popup size="dialog" tint="cust" icon="verified" title="Mark this document verified?" describedBy="vq-verify-body" dialogKey="verify" busy={Boolean(busy)} onClose={closeDialog}
          footer={<>
            <button type="button" className="zp-btn ghost" data-autofocus onClick={closeDialog} disabled={Boolean(busy)}>Cancel</button>
            <span className="zp-sp" />
            <button type="button" className="zp-btn" disabled={Boolean(busy) || !checksComplete(checks)} onClick={() => review(verifying, "verified")}>
              {busy ? <Saving>Verifying</Saving> : "Confirm: mark verified"}
            </button>
          </>}>
          <div id="vq-verify-body" className="zp-fg">
            <IconRows>
              <IconRow icon="storefront" label="Business" value={verifying.business_name} />
              <IconRow icon="description" label="Document" value={KIND[verifying.kind] ?? verifying.kind} />
              <IconRow icon="attach_file" label="File" value={verifying.file_name} />
              <IconRow icon="task_alt" label="Action" value={`Mark as verified${verifying.status === "rejected" ? " (replaces the earlier rejection)" : ""}`} />
            </IconRows>
            <BeforeAfter label="Status" now={verifying.status === "rejected" ? "Rejected" : "Waiting for review"} after="Verified" />
            <p className="zp-muted">Only confirm after opening the file and checking it. This is recorded in the audit log.</p>
            {/* the checklist the server requires before a verify (document_review refuses one without all three) */}
            <Fill label="Before you verify" value={`${CHECKS.filter((c) => checks[c.key] === true).length} of ${CHECKS.length} checks`}
              part={CHECKS.filter((c) => checks[c.key] === true).length / CHECKS.length} />
            <fieldset className="zp-fg" style={{ gap: "var(--zella-space-2)" }}>
              <legend className="zp-sr">Before you verify</legend>
              {CHECKS.map((c) => (
                <CheckRow key={c.key} checked={checks[c.key] === true} disabled={Boolean(busy)} onChange={(v) => setChecks((x) => ({ ...x, [c.key]: v }))}>{c.label}</CheckRow>
              ))}
            </fieldset>
            {dialogError && <Alert tone="d" title="Not verified">{dialogError}</Alert>}
          </div>
        </Popup>
      )}
    </section>
  );
}
