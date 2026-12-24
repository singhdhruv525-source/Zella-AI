// Settings (D-385, owner approved 24 Dec 2026; ARCHITECTURE 18.4e): eight tabs across the top and no menu beside them. What a tab leads to opens on a page of its own with Back, and Billing,
// My account, Help, Automations and Reports are pages with their own tabs until each has its place. Every address of the Settings page before it still opens (settingsModel placeOf).
import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Tabs, TabsList, TabsTrigger } from "@/components/ui/tabs";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { useLoad } from "../../BusinessShared";
import { PAYMENT_STOP_READ_ONLY } from "../../paymentStop";
import { useStopped } from "../../paymentStopContext";
import { BusinessTab } from "./BusinessTab";
import { CommunicationTab } from "./CommunicationTab";
import { HoursTab } from "./HoursTab";
import { IntegrationsTab } from "./IntegrationsTab";
import { LeadsTab } from "./LeadsTab";
import { NotificationsTab } from "./NotificationsTab";
import { SecurityTab } from "./SecurityTab";
import { ServicesTab } from "./ServicesTab";
import { settingsOf } from "./settingsApi";
import { GROUPS, TABS, placeOf, tabRefused, tabsFor } from "./settingsModel";
import { H } from "./parts";
import "../settings.css";

const BODY = { business: BusinessTab, hours: HoursTab, services: ServicesTab, communication: CommunicationTab, leads: LeadsTab, integrations: IntegrationsTab, notifications: NotificationsTab, security: SecurityTab };
const Head = ({ title, tabs, value, onTab }) => <><h1 className="tw:m-0 tw:text-2xl tw:font-bold tw:break-words">{title}</h1>
  {tabs.length > 1 && <Tabs value={value} onValueChange={onTab} activationMode="manual" className="tw:w-full tw:min-w-0 tw:overflow-x-auto tw:border-b tw:border-border"><TabsList variant="line" aria-label={title} className="tw:h-11! tw:gap-7 tw:border-0! tw:p-0">{tabs.map(([k, l]) => <TabsTrigger key={k} value={k} className="tw:h-11 tw:flex-none tw:px-0 tw:text-sm tw:after:bottom-0! tw:after:bg-[var(--zella-live)]!">{l}</TabsTrigger>)}</TabsList></Tabs>}</>;

// registry: every page this role has, by its address. context: what those pages are given
export function SettingsHub({ workspace, registry, refused, section, sub, base, context, onTest }) {
  const w = workspace, stopped = useStopped(), at = placeOf(w.role, registry, section, sub), tabs = tabsFor(w.role), manage = ["owner", "admin"].includes(w.role), lead = manage || w.role === "manager", { onGo } = context;
  const [now, setNow] = useState(() => new Date());
  useEffect(() => { const t = setInterval(() => setNow(new Date()), 60000); return () => clearInterval(t); }, []);
  const needs = !at.page && ["business", "hours"].includes(at.tab), load = useLoad(() => (needs ? settingsOf(w) : null), [w.id, needs]), Body = BODY[at.tab];
  const ctx = { ...context, w, manage, lead, stopped, edit: manage && !stopped, s: load.data, reload: load.reload, now, base, onTest };
  // on a phone the tabs scroll: the open one is brought into view
  useEffect(() => { document.querySelector("[data-settings] [role=tab][data-state=active]")?.scrollIntoView?.({ block: "nearest", inline: "center" }); }, [at.tab, at.page?.key]);
  const lost = at.missing && <Notice icon="info">{refused || tabRefused(w.role, section) ? "Your role can't open that settings page." : "That settings page doesn't exist."}</Notice>;
  if (at.page) {
    const title = at.group ? GROUPS[at.group.key] ?? at.group.label : at.page.label, parent = TABS.find(([k]) => k === at.tab);
    return <div data-settings className="zv tw:flex tw:min-w-0 tw:flex-col tw:gap-6 tw:[&>*]:min-w-0">{!at.group && <Button type="button" variant="ghost" className={`${H} tw:-ms-3 tw:-mb-5 tw:self-start tw:text-muted-foreground`} onClick={() => onGo(`settings/${at.tab}`)}><Icon name="arrow_back" size="sm" />{parent?.[1] ?? "Settings"}</Button>}
      <Head title={title} tabs={at.group ? at.group.items.filter((i) => typeof i.render !== "string").map((i) => [i.key, i.label]) : []} value={at.page.key} onTab={(k) => onGo(`settings/${at.group.key}/${k}`)} />{lost}
      <section className="zs"><div key={`${section}/${at.page.key}`} className="zs-page">{at.page.render(context)}</div></section></div>;
  }
  return <div data-settings className="zv tw:flex tw:min-w-0 tw:flex-col tw:gap-6 tw:[&>*]:min-w-0"><Head title="Settings" tabs={tabs} value={at.tab} onTab={(k) => onGo(`settings/${k}`)} />{lost}
    {stopped && <Notice icon="lock">{PAYMENT_STOP_READ_ONLY}</Notice>}
    {!manage && <Notice icon="lock">{at.tab === "leads" ? "You can edit routing rules, questions and custom fields. Other settings are managed by owners and admins." : "Settings are managed by owners and admins."}</Notice>}
    {needs && !load.data ? (load.error ? <StateView state="error" title="Settings didn't load" detail={load.error} onRetry={load.reload} retrying={load.loading} /> : <StateView state="loading" rows={6} />)
      : <>{needs && load.error && <Notice tone="warning" icon="history" role="alert" title="Showing the last settings we loaded" action={<Button type="button" variant="outline" className={H} onClick={load.reload}>Try again</Button>}>{load.error}</Notice>}<Body key={`${w.id}:${at.tab}`} ctx={ctx} /></>}</div>;
}
