// Operations: one page in the UI Kit (owner, 20 Dec 2026: "Four tabs", the mock-up approved the same day). Health,
// Go live, Automations and Integrations, each with its own address (/operations, /operations/go-live,
// /operations/automations[/runs|failed|templates], /operations/integrations). The old Platform operations,
// Automations and Integrations pages are gone; their addresses land here (opsLegacyTarget). One Refresh reloads the
// tab on screen. Reads need businesses.view; every change is checked again by the database (NN-6).
import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Icon } from "@/Icon";
import { navigate, segments, usePath } from "../../router";
import AutomationsTab from "./AutomationsTab.jsx";
import GoLiveTab from "./GoLiveTab.jsx";
import HealthTab from "./HealthTab.jsx";
import IntegrationsTab from "./IntegrationsTab.jsx";
import { TABS, TAP, opsPath, opsRoute } from "./opsWords.js";

const LINE = {
  health: "Health of the Zella Voice platform and anything that needs fixing.",
  "go-live": "Everything that has to be ready before texts, emails and calls reach customers. This page switches nothing on.",
  automations: "Reminders, follow ups and other automations for every business: their status, every run and failures.",
  integrations: "What each business asked for during setup, and which services are actually connected.",
};

// preview: { tab, view } for the development preview (/dev/mockups/ops-built*), which isn't at an /operations address
// onOpenTicket(ticketId): Integrations' requests open their ticket in Support (D-387); null for an admin without Support
export default function OperationsPage({ me, onNavigate, onOpenBusiness, onOpenTicket = null, preview = null }) {
  const path = usePath();
  const [, sub, view] = segments(path);
  const route = preview ?? opsRoute(sub, view, window.location.search);
  const [refresh, setRefresh] = useState(0);
  return (
    <section className="zv tw:flex tw:flex-col tw:gap-4" data-ops-tab={route.tab}>
      <header className="tw:flex tw:flex-wrap tw:items-start tw:justify-between tw:gap-3">
        <div className="tw:min-w-0">
          <h1 className="tw:m-0 tw:text-[length:var(--zella-text-page)] tw:font-bold tw:leading-tight">Operations</h1>
          <p className="tw:m-0 tw:mt-1 tw:text-muted-foreground">{LINE[route.tab]}</p>
        </div>
        <Button type="button" variant="outline" className={TAP} onClick={() => setRefresh((n) => n + 1)}><Icon name="refresh" size="sm" /> Refresh</Button>
      </header>
      <nav aria-label="Operations" className="tw:flex tw:gap-1 tw:overflow-x-auto tw:border-b tw:border-border">
        {TABS.map(([k, label]) => (
          <button key={k} type="button" aria-current={route.tab === k ? "page" : undefined} onClick={() => navigate(opsPath(k))}
            className={`tw:inline-flex ${TAP} tw:items-center tw:gap-1.5 tw:whitespace-nowrap tw:border-0 tw:border-b-2 tw:border-solid tw:bg-transparent tw:px-3 tw:text-sm ${route.tab === k ? "tw:border-[var(--zella-live)] tw:font-semibold tw:text-foreground" : "tw:border-transparent tw:text-muted-foreground"}`}>
            {label}
          </button>
        ))}
      </nav>
      <div key={`${route.tab}-${refresh}`}>
        {route.tab === "health" && <HealthTab me={me} refresh={refresh} onNavigate={onNavigate} onOpenBusiness={onOpenBusiness} />}
        {route.tab === "go-live" && <GoLiveTab refresh={refresh} />}
        {route.tab === "automations" && <AutomationsTab me={me} view={route.view} onOpenBusiness={onOpenBusiness} />}
        {route.tab === "integrations" && <IntegrationsTab onOpenBusiness={onOpenBusiness} onOpenTicket={onOpenTicket} />}
      </div>
    </section>
  );
}
