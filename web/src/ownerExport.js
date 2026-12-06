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
      if (j.email === "sent" || j.email === "queued") {
        // another owner's export doesn't carry its address and opens only for them
        if (!j.mine) return "Ready. A link that downloads it for 7 days was mailed to the owner who asked for it.";
        return `Ready. A link that downloads it for 7 days was mailed to ${j.email_to ?? "you"}. You can also open it here.`;
      }
      if (j.email === "not_sent_email_off") return "Ready. No email was sent. You can open it here, signed in, for 7 days.";
      return "Ready. No email has gone out yet. You can open it here, signed in, for 7 days.";
    default: return "";
  }
}

// rpc() throws friendly words; the database's code stays on the error (err.code), so these two get their own words
const ERROR_WORDS = {
  EXPIRED: "This export's 7 days are over. Ask for a new one.",
  EXPORT_OPEN: "An export is already on its way.",
};
export function exportErrorWords(err) {
  return ERROR_WORDS[err?.code] ?? err?.message ?? String(err);
}

// The signed links for the owner's export, only when every requested file got one (CodeAnt on #269): a partial answer
// is null, so the screen shows an error instead of a shorter list that looks complete (UX-1).
export function signedLinks(paths, data) {
  const items = Array.isArray(data) ? data : [];
  const byPath = new Map(items.filter((x) => x && x.signedUrl).map((x) => [x.path, x]));
  return Array.isArray(paths) && paths.length > 0 && paths.every((p) => byPath.has(p)) ? paths.map((p) => byPath.get(p)) : null;
}
