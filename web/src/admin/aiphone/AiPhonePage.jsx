// AI and phone: one admin area for every business's phone answered, truthfully (owner decisions AP1 and MA1; rebuilt in
// the UI Kit from the mock-up the owner approved on 20 Dec 2026). Six views as tabs: Today, Numbers, Receptionists,
// Calls, Quality, Switches (the Providers view moved to the Providers page), each at its own address (/ai-phone/<view>, and /ai-phone/numbers/<id> or /ai-phone/calls/<id> for one
// item). It replaces AI receptionists, Voice and numbers, and the AI and switch panels in Settings.
//
// Everything shown comes from the server (zella_aiphone_today and the reads named in each view); the database decides
// every action again and refuses what this role can't do (NN-6, ARC-2, UX-3). Nothing here places a call, sends a
// message or turns a switch on by itself: the owner and the partner approve (AA1, AA2), and a refusal is shown in words.
import { useCallback, useRef, useState } from "react";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { K } from "./kit.js";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { navigate } from "../../router";
import { VIEWS, viewBadges, viewOf, viewPath } from "../aiPhone.js";
import { clock, useRead } from "./useRead";
import TodayView from "./TodayView";
import NumbersView from "./NumbersView";
import ReceptionistsView from "./ReceptionistsView";
import CallsView from "./CallsView";
import QualityView from "./QualityView";
import SwitchesView from "./SwitchesView";

const VIEW = { today: TodayView, numbers: NumbersView, receptionists: ReceptionistsView, calls: CallsView, quality: QualityView, switches: SwitchesView };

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
    <section className="zv tw:flex tw:flex-col tw:gap-4" aria-label="AI and phone">
      <header className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <div className="tw:min-w-0">
          <h1 className="tw:m-0 tw:text-[length:var(--zella-text-page)] tw:font-bold tw:leading-tight">AI and phone</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">AI receptionists, phone numbers and calls for every business.
            {today.okAt && <span data-updated> {today.status === "stale" ? "Last updated" : "Updated"} {clock(today.okAt)}.</span>}</p>
        </div>
        <div className={K.acts}>
          <Button type="button" variant="outline" className={K.tap} onClick={refresh} disabled={today.loading}><Icon name="refresh" size="sm" /> {today.loading ? "Refreshing" : "Refresh"}</Button>
          <Button type="button" variant="outline" className={K.tap} onClick={() => go("switches", { stop: true })}><Icon name="power_settings_new" size="sm" /> Stop something</Button>
        </div>
      </header>
      {/* the six views as tabs (owner, 20 Dec 2026): each view is an address, the current one aria-current */}
      <nav aria-label="AI and phone views" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:border-b tw:border-border">
        {VIEWS.map(([key, label]) => (
          <a key={key} href={viewPath(key)} aria-current={view === key ? "page" : undefined}
            onClick={(e) => { if (e.metaKey || e.ctrlKey || e.shiftKey || e.button) return; e.preventDefault(); go(key); }}
            className={`tw:inline-flex ${K.tap} tw:items-center tw:gap-1.5 tw:whitespace-nowrap tw:border-b-2 tw:px-3 tw:text-sm tw:no-underline ${view === key ? "tw:border-[var(--zella-coral)] tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground"}`}>
            {label}{badges[key] ? <span aria-label={`${badges[key]} waiting for you`}><StatusBadge tone="warning">{String(badges[key])}</StatusBadge></span> : null}
          </a>
        ))}
      </nav>
      {toast.text && (
        <Alert variant={toast.tone === "error" ? "destructive" : "default"} role={toast.tone === "error" ? "alert" : "status"} aria-live={toast.tone === "error" ? "assertive" : "polite"}>
          <AlertDescription className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2">
            <span>{toast.text}</span><Button type="button" variant="ghost" size="sm" className={K.tap} onClick={() => setToast({ text: "", tone: "ok" })}>Dismiss</Button>
          </AlertDescription>
        </Alert>
      )}
      {/* a new item address (/ai-phone/calls/<id>) opens that item, even from the same view */}
      <View key={`${view}:${itemId ?? ""}`} ctx={ctx} />
    </section>
  );
}
