import { useEffect, useRef, useState } from "react";
import { supabase } from "../supabase";
import { Modal } from "../BusinessUI";
import { exportStillComing, exportToAnnounce } from "../ownerExport";
import { when } from "./SettingsKit";

// D-88 (owner, 4 Dec 2026): the owner who asked sees "Your export has been mailed." once, and only when the email is
// really on its way (sent, or queued while email is live and after it was switched on: zella_owner_exports, UX-2). Closing it is recorded on the
// server (zella_owner_export_seen), so it doesn't come back on another device. A failed read shows nothing: this is a
// courtesy, the Data management page always has the true state. Phone: the app's bottom sheet (P12), one action, the
// pattern of the email confirmations in UXKIN's references (TikTok "Verify your email", iOS alerts).
export default function ExportMailedNotice({ workspace }) {
  const [job, setJob] = useState(null);
  const [busy, setBusy] = useState(false);
  const [failed, setFailed] = useState(false);
  const readRef = useRef(null);   // the latest read, so closing one notice reads the list again for the next
  useEffect(() => {
    let live = true, timer = null;
    if (workspace?.role !== "owner") return undefined;
    // read again every minute while the owner's own export is still on its way, so the pop-up appears while the app
    // stays open; only while the page is visible, and a failed read stops (the Data management page has the true state)
    const later = () => { clearTimeout(timer); timer = setTimeout(() => (document.visibilityState === "visible" ? read() : later()), 60_000); };
    const read = () => supabase.rpc("zella_owner_exports", { p_business: workspace.id })
      .then(({ data, error }) => {
        if (!live || error) return;
        setJob(exportToAnnounce(data));
        if (exportStillComing(data)) later();
      })
      .catch(() => {});
    readRef.current = read;
    read();
    // an export asked for while the app is open (Data management) starts the reading again
    const asked = () => { clearTimeout(timer); later(); };
    window.addEventListener("zella:export-asked", asked);
    return () => { live = false; readRef.current = null; clearTimeout(timer); window.removeEventListener("zella:export-asked", asked); };
  }, [workspace?.id, workspace?.role]);
  if (!job) return null;
  async function close() {
    setBusy(true); setFailed(false);
    // closed only once the server recorded it, so it doesn't come back on another device (UX-2)
    const { error } = await supabase.rpc("zella_owner_export_seen", { p_id: job.id }).then((r) => r, (e) => ({ error: e }));
    setBusy(false);
    if (error) { setFailed(true); return; }
    // another export of this owner may be waiting for its notice: read the list again (CodeAnt, #269)
    setJob(null);
    readRef.current?.();
  }
  return (
    <Modal title="Your export has been mailed." icon="mark_email_read" onClose={close} busy={busy}
      footer={<button type="button" className="ba-btn primary" onClick={close} disabled={busy}>OK</button>}>
      <div className="ba-modal-body">
        <p>We sent a link to {job.email_to ?? "your email address"}. It downloads your export until {when(job.expires_at)}. Please don't forward that email.</p>
        <p className="ba-muted">You can also open it from Settings, Data management.</p>
        {failed && <p className="ba-error" role="alert">That didn't save, so this message may show again. Try OK again.</p>}
      </div>
    </Modal>
  );
}
