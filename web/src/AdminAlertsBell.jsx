import { useEffect, useRef, useState } from "react";
import { Icon } from "./BusinessUI";
import { supabase } from "./supabase";
import { formatRelative } from "./lib/format.js";
import { chime, deviceAlerts, desktopAlert, tabCount, unlockAlerts } from "./liveAlerts";
import { alertTotal, bellCount, bellPanelState, bellRetry, countBadge } from "./admin/honestNumbers.js";

// The Zella Voice admin dashboard's bell: open platform alerts (provider down, queues stuck, failed jobs...), newest and most
// severe first. Acknowledge takes one off the list (zella_admin_acknowledge_alert); Monitoring has the full picture.
// Platform alerts are readable by Zella Voice admins only (row level security on platform_alerts).
const RANK = { urgent: 0, warning: 1, info: 2 };
const LABEL = { urgent: "Urgent", warning: "Heads up", info: "Info" };
const ICON = {
  provider_down: "cloud_off", provider_recovered: "cloud_done", queue_backlog: "hourglass_bottom", automation_heartbeat: "monitor_heart",
  automation_stalled: "sync_problem", scheduler_failed: "event_busy", engine_stuck_work: "build", repeated_transfer_failures: "phone_disabled",
  weekly_report: "summarize",
};
const ago = (v) => formatRelative(v) || "Just now";
const LIST_LIMIT = 40;

export default function AdminAlertsBell({ onOpenMonitoring }) {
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
  const box = useRef(null);
  const bell = useRef(null);
  const dialog = useRef(null);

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
  useEffect(() => {
    if (!open) return undefined;
    dialog.current?.focus();
    const close = (e) => { if (box.current && !box.current.contains(e.target)) setOpen(false); };
    const key = (e) => e.key === "Escape" && setOpen(false);
    document.addEventListener("mousedown", close);
    document.addEventListener("keydown", key);
    return () => { document.removeEventListener("mousedown", close); document.removeEventListener("keydown", key); bell.current?.focus(); };
  }, [open]);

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
  const full = list.length >= LIST_LIMIT;   // a full list may not be every open alert
  const loudTotal = alertTotal(counts?.loud, list.filter((a) => a.severity !== "info").length, full);
  const loud = loudTotal.value;
  const urgent = bellCount(counts?.urgent, list.filter((a) => a.severity === "urgent").length) > 0;   // any urgent one, exact or seen
  const total = alertTotal(counts?.all, list.length, full);
  const openTotal = total.value;
  const badge = countBadge(loudTotal);   // "?" when a full list shows no loud alerts and the count failed
  const head = total.atLeast ? `At least ${openTotal} open, exact count unavailable`
    : openTotal ? `${openTotal} open${openTotal > list.length ? `, newest ${list.length} shown` : ""}` : "";
  return (
    <div className="owner-bell" ref={box}>
      <button ref={bell} type="button" className="owner-icon-button" aria-label={loadFailed ? "Platform alerts (couldn't load)" : badge === "?" ? "Platform alerts (count unavailable)" : loud ? `${loudTotal.atLeast ? "At least " : ""}${loud} platform alerts` : "Platform alerts"} aria-expanded={open} title="Platform alerts" onClick={() => setOpen(!open)}>
        <Icon name="notifications" />
        {badge && <span className={`owner-bell-count ${urgent ? "urgent" : ""}`}>{badge}</span>}
      </button>
      {open && (
        <div ref={dialog} tabIndex={-1} className="owner-bell-panel" role="dialog" aria-label="Platform alerts">
          <div className="owner-bell-head"><strong>Platform alerts</strong><span>{head}</span></div>
          {error && <p className="owner-bell-error" role="alert">{error}</p>}
          {loadFailed && <p className="owner-bell-error" role="alert">Alerts couldn't be loaded, so this list may be out of date.{" "}
            <button type="button" className="owner-bell-ack" onClick={load}>Try again</button></p>}
          {panel === "loading" ? (
            <p className="owner-bell-empty">Loading alerts…</p>
          ) : panel === "failed" ? null : panel === "calm" ? (
            <p className="owner-bell-empty"><Icon name="verified" /> All systems calm. Nothing needs you right now.</p>
          ) : panel === "updating" ? (
            <p className="owner-bell-empty" role="status">New alerts are coming in. Updating the list…</p>
          ) : panel === "checking" ? (
            <p className="owner-bell-empty" role="status">Checking for alerts…</p>
          ) : panel === "uncounted" ? (
            <p className="owner-bell-empty">No alerts in the list, but they couldn't be counted, so a new one may not show yet.{" "}
              <button type="button" className="owner-bell-ack" onClick={load}>Try again</button></p>
          ) : (
            <ul>
              {list.map((a) => (
                <li key={a.id} className={a.severity}>
                  <span className="owner-bell-icon"><Icon name={ICON[a.kind] ?? (a.severity === "urgent" ? "error" : "info")} size="sm" /></span>
                  <div>
                    <strong>{a.title}</strong>
                    {a.detail && <small>{a.detail}</small>}
                    <small>{LABEL[a.severity] ?? a.severity}, {ago(a.last_seen_at)}{a.occurrences > 1 ? `, ${a.occurrences} times` : ""}</small>
                  </div>
                  <button type="button" className="owner-bell-ack" disabled={busy} onClick={() => acknowledge(a)} title="Acknowledge">Got it</button>
                </li>
              ))}
            </ul>
          )}
          <div className="owner-bell-foot"><button type="button" onClick={() => { setOpen(false); onOpenMonitoring(); }}>Open monitoring</button></div>
        </div>
      )}
    </div>
  );
}
