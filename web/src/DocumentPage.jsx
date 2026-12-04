import { useEffect, useMemo, useRef, useState } from "react";
import "./OwnerDashboard.css";
import "./OwnerPages.css";
import { supabase } from "./supabase";
import { renderDocument } from "./emails/businessDocuments";

// Page opened from a document link in an email (/documents?d=<document>&t=<code>, owner decision MA4): a receipt or a
// confirmation, as one printable US Letter page. Nobody signs in: the long code in the link opens this one document
// for 7 days, checked on the server (document-link, SEC-16). The page shows the document and a button to print it or
// save it as a PDF in the browser; there is no PDF library. Amounts and dates are the database's, as stored.
const PROBLEMS = {
  invalid: ["This link doesn't open a document", "Check that the whole link from the email was copied. You can also find every document in Zella Voice, under Settings > Billing."],
  expired: ["This link has expired", "Document links work for 7 days. Open Settings > Billing in Zella Voice for a fresh one."],
  busy: ["Too many tries", "Please wait a minute and try again."],
  unavailable: ["This document can't open right now", "Nothing has changed. Please try again in a minute."],
};
// these two can clear up on their own; Try again asks the server again with the link read on first load, so the code
// never goes back into the address bar
const RETRYABLE = new Set(["busy", "unavailable"]);

function readDocumentLink(search) {
  const q = new URLSearchParams(search);
  const document = (q.get("d") ?? "").trim().toLowerCase(), token = (q.get("t") ?? "").trim().toLowerCase();
  return /^[0-9a-f-]{36}$/.test(document) && /^[0-9a-f]{64}$/.test(token) ? { document, token } : null;
}

export default function DocumentPage() {
  const link = useMemo(() => readDocumentLink(window.location.search), []);
  const [state, setState] = useState(link ? { loading: true } : { problem: "invalid" });
  const [attempt, setAttempt] = useState(0);
  const frame = useRef(null);
  useEffect(() => {
    if (!link) return undefined;
    let live = true;
    // the code stays out of the address bar's history and out of referrers once it has been read
    window.history.replaceState(null, "", window.location.pathname);
    (async () => {
      const { data, error } = await supabase.functions.invoke("document-link", { body: link });
      let body = data;
      if (error) body = await error.context?.json?.().catch(() => null);
      if (!live) return;
      if (body?.ok && body.document) setState({ document: body.document });
      else setState({ problem: PROBLEMS[body?.reason] ? body.reason : "unavailable" });
    })();
    return () => { live = false; };
  }, [link, attempt]);

  const html = useMemo(() => (state.document ? renderDocument(state.document, { appUrl: window.location.origin, legalAddress: state.document.legalAddress }) : null), [state.document]);
  if (!html) {
    const [title, body] = state.loading ? ["Opening your document", "One moment."] : PROBLEMS[state.problem];
    return (
      <main className="cp-page">
        <section className="cp-card" aria-live="polite">
          <div className="cp-brand"><span>Zella <span className="cp-ai">Voice</span></span></div>
          <h1>{title}</h1>
          <p>{body}</p>
          {link && RETRYABLE.has(state.problem) && (
            <button type="button" className="owner-primary-button cp-button" onClick={() => { setState({ loading: true }); setAttempt((n) => n + 1); }}>Try again</button>
          )}
        </section>
      </main>
    );
  }
  return (
    <main className="doc-page">
      <div className="doc-bar">
        <span>{state.document.ref}</span>
        <button type="button" className="doc-print" onClick={() => frame.current?.contentWindow?.print()}>Print or save as PDF</button>
      </div>
      {/* the document is our own HTML from stored facts; it runs no scripts (no allow-scripts) */}
      <iframe ref={frame} title={`Document ${state.document.ref}`} className="doc-frame" sandbox={["allow-same-origin", "allow-modals"].join(" ")} srcDoc={html} />
    </main>
  );
}
