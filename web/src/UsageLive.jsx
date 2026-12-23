import { useCallback, useEffect, useRef, useState } from "react";
import { supabase } from "./supabase";
import { Icon } from "./BusinessUI";
import { usageBanner } from "./usageBanner";

// Live usage on Home (owners only; zella_billing_overview refuses everyone else, and then nothing shows).
// Refreshes every minute while the page is visible, when the window gets focus, and straight away when an 80% or 100%
// notice arrives in the bell (BusinessWork dispatches "zella:usage"). Banners follow docs/DESIGN_SYSTEM.md,
// Notifications: a ring that fills to the percentage, a short label, a warm headline, the facts, one action.

const RES = ["minutes", "texts", "emails"];
const REFRESH_MS = 60000;
const seenKey = (w, res, level, from) => `zella:usage-banner:${w}:${res}:${level}:${from}`;
const wasDismissed = (k) => { try { return localStorage.getItem(k) === "1"; } catch { return false; } };
const dismiss = (k) => { try { localStorage.setItem(k, "1"); } catch { /* private mode: it shows again next time */ } };

// One read for the page: { data, state: "loading" | "ready" | "hidden" | "failed" }. Home's receptionist card shows the
// minutes, texts and emails from the same answer.
export function useUsage(workspace, refresh) {
  const [data, setData] = useState(null);
  const [state, setState] = useState("loading");   // loading | ready | hidden | failed
  const latest = useRef(0);   // only the newest request may change what is shown

  const load = useCallback(async () => {
    const mine = ++latest.current;
    const { data: d, error } = await supabase.rpc("zella_billing_overview", { p_business_id: workspace.id });
    if (mine !== latest.current) return;   // a newer refresh started (or the page left): this answer is out of date
    if (error) {
      // not the owner, or billing not installed: show nothing; any other error is shown (stale numbers stay, marked)
      if (/NOT_ALLOWED|PGRST202|zella_billing_overview[^\n]*does not exist/i.test(`${error.code ?? ""} ${error.message ?? ""}`)) setState("hidden");
      else setState("failed");
      return;
    }
    setData(d); setState("ready");
  }, [workspace.id]);

  useEffect(() => {
    load();
    const timer = setInterval(() => { if (document.visibilityState === "visible") load(); }, REFRESH_MS);
    const now = () => load();
    window.addEventListener("focus", now);
    window.addEventListener("zella:usage", now);
    return () => { latest.current += 1; clearInterval(timer); window.removeEventListener("focus", now); window.removeEventListener("zella:usage", now); };
  }, [load, refresh]);
  return { data, state };
}

const configured = (data) => RES.some((k) => data?.usage?.[k]?.configured);

// The warnings at 80% and 100%, at the top of the page.
export function UsageBanners({ workspace, usage: { data }, onGo }) {
  const [, setTick] = useState(0);
  if (!configured(data)) return null;
  const from = data.period?.from ?? "";
  const banners = RES.map((k) => [k, usageBanner(k, data.usage[k], data.period?.days_left)])
    .filter(([, b]) => b)
    .map(([k, b]) => ({ ...b, key: seenKey(workspace.id, k, b.tone === "urgent" || b.kicker === "Limit reached" ? 100 : 80, from) }))
    .filter((b) => b.tone === "urgent" || !wasDismissed(b.key));
  if (!banners.length) return null;
  return (
    <section className="ul-wrap" aria-label="Usage warnings">
      {banners.map((b) => (
        <div key={b.key} className={`ul-banner tone-${b.tone}`} role={b.tone === "urgent" ? "alert" : "status"}>
          <span className="ul-banner-icon"><Icon name={b.tone === "urgent" ? "error" : "timer"} size="sm" /></span>
          <div className="ul-banner-text">
            <span className="ba-kicker">{b.kicker}</span>
            <strong>{b.title}</strong>
            <p>{b.body}</p>
          </div>
          <div className="ul-banner-actions">
            <button type="button" className="ba-btn sm primary" onClick={() => onGo?.("settings")}>{b.action}</button>
            {b.tone !== "urgent" && <button type="button" className="ba-btn sm ghost" aria-label="Dismiss" onClick={() => { dismiss(b.key); setTick((t) => t + 1); }}><Icon name="close" size="sm" /></button>}
          </div>
        </div>
      ))}
    </section>
  );
}
