// Support with two tabs (D-341): Tickets (SupportTickets, unchanged) and Live chat (the Zella Voice Help chats), with a
// "N waiting" badge on Live chat. openChat: { id, key } from the waiting toast opens that chat on the Live chat tab; { list: true, key } the tab itself.
import { useCallback, useEffect, useState } from "react";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import SupportTickets from "../../SupportTickets";
import LiveChat from "./LiveChat";

const TAP = "tw:min-h-[var(--zella-tap-min)]";

export default function SupportPage({ onOpenBusiness, onOpenSignup, myEmail, statusReset, refreshRef, openChat }) {
  const [tab, setTab] = useState(openChat?.id || openChat?.list ? "chat" : "tickets");
  const [counts, setCounts] = useState(null);
  const [startTicket, setStartTicket] = useState(null);
  useEffect(() => { if (openChat?.id || openChat?.list) setTab("chat"); }, [openChat?.key, openChat?.id, openChat?.list]);
  const onCounts = useCallback((c) => setCounts(c), []);
  const waiting = counts?.waiting ?? 0;
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      <div role="tablist" aria-label="Support" className="tw:flex tw:gap-1 tw:border-b tw:border-border">
        {[["tickets", "Tickets"], ["chat", "Live chat"]].map(([key, text]) => (
          <button key={key} type="button" role="tab" aria-selected={tab === key} onClick={() => setTab(key)}
            className={`${TAP} tw:-mb-px tw:flex tw:items-center tw:gap-2 tw:border-b-2 tw:px-3 tw:text-sm tw:font-medium ${tab === key ? "tw:border-primary" : "tw:border-transparent tw:text-muted-foreground"}`}>
            {text}{key === "chat" && waiting ? <StatusBadge tone={counts?.critical ? "danger" : "warning"}>{waiting} waiting</StatusBadge> : null}
          </button>
        ))}
      </div>
      {tab === "tickets" ? (
        <SupportTickets onOpenBusiness={onOpenBusiness} myEmail={myEmail} statusReset={statusReset} refreshRef={refreshRef} startTicket={startTicket} />
      ) : (
        <LiveChat openId={openChat?.id ?? null} key={openChat?.key ?? "chat"} onOpenBusiness={onOpenBusiness} onOpenSignup={onOpenSignup} onCounts={onCounts}
          onCreateTicket={(t) => { setStartTicket({ ...t, key: Date.now() }); setTab("tickets"); }} />
      )}
    </div>
  );
}
