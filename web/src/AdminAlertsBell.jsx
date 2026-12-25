import { useEffect, useRef, useState } from "react";
import { Icon } from "./BusinessUI";
import { supabase } from "./supabase";
import { formatRelative } from "./lib/format.js";
import { chime, deviceAlerts, desktopAlert, tabCount, unlockAlerts } from "./liveAlerts";
import { alertTotal, bellCount, bellHead, bellLeftOut, bellPanelLeftOut, bellPanelState, bellRetry, countBadge } from "./admin/honestNumbers.js";
import { Popup } from "./ui/Popup";
import { Alert, Done, Tag, Timeline, TimelineItem } from "./ui/PopupParts";
import { TICKET_WORDS_NEED_SUPPORT, alertsLeftOutText } from "./copy/ticketWords.js";

// The Zella Voice admin dashboard's bell: open platform alerts (provider down, queues stuck, failed jobs...), newest and most
// severe first. Acknowledge takes one off the list (zella_admin_acknowledge_alert); Monitoring has the full picture.
// Platform alerts are readable by Zella Voice admins only (row level security on platform_alerts).
const RANK = { urgent: 0, warning: 1, info: 2 };
const LABEL = { urgent: "Urgent", warning: "Heads up", info: "Info" };
const ICON = {
  provider_down: "cloud_off", provider_recovered: "cloud_done", queue_backlog: "hourglass_bottom", automation_heartbeat: "monitor_heart",
  automation_stalled: "sync_problem", scheduler_failed: "event_busy", engine_stuck_work: "build", repeated_transfer_failures: "phone_disabled",
  weekly_report: "summarize", support_chat_waiting: "support_agent",
};
const ago = (v) => formatRelative(v) || "Just now";
const LIST_LIMIT = 40;

// canAcknowledge: this admin may acknowledge alerts (honestNumbers.js mayAcknowledgeAlerts: support.manage, as the database asks). Without it no
// "Got it" is offered: the database would refuse it.
export default function AdminAlertsBell({ onOpenMonitoring, canAcknowledge = false }) {
  const [open, setOpen] = useState(false);
  const [rows, setRows] = useState(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [loadFailed, setLoadFailed] = useState(false);   // never shown as "all calm" when alerts couldn't be read
  const [counts, setCounts] = useState(null);   // exact open counts from count queries; the list shows at most 40
  const refresh = useRef(0);   // the latest refresh: only its counts are used
  const [listGen, setListGen] = useState(0);   // the refresh that read the list shown
  const retries = useRef(0);   // re-reads after "updating" in a row (bellRetry); reset by a load that agrees or the timer
  const seen = useRef(null);
  const bell = useRef(null);
  // open alerts the database keeps from this admin: one from before sql/zella_ticket_subjects.sql may hold what a support ticket says, which needs Support
  // access. The bell says how many, so an empty list is never read as "all calm" over one. Kept with the refresh it belongs to, like the counts
  const [leftOut, setLeftOut] = useState(null);

  async function load() {
    const gen = ++refresh.current;
    const { data, error: e } = await supabase.from("platform_alerts").select("id, kind, severity, title, detail, occurrences, last_seen_at, business_id")
      .eq("status", "open").order("last_seen_at", { ascending: false }).limit(LIST_LIMIT);
    if (gen !== refresh.current) return;   // a newer refresh has started
    if (e) { setLoadFailed(true); return; }   // keep the last list we had
    setLoadFailed(false);
    const list = (data ?? []).sort((a, b) => (RANK[a.severity] ?? 3) - (RANK[b.severity] ?? 3) || new Date(b.last_seen_at) - new Date(a.last_seen_at));
    if (seen.current) {
      const fresh = list.filter((a) => !seen.current.has(a.id));
      if (fresh.length) {
        const prefs = deviceAlerts();
        const top = fresh.find((a) => a.severity === "urgent") ?? fresh[0];
        if (prefs.sound) chime(top.severity === "urgent" ? "urgent" : "info");
        if (prefs.desktop) desktopAlert(top.title, top.detail, () => setOpen(true));
      }
    }
    seen.current = new Set(list.map((a) => a.id));
    setListGen(gen);
    setRows(list);   // the list shows now; the counts follow and never hold it back
    // a database without the function yet, or a read that failed: none left out, said quietly (bellLeftOut), and the bell works as before
    Promise.resolve(supabase.rpc("zella_admin_alerts_left_out")).then((r) => r, (err) => ({ error: err })).then((r) => {
      if (gen === refresh.current) setLeftOut({ gen, n: bellLeftOut(r) });
    });
    // the true counts, from count queries (row security applies as for the list), never the length of the 40 rows
    const count = (q) => q.then((r) => r, (err) => ({ error: err }));
    const base = () => supabase.from("platform_alerts").select("id", { count: "exact", head: true }).eq("status", "open");
    Promise.all([count(base()), count(base().neq("severity", "info")), count(base().eq("severity", "urgent"))]).then(([all, loudRes, urgentRes]) => {
      if (gen !== refresh.current) return;   // counts of an older refresh never replace a newer one's
      setCounts({ gen, all, loud: loudRes, urgent: urgentRes });
    });
  }
  useEffect(() => {
    unlockAlerts();
    load();
    const timer = setInterval(() => { retries.current = 0; load(); }, 30000);   // a new round of re-reads
    return () => { clearInterval(timer); tabCount(0); };
  }, []);
  useEffect(() => {
    const r = rows ?? [];
    tabCount(countBadge(alertTotal(counts?.loud, r.filter((a) => a.severity !== "info").length, r.length >= LIST_LIMIT)));
  }, [rows, counts]);

  async function acknowledge(alert) {
    setBusy(true);
    setError("");
    const { error: e } = await supabase.rpc("zella_admin_acknowledge_alert", { p_alert_id: alert.id });
    setBusy(false);
    if (e) { setError(/does not exist|schema cache|Could not find/i.test(e.message) ? "Acknowledging needs the latest database update." : e.message); return; }
    load();
  }

  const list = rows ?? [];
  // the panel uses the counts of the refresh that read this list; the badge keeps the latest counts it has
  const panel = bellPanelState({ loaded: rows !== null, loadFailed, shown: list.length, counts: counts && counts.gen === listGen ? counts : null });
  useEffect(() => {
    // at most three re-reads in a row; still out of step after that, the 30 second refresh takes over
    const next = bellRetry(panel, retries.current);
    retries.current = next.tries;
    if (next.reload) load();
  }, [panel, counts]);
  // the count of the refresh that read this list; null while it is on its way, and "calm" waits for it
  const kept = leftOut && leftOut.gen === listGen ? leftOut.n : null;
  const view = bellPanelLeftOut(panel, kept);
  const full = list.length >= LIST_LIMIT;   // a full list may not be every open alert
  const loudTotal = alertTotal(counts?.loud, list.filter((a) => a.severity !== "info").length, full);
  const loud = loudTotal.value;
  const urgent = bellCount(counts?.urgent, list.filter((a) => a.severity === "urgent").length) > 0;   // any urgent one, exact or seen
  const total = alertTotal(counts?.all, list.length, full);
  const badge = countBadge(loudTotal);   // "?" when a full list shows no loud alerts and the count failed
  // every open alert, and how many are listed when some are kept from this admin (the notice below says why)
  const head = bellHead(total, list.length, kept);
  return (
    <div className="owner-bell">
      <button ref={bell} type="button" className="owner-icon-button" aria-label={loadFailed ? "Platform alerts (couldn't load)" : badge === "?" ? "Platform alerts (count unavailable)" : loud ? `${loudTotal.atLeast ? "At least " : ""}${loud} platform alerts` : "Platform alerts"} aria-expanded={open} title="Platform alerts" onClick={() => setOpen(!open)}>
        <Icon name="notifications" />
        {badge && <span className={`owner-bell-count ${urgent ? "urgent" : ""}`}>{badge}</span>}
      </button>
      {/* a side panel (the pop-up system, owner decision MA3): Escape, Close and the scrim close it and focus goes back to the bell */}
      {open && (
        <Popup size="narrow" tint={urgent ? "danger" : "calm"} icon="notifications" title="Platform alerts" onClose={() => setOpen(false)}
          eyebrow={<span>Monitoring</span>}
          sub={head ? <Tag tone={urgent ? "d" : loud ? "w" : ""}>{head}</Tag> : null}
          footer={<>
            <button type="button" className="zp-btn ghost" onClick={() => setOpen(false)}>Close</button>
            <span className="zp-sp" />
            <button type="button" className="zp-btn" onClick={() => { setOpen(false); onOpenMonitoring(); }}>Open monitoring</button>
          </>}>
          {error && <Alert tone="d" title="Not acknowledged">{error}</Alert>}
          {loadFailed && <Alert tone="d" title="Couldn't load">Alerts couldn&apos;t be loaded, so this list may be out of date. <button type="button" className="zp-link" onClick={load}>Try again</button></Alert>}
          {kept > 0 && <div className="zp-box" role="status"><span className="zp-muted">{alertsLeftOutText(kept)} {TICKET_WORDS_NEED_SUPPORT}</span></div>}
          {view === "loading" ? (
            <div className="zp-box" role="status"><Tag>Loading</Tag><span className="zp-muted">Loading alerts…</span></div>
          ) : view === "failed" || view === "left_out" ? null : view === "calm" ? (
            <Done title="All systems calm."><p className="zp-muted">Nothing needs you right now.</p></Done>
          ) : view === "updating" ? (
            <div className="zp-box" role="status"><span className="zp-muted">New alerts are coming in. Updating the list…</span></div>
          ) : view === "checking" ? (
            <div className="zp-box" role="status"><span className="zp-muted">Checking for alerts…</span></div>
          ) : view === "uncounted" ? (
            <Alert tone="w" title="Not counted">No alerts in the list, but they couldn&apos;t be counted, so a new one may not show yet. <button type="button" className="zp-link" onClick={load}>Try again</button></Alert>
          ) : (
            <Timeline label="Open alerts">
              {list.map((a) => (
                <TimelineItem key={a.id} state={a.severity === "urgent" ? "bad" : a.severity === "warning" ? "now" : ""} icon={ICON[a.kind] ?? (a.severity === "urgent" ? "error" : "info")}
                  title={a.title}
                  tag={<Tag tone={a.severity === "urgent" ? "d" : a.severity === "warning" ? "w" : ""}>{LABEL[a.severity] ?? "Info"}</Tag>}
                  note={<>{a.detail && <>{a.detail}<br /></>}{ago(a.last_seen_at)}{a.occurrences > 1 ? `, ${a.occurrences} times` : ""}
                    {canAcknowledge && <>{" "}<button type="button" className="zp-link" disabled={busy} onClick={() => acknowledge(a)} title="Acknowledge">Got it</button></>}</>} />
              ))}
            </Timeline>
          )}
        </Popup>
      )}
    </div>
  );
}
