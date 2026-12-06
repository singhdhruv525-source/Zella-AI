import { useEffect, useMemo, useState } from "react";
import "./OwnerDashboard.css";
import "./OwnerPages.css";
import { supabase } from "./supabase";

// The page the export email's link opens (D-92, owner, 4 Dec 2026): /export#j=<export>&t=<code>. The code is in the
// fragment, which a browser never sends, so the request for this page and its assets carry no code. Nobody signs in: the
// long code opens this one export of one business for 7 days, checked on the server (export-link, SEC-16). Opening the
// page asks the server for nothing, so a mail scanner or a link preview that opens the link gets nothing (SEC-20); the
// files are handed out only when the button is pressed, as links that last 5 minutes. Each download is recorded.
const PROBLEMS = {
  invalid: ["This link doesn't open an export", "Check that the whole link from the email was copied. If the export was removed, or you are no longer the business's owner, it no longer works."],
  expired: ["This link has expired", "Export links work for 7 days. You can ask for a new export in Zella Voice, under Settings, Data management."],
  busy: ["Too many tries", "Please wait a minute and try again."],
  unavailable: ["Your export can't open right now", "Nothing has changed. Please try again in a minute."],
};

function readExportLink(hash) {
  const q = new URLSearchParams(String(hash ?? "").replace(/^#/, ""));
  const job = (q.get("j") ?? "").trim().toLowerCase(), token = (q.get("t") ?? "").trim().toLowerCase();
  return /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/.test(job) && /^[0-9a-f]{64}$/.test(token) ? { job, token } : null;
}

export default function ExportLinkPage() {
  const link = useMemo(() => readExportLink(window.location.hash), []);
  const [state, setState] = useState(link ? {} : { problem: "invalid" });
  const [busy, setBusy] = useState(false);
  // the code stays out of the address bar's history and out of referrers once it has been read
  useEffect(() => { if (link) window.history.replaceState(null, "", window.location.pathname); }, [link]);

  async function download() {
    if (!link || busy) return;
    setBusy(true);
    const { data, error } = await supabase.functions.invoke("export-link", { body: link });
    let body = data;
    if (error) body = await error.context?.json?.().catch(() => null);
    setBusy(false);
    if (body?.ok && Array.isArray(body.files)) setState({ files: body.files, seconds: body.seconds, business: body.business });
    else setState({ problem: PROBLEMS[body?.reason] ? body.reason : "unavailable" });
  }

  const [title, text] = state.problem ? PROBLEMS[state.problem]
    : state.files ? ["Your export is ready", `Download each file below. These links work for ${Math.round((state.seconds ?? 300) / 60)} minutes; press the button again for fresh ones.`]
    : ["Download your export", "Your Zella Voice export is ready. Press the button to get your files. The download is recorded in your business's audit log."];
  return (
    <main className="cp-page ex-page">
      <section className="cp-card" aria-live="polite">
        <div className="cp-brand"><span>Zella <span className="cp-ai">Voice</span></span></div>
        <h1>{title}</h1>
        {state.business && <p><strong>{state.business}</strong></p>}
        <p>{text}</p>
        {state.files && (
          <ul className="ex-files">{state.files.map((f) => <li key={f.name}><a href={f.url} rel="noopener noreferrer" download>{f.name}</a></li>)}</ul>
        )}
        {link && state.problem !== "invalid" && state.problem !== "expired" && (
          <button type="button" className="owner-primary-button cp-button" onClick={download} disabled={busy}>{busy ? "Getting your files…" : "Download your export"}</button>
        )}
      </section>
    </main>
  );
}
