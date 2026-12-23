// Mock-ups of the business's CRM (the app a business owner and team use): the CRM's own frame (components/zv/AppShell.jsx),
// menu groups and look, so a CRM mock-up is seen where it will live, never in the admin dashboard.
// Example names only. Not part of the app.
import { AppShell } from "../components/zv/AppShell.jsx";
import { SidebarBrand } from "../navigation/SidebarBrand";
import "../BusinessApp.css";

const NAV = [
  { label: null, items: [["today", "Home", "home"]] },
  { label: "Customers", items: [["calls", "Calls", "call"], ["inbox", "Messages", "chat", "2"], ["customers", "Clients", "group"], ["leads", "Leads", "filter_alt"]] },
  { label: "Schedule", items: [["calendar", "Calendar", "calendar_today"]] },
  { label: "Business", items: [["reports", "Reports", "monitoring"], ["settings", "Settings", "settings"]] },
].map((g) => ({ ...g, items: g.items.map(([id, label, icon, badge]) => ({ id, label, icon, badge })) }));

export function CrmFrame({ current, children }) {
  return (
    <div className="ba-root">
      <AppShell nav={NAV} current={current} brand={<SidebarBrand />} header={<span className="zv tw:font-semibold">Example Salon</span>} contentClassName="ba-content">{children}</AppShell>
    </div>
  );
}
