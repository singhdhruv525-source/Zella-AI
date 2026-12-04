import { useEffect, useState } from "react";
import { supabase } from "../supabase";
import { Modal } from "../BusinessUI";
import { exportToAnnounce } from "../ownerExport";
import { when } from "./SettingsKit";

// D-88 (owner, 4 Dec 2026): the owner who asked sees "Your export has been mailed." once, and only when the email is
// really on its way (sent, or queued while email is live: zella_owner_exports, UX-2). Closing it is recorded on the
// server (zella_owner_export_seen), so it doesn't come back on another device. A failed read shows nothing: this is a
// courtesy, the Data management page always has the true state. Phone: the app's bottom sheet (P12), one action, the
// pattern of the email confirmations in UXKIN's references (TikTok "Verify your email", iOS alerts).
export default function ExportMailedNotice({ workspace }) {
  const [job, setJob] = useState(null);
  const [busy, setBusy] = useState(false);
  useEffect(() => {
    let live = true;
    if (workspace?.role !== "owner") return undefined;
    supabase.rpc("zella_owner_exports", { p_business: workspace.id })
      .then(({ data, error }) => { if (live && !error) setJob(exportToAnnounce(data)); })
      .catch(() => {});
    return () => { live = false; };
  }, [workspace?.id, workspace?.role]);
  if (!job) return null;
  async function close() {
    setBusy(true);
    await supabase.rpc("zella_owner_export_seen", { p_id: job.id }).then(() => null, () => null);
    setBusy(false); setJob(null);
  }
  return (
    <Modal title="Your export has been mailed." icon="mark_email_read" onClose={close} busy={busy}
      footer={<button type="button" className="ba-btn primary" onClick={close} disabled={busy}>OK</button>}>
      <div className="ba-modal-body">
        <p>We sent a link to {job.email_to ?? "your email address"}. It downloads your export until {when(job.expires_at)}. Please don't forward that email.</p>
        <p className="ba-muted">You can also open it from Settings, Data management.</p>
      </div>
    </Modal>
  );
}
