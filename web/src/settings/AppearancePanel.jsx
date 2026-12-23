import { useState } from "react";
import { APP_SCOPE, resetAppearance, retryAppearanceSave, sidebarMode, updateAppearance, useAppearance, useAppearanceSave } from "../appearance";
import { Banner, Card, Toggle } from "./SettingsKit";
import { chime, deviceAlerts, setDeviceAlerts } from "../liveAlerts";

// Settings > Personal > Appearance (admin and CRM). Personal only: it changes how this app (admin or CRM, each kept
// apart) is laid out for the person signed in, on every device, and never for anyone else. The CRM's colors, font and
// corners are picked in Customize (customize/CustomizePanel.jsx). Every change applies at once and is saved to their account.

const SIDEBAR = [
  { key: "full", label: "Full list", text: "Icons with their names" },
  { key: "compact", label: "Slim dock", text: "Icons only, with names when you point at one" },
];

// The one notification choice: the chime when something new arrives (on by default, saved for this browser).
function NotificationSound() {
  const [on, setOn] = useState(() => deviceAlerts().sound);
  return (
    <Card title="Notification sound">
      <ul className="zs-rows"><li><div><strong>Play a sound for new notifications</strong><small>A soft chime. Urgent alerts sound different.</small></div>
        <Toggle on={on} label="Notification sound" onChange={(v) => { setOn(setDeviceAlerts({ sound: v }).sound); if (v) chime("info"); }} /></li></ul>
    </Card>
  );
}

// Shown changes are only on this device until the account confirms the save.
function SaveStatus() {
  const save = useAppearanceSave();
  if (save.status === "failed") {
    return (
      <Banner tone="error">
        Your choice is showing on this device but wasn't saved to your account ({save.error}). Other devices won't see it yet.{" "}
        <button type="button" className="zs-link" onClick={retryAppearanceSave}>Try again</button>
      </Banner>
    );
  }
  const text = save.status === "saved" ? "Saved to your account." : "Saving to your account…";
  return <p className="zs-hint" role="status" aria-live="polite">{text}</p>;
}

export function AppearancePanel() {
  const look = useAppearance();
  // WAI-ARIA radio group: one tab stop (the chosen one); arrow keys move and choose, wrapping at the ends
  const radioKeys = (e) => {
    const step = { ArrowRight: 1, ArrowDown: 1, ArrowLeft: -1, ArrowUp: -1 }[e.key];
    if (!step) return;
    e.preventDefault();
    const radios = [...e.currentTarget.parentElement.querySelectorAll("[role=radio]")];
    const next = radios[(radios.indexOf(e.currentTarget) + step + radios.length) % radios.length];
    next.focus();
    updateAppearance({ sidebar: next.dataset.value });
  };
  return (
    <>
      <Banner>
        These settings change how {APP_SCOPE === "crm" ? "the CRM" : "the admin dashboard"} looks for you only, on every device you sign in on.
        {APP_SCOPE === "crm" ? " The admin dashboard" : " The CRM"} has its own setting, and everyone else keeps their own. Changes show here
        straight away and are then saved to your account.
      </Banner>
      <SaveStatus />

      <Card title="Sidebar" sub={`Now: ${sidebarMode(look) === "compact" ? "a slim dock" : "the full list"}. The button at the top ${APP_SCOPE === "crm" ? "left of the page" : "of the sidebar"} switches it too.`}>
        <div className="zs-look-grid" role="radiogroup" aria-label="Sidebar">
          {SIDEBAR.map((o) => (
            <button key={o.key} type="button" role="radio" aria-checked={sidebarMode(look) === o.key}
              tabIndex={sidebarMode(look) === o.key ? 0 : -1} onKeyDown={radioKeys} data-value={o.key}
              className={`zs-look ${sidebarMode(look) === o.key ? "on" : ""}`} onClick={() => updateAppearance({ sidebar: o.key })}>
              <strong>{o.label}</strong>
              <small>{o.text}</small>
            </button>
          ))}
        </div>
      </Card>

      {APP_SCOPE === "crm" && <Card title="Colors, font and layout" sub="Open Customize, the palette button at the top of the CRM, to pick a theme color, font, corners and more. Only you see it." />}

      <NotificationSound />

      <Card title="Start again">
        <div className="zs-bg-actions">
          <button type="button" className="zs-btn" onClick={resetAppearance}>Back to the default</button>
          <small className="zs-hint">{APP_SCOPE === "crm" ? "The full sidebar list and Zella Voice's own colors, font and corners." : "The full sidebar list."}</small>
        </div>
      </Card>
    </>
  );
}
