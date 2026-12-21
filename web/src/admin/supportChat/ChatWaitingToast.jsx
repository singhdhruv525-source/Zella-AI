// The toast for a Zella Voice Help chat waiting for a person (D-341): anywhere in the admin, for people with
// support.manage. "Urgent" when critical. Join chat opens it in Support, Live chat. The bell has the same alert
// (support_chat_waiting) with its chime; this adds the Join button. Polls the waiting list; refused (no permission or
// the database not updated yet) it stops quietly.
import { useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { TOAST_POLL_MS, freshWaiting, timeUS } from "./chatAdmin";
import { listChats } from "./chatAdminApi";

const TAP = "tw:min-h-[var(--zella-tap-min)]";

export default function ChatWaitingToast({ onJoin }) {
  const [shown, setShown] = useState(null);
  const seen = useRef(null);
  useEffect(() => {
    let stop = false, timer = null;
    const tick = async () => {
      try {
        const d = await listChats("waiting", "");
        if (stop) return;
        const rows = d?.rows ?? [];
        if (seen.current) { const fresh = freshWaiting(rows, seen.current); if (fresh.length) setShown(fresh[0]); }
        seen.current = new Set(rows.map((r) => r.id));
        timer = setTimeout(tick, TOAST_POLL_MS);
      } catch { /* no permission or not available: stop */ }
    };
    tick();
    return () => { stop = true; clearTimeout(timer); };
  }, []);
  if (!shown) return null;
  return (
    <div role="status" className="zv tw:fixed tw:right-6 tw:top-6 tw:z-50 tw:grid tw:w-[360px] tw:max-w-[calc(100vw-2rem)] tw:gap-2 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-[var(--zella-danger-border)] tw:bg-card tw:p-4 tw:text-foreground tw:shadow-[var(--zella-shadow-pop)]">
      <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-semibold">
        <Icon name="support_agent" size="sm" className="tw:text-[var(--zella-danger)]" />
        {shown.critical ? <StatusBadge tone="danger">Urgent</StatusBadge> : null}
        {shown.critical ? "A business needs our team in chat" : "A business asked for a person in chat"}
      </span>
      <span className="tw:text-sm tw:text-muted-foreground">{shown.business ?? "A new signup, not named yet"}. {shown.reason_words ?? "Asked for a person"}. {timeUS(shown.escalated_at)}.</span>
      <div className="tw:flex tw:gap-2">
        <Button size="sm" className={TAP} onClick={() => { onJoin?.(shown.id); setShown(null); }}>Join chat</Button>
        <Button variant="ghost" size="sm" className={TAP} onClick={() => setShown(null)}>Later</Button>
      </div>
    </div>
  );
}
