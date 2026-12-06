import { useEffect, useState } from "react";
import { supabase } from "../supabase";
import { friendly } from "../BusinessShared";
import { exportErrorWords, exportWords, signedLinks } from "../ownerExport";
import { Banner, Card, LoadState, useAsync, when } from "./SettingsKit";

// Settings > Security and privacy > Data management > Whole business export (D-88, owner, 4 Dec 2026). Only the
// business's owner asks. Zella Voice approves that it runs but never sees what's in it. When it's ready it is mailed to
// the owner who asked (V6), and only that owner opens it here, signed in, for 7 days. Every step is audited.
async function rpc(name, args) {
  const { data, error } = await supabase.rpc(name, args);
  if (error) throw Object.assign(new Error(friendly(error)), { code: String(error.message ?? "").trim() });
  return data;
}

export default function OwnerExport({ w }) {
  const owner = w.role === "owner";
  const state = useAsync(() => (owner ? rpc("zella_owner_exports", { p_business: w.id }) : Promise.resolve([])), [w.id, owner]);
  const [busy, setBusy] = useState("");
  const [msg, setMsg] = useState({ text: "", error: "" });
  const [links, setLinks] = useState(null);
  const open = (state.data ?? []).some((j) => ["requested", "approved", "running"].includes(j.status));
  // while one is on its way, read the list again (only when the page is visible), so its state and the ready download
  // show up without a reload
  useEffect(() => {
    if (!open) return undefined;
    const t = setInterval(() => { if (document.visibilityState === "visible") state.reload(); }, 30_000);
    return () => clearInterval(t);
  }, [open]); // eslint-disable-line react-hooks/exhaustive-deps

  async function ask() {
    setBusy("ask"); setMsg({ text: "", error: "" });
    try { await rpc("zella_owner_export_request", { p_business: w.id }); setMsg({ text: "Asked. Zella Voice approves that it runs, then it's prepared and mailed to you.", error: "" }); state.reload(); window.dispatchEvent(new Event("zella:export-asked")); }
    catch (err) { setMsg({ text: "", error: exportErrorWords(err) }); }
    finally { setBusy(""); }
  }
  async function openFiles(j) {
    setBusy(j.id); setMsg({ text: "", error: "" });
    try {
      const f = await rpc("zella_owner_export_files", { p_id: j.id });
      const { data, error } = await supabase.storage.from("business-exports").createSignedUrls(f.paths, 300);
      if (error) throw new Error(friendly(error));
      const items = signedLinks(f.paths, data);
      if (!items) throw new Error(friendly(new Error("EXPORT_LINKS_INCOMPLETE")));   // never a partial list shown as the export
      setLinks({ expiresAt: f.expires_at, items });
    } catch (err) { setMsg({ text: "", error: exportErrorWords(err) }); }
    finally { setBusy(""); }
  }

  return (
    <Card title="Whole business export" sub="Everything your business has in Zella Voice, as one file per table plus your stored files. Zella Voice approves that it runs but never sees what's in it. You get an email with a link that downloads it for 7 days, and you can open it here too.">
      <Banner tone="success">{msg.text}</Banner><Banner tone="error">{msg.error}</Banner>
      {!owner ? <p className="zs-muted">Only the owner can ask for a whole business export.</p> : (
        <LoadState state={state}>{(list) => (
          <>
            <ul className="zs-rows">
              {list.length === 0 && <li><div><strong>No exports yet</strong><small>Ask for one below. You'll get an email when it's ready.</small></div></li>}
              {list.map((j) => (
                <li key={j.id}>
                  <div><strong>Asked {when(j.asked_at)}</strong><small>{exportWords(j)}</small></div>
                  {j.can_open && <button type="button" className="zs-btn sm" disabled={Boolean(busy)} onClick={() => openFiles(j)}>{busy === j.id ? "Opening…" : "Open files"}</button>}
                </li>
              ))}
            </ul>
            <div className="zs-actions">
              <button type="button" className="zs-btn primary" disabled={Boolean(busy) || open} onClick={ask}>{busy === "ask" ? "Asking…" : "Ask for an export"}</button>
            </div>
            {links && (
              <div className="zs-sub-card" role="region" aria-label="Your export's files">
                <p>These links work for 5 minutes. Opening them is recorded in your audit log.</p>
                <ul className="zs-link-list">{links.items.map((l) => <li key={l.path}><a href={l.signedUrl} target="_blank" rel="noopener noreferrer">{String(l.path).split("/").slice(1).join("/")}</a></li>)}</ul>
              </div>
            )}
          </>
        )}</LoadState>
      )}
    </Card>
  );
}
