// The toast for Zella Voice Help chats waiting for a person (D-341): anywhere in the admin, for people with
// support.manage. "Urgent" when any is critical. Every new waiting chat is kept until the toast is closed, urgent first
// (CodeAnt on #930): one chat shows its business and reason with Join chat; several show their count and the first
// three, with Join for the first and Open Live chat. The bell has the same alert (support_chat_waiting) with its chime.
// Polls the waiting list; a failed check is tried again later, waiting longer each time (toastDelay), never stopping.
import { useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { freshWaiting, timeUS, toastDelay, toastQueue, toastWords } from "./chatAdmin";
import { listChats } from "./chatAdminApi";

const TAP = "tw:min-h-[var(--zella-tap-min)]";

export default function ChatWaitingToast({ onJoin, onOpenList }) {
  const [shown, setShown] = useState([]);
  const seen = useRef(null);
  useEffect(() => {
    let stop = false, timer = null, failures = 0;
    const tick = async () => {
      try {
        const d = await listChats("waiting", "");
        if (stop) return;
        const rows = d?.rows ?? [];
        // every new waiting chat goes into the toast, so each one marked seen here is shown
        if (seen.current) { const fresh = freshWaiting(rows, seen.current); if (fresh.length) setShown((s) => toastQueue(s, fresh)); }
        seen.current = new Set(rows.map((r) => r.id));
        failures = 0;
        timer = setTimeout(tick, toastDelay(0));
      } catch { if (!stop) { failures += 1; timer = setTimeout(tick, toastDelay(failures)); } }
    };
    tick();
    return () => { stop = true; clearTimeout(timer); };
  }, []);
  if (!shown.length) return null;
  const words = toastWords(shown), first = shown[0];
  return (
    <div role="status" className="zv tw:fixed tw:right-6 tw:top-6 tw:z-50 tw:grid tw:w-[360px] tw:max-w-[calc(100vw-2rem)] tw:gap-2 tw:rounded-[var(--zella-radius-md)] tw:border tw:border-[var(--zella-danger-border)] tw:bg-card tw:p-4 tw:text-foreground tw:shadow-[var(--zella-shadow-pop)]">
      <span className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:font-semibold">
        <Icon name="support_agent" size="sm" className="tw:text-[var(--zella-danger)]" />
        {words.urgent ? <StatusBadge tone="danger">Urgent</StatusBadge> : null}
        {words.title}
      </span>
      {shown.length === 1
        ? <span className="tw:text-sm tw:text-muted-foreground">{first.business ?? "A new signup, not named yet"}. {first.reason_words ?? "Asked for a person"}. {timeUS(first.escalated_at)}.</span>
        : <ul className="tw:grid tw:gap-1 tw:text-sm tw:text-muted-foreground">
            {shown.slice(0, 3).map((r) => <li key={r.id}>{r.critical ? "Urgent: " : ""}{r.business ?? "A new signup, not named yet"}, {timeUS(r.escalated_at)}</li>)}
            {shown.length > 3 ? <li>and {shown.length - 3} more</li> : null}
          </ul>}
      <div className="tw:flex tw:flex-wrap tw:gap-2">
        <Button size="sm" className={TAP} onClick={() => { onJoin?.(first.id); setShown((s) => s.slice(1)); }}>{shown.length === 1 ? "Join chat" : "Join the first"}</Button>
        {shown.length > 1 ? <Button variant="outline" size="sm" className={TAP} onClick={() => { onOpenList?.(); setShown([]); }}>Open Live chat</Button> : null}
        <Button variant="ghost" size="sm" className={TAP} onClick={() => setShown([])}>Later</Button>
      </div>
    </div>
  );
}
