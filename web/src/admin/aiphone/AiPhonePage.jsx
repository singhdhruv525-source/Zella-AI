// AI and phone: one admin area for every business's phone answered, truthfully (owner decisions AP1 and MA1, the
// approved mock-up of 2 Dec 2026). Seven views in one row: Today, Numbers, Receptionists, Calls, Quality, Providers,
// Switches, each at its own address (/ai-phone/<view>, and /ai-phone/numbers/<id> or /ai-phone/calls/<id> for one
// item). It replaces AI receptionists, Voice and numbers, and the AI and switch panels in Settings.
//
// Everything shown comes from the server (zella_aiphone_today and the reads named in each view); the database decides
// every action again and refuses what this role can't do (NN-6, ARC-2, UX-3). Nothing here places a call, sends a
// message or turns a switch on by itself: the owner and the partner approve (AA1, AA2), and a refusal is shown in words.
import { useCallback, useRef, useState } from "react";
import "./aiPhone.css";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { navigate } from "../../router";
import { VIEWS, viewBadges, viewOf, viewPath } from "../aiPhone.js";
import { clock, useRead } from "./useRead";
import TodayView from "./TodayView";
import NumbersView from "./NumbersView";
import ReceptionistsView from "./ReceptionistsView";
import CallsView from "./CallsView";
import QualityView from "./QualityView";
import ProvidersView from "./ProvidersView";
import SwitchesView from "./SwitchesView";

const VIEW = { today: TodayView, numbers: NumbersView, receptionists: ReceptionistsView, calls: CallsView, quality: QualityView, providers: ProvidersView, switches: SwitchesView };

export default function AiPhonePage({ me, sub, itemId, onOpenBusiness }) {
  const view = viewOf(sub);
  const today = useRead(() => callOwnerFunction("aiphone_today"), []);
  const badges = viewBadges(today.data);
  const reloaders = useRef(new Set());
  const register = useCallback((fn) => { reloaders.current.add(fn); return () => reloaders.current.delete(fn); }, []);
  const [intent, setIntent] = useState(null);
  const [toast, setToast] = useState({ text: "", tone: "ok" });
  const go = useCallback((next, { id = null, q = null, stop = false } = {}) => {
    setIntent({ view: next, id, q, stop, at: Date.now() });
    navigate(id ? `${viewPath(next)}/${id}` : viewPath(next));
  }, []);
  const refresh = () => { today.reload(); reloaders.current.forEach((fn) => fn()); };
  // tone "error" for a failure: it is announced at once and looks different from a success (UX-1, UX-10)
  const say = useCallback((text, tone = "ok") => setToast({ text, tone }), []);
  const viewer = today.data?.me ?? null;   // "owner", "partner" or null, from zella_platform_approver_kind
  const View = VIEW[view];
  const ctx = { me, viewer, today, go, register, say, onOpenBusiness, refreshToday: today.reload, intent: intent?.view === view ? intent : null, itemId };

  return (
    <section className="owner-page ap-page" aria-label="AI and phone">
      <div className="ap-top">
        <nav className="ap-tabs" aria-label="AI and phone views">
          {VIEWS.map(([key, label]) => (
            <a key={key} href={viewPath(key)} aria-current={view === key ? "page" : undefined}
              onClick={(e) => { if (e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey) return; e.preventDefault(); go(key); }}>
              {label}{badges[key] ? <em aria-label={`${badges[key]} waiting for you`}>{badges[key]}</em> : null}
            </a>
          ))}
        </nav>
        <div className="ap-hright">
          {today.okAt && <span className="ap-muted" data-updated>{today.status === "stale" ? "Last updated" : "Updated"} {clock(today.okAt)}</span>}
          <button type="button" className="ap-btn ghost" onClick={refresh} disabled={today.loading}>{today.loading ? "Refreshing…" : "Refresh"}</button>
          <button type="button" className="ap-btn stop" onClick={() => go("switches", { stop: true })}>Stop something</button>
        </div>
      </div>
      {toast.text && <div className={`ap-toast${toast.tone === "error" ? " err" : ""}`} role={toast.tone === "error" ? "alert" : "status"} aria-live={toast.tone === "error" ? "assertive" : "polite"}>
        {toast.text} <button type="button" className="ap-link" onClick={() => setToast({ text: "", tone: "ok" })}>Dismiss</button></div>}
      {/* a new item address (/ai-phone/calls/<id>) opens that item, even from the same view */}
      <View key={`${view}:${itemId ?? ""}`} ctx={ctx} />
    </section>
  );
}
