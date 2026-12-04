import { useEffect, useRef, useState } from "react";
import { Icon } from "./BusinessUI";
import { supabase } from "./supabase";
import { formatRelative } from "./lib/format.js";
import { chime, deviceAlerts, desktopAlert, tabCount, unlockAlerts } from "./liveAlerts";
import { Popup } from "./ui/Popup";
import { Alert, Done, Tag, Timeline, TimelineItem } from "./ui/PopupParts";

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

export default function AdminAlertsBell({ onOpenMonitoring }) {
  const [open, setOpen] = useState(false);
  const [rows, setRows] = useState(null);
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const [loadFailed, setLoadFailed] = useState(false);   // never shown as "all calm" when alerts couldn't be read
  const seen = useRef(null);
  const bell = useRef(null);

  async function load() {
    const { data, error: e } = await supabase.from("platform_alerts").select("id, kind, severity, title, detail, occurrences, last_seen_at, business_id")
      .eq("status", "open").order("last_seen_at", { ascending: false }).limit(40);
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
    setRows(list);
  }
  useEffect(() => {
    unlockAlerts();
    load();
    const timer = setInterval(load, 30000);
    return () => { clearInterval(timer); tabCount(0); };
  }, []);
  useEffect(() => { tabCount((rows ?? []).filter((a) => a.severity !== "info").length); }, [rows]);

  async function acknowledge(alert) {
    setBusy(true);
    setError("");
    const { error: e } = await supabase.rpc("zella_admin_acknowledge_alert", { p_alert_id: alert.id });
    setBusy(false);
    if (e) { setError(/does not exist|schema cache|Could not find/i.test(e.message) ? "Acknowledging needs the latest database update." : e.message); return; }
    load();
  }

  const list = rows ?? [];
  const loud = list.filter((a) => a.severity !== "info").length;
  const urgent = list.some((a) => a.severity === "urgent");
  return (
    <div className="owner-bell">
      <button ref={bell} type="button" className="owner-icon-button" aria-label={loadFailed ? "Platform alerts (couldn't load)" : loud ? `${loud} platform alerts` : "Platform alerts"} aria-expanded={open} title="Platform alerts" onClick={() => setOpen(!open)}>
        <Icon name="notifications" />
        {loud > 0 && <span className={`owner-bell-count ${urgent ? "urgent" : ""}`}>{loud > 9 ? "9+" : loud}</span>}
      </button>
      {/* a side panel (the pop-up system, owner decision MA3): Escape, Close and the scrim close it and focus goes back to the bell */}
      {open && (
        <Popup size="narrow" tint={urgent ? "danger" : "calm"} icon="notifications" title="Platform alerts" onClose={() => setOpen(false)}
          eyebrow={<span>Monitoring</span>}
          sub={list.length ? <Tag tone={urgent ? "d" : loud ? "w" : ""}>{`${list.length} open`}</Tag> : null}
          footer={<>
            <button type="button" className="zp-btn ghost" onClick={() => setOpen(false)}>Close</button>
            <span className="zp-sp" />
            <button type="button" className="zp-btn" onClick={() => { setOpen(false); onOpenMonitoring(); }}>Open monitoring</button>
          </>}>
          {error && <Alert tone="d" title="Not acknowledged">{error}</Alert>}
          {loadFailed && <Alert tone="d" title="Couldn't load">Alerts couldn&apos;t be loaded, so this list may be out of date. <button type="button" className="zp-link" onClick={load}>Try again</button></Alert>}
          {rows === null && !loadFailed ? (
            <div className="zp-box" role="status"><Tag>Loading</Tag><span className="zp-muted">Loading alerts…</span></div>
          ) : !list.length && loadFailed ? null : !list.length ? (
            <Done title="All systems calm."><p className="zp-muted">Nothing needs you right now.</p></Done>
          ) : (
            <Timeline label="Open alerts">
              {list.map((a) => (
                <TimelineItem key={a.id} state={a.severity === "urgent" ? "bad" : a.severity === "warning" ? "now" : ""} icon={ICON[a.kind] ?? (a.severity === "urgent" ? "error" : "info")}
                  title={a.title}
                  tag={<Tag tone={a.severity === "urgent" ? "d" : a.severity === "warning" ? "w" : ""}>{LABEL[a.severity] ?? "Info"}</Tag>}
                  note={<>{a.detail && <>{a.detail}<br /></>}{ago(a.last_seen_at)}{a.occurrences > 1 ? `, ${a.occurrences} times` : ""}{" "}
                    <button type="button" className="zp-link" disabled={busy} onClick={() => acknowledge(a)} title="Acknowledge">Got it</button></>} />
              ))}
            </Timeline>
          )}
        </Popup>
      )}
    </div>
  );
}
