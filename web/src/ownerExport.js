// D-88 (owner, 4 Dec 2026): the owner's whole business export, in words. The database says where each export's email
// is (zella_owner_exports): "sent", "queued" (only while email is live), "not_sent_email_off" (a dry run), "not_sent"
// or "none". The pop-up "Your export has been mailed." is shown only for "sent" or "queued" (UX-2), only for the
// owner who asked, and only until they close it.

export function exportToAnnounce(list) {
  return (Array.isArray(list) ? list : []).find((j) => j?.mine && j.status === "ready" && !j.notice_seen && (j.email === "sent" || j.email === "queued")) ?? null;
}

// whether the owner's own export is still on its way (asked, approved, being made, or ready with no email out yet), so
// the app reads the list again until the pop-up can say it was mailed
const DONE_EMAIL = new Set(["sent", "queued", "not_sent_email_off", "not_sent"]);
export function exportStillComing(list) {
  return (Array.isArray(list) ? list : []).some((j) => j?.mine
    && (["requested", "approved", "running"].includes(j.status) || (j.status === "ready" && !j.notice_seen && !DONE_EMAIL.has(j.email))));
}

export function exportWords(j) {
  if (!j) return "";
  switch (j.status) {
    case "requested": return "Asked. It's waiting for Zella Voice to approve that it runs. Zella Voice never sees what's in it.";
    case "approved": case "running": return "Approved. It's being prepared. This can take a while for a large business.";
    case "rejected": return "Zella Voice didn't approve this export. You can ask again or contact support.";
    case "failed": return "It couldn't be made. You can ask again.";
    case "expired": return "Its 7 days are over. Ask again if you need a new one.";
    case "ready":
      if (j.email === "sent" || j.email === "queued") return `Ready. A link that downloads it for 7 days was mailed to ${j.email_to ?? "you"}. You can also open it here.`;
      if (j.email === "not_sent_email_off") return "Ready. Email is switched off, so no email went out. You can open it here, signed in, for 7 days.";
      return "Ready. No email has gone out yet. You can open it here, signed in, for 7 days.";
    default: return "";
  }
}
