// Mock-ups of the business's CRM (the app a business owner and team use): the CRM's own frame, sidebar and look
// (BusinessApp.css, navigation/Sidebar), so a CRM mock-up is seen where it will live, never in the admin dashboard.
// Example names only. Not part of the app.
import { SidebarBrand } from "../navigation/SidebarBrand";
import { SidebarNav } from "../navigation/Sidebar";
import { Icon } from "../Icon";
import "../BusinessApp.css";

const GROUPS = [
  { id: "work", label: "Work", items: [
    { id: "today", label: "Today", icon: "today" }, { id: "inbox", label: "Inbox", icon: "inbox", badge: "attention" },
    { id: "calls", label: "Calls", icon: "call" }, { id: "calendar", label: "Calendar", icon: "calendar_month" },
  ] },
  { id: "people", label: "People", items: [
    { id: "customers", label: "Clients", icon: "group" }, { id: "leads", label: "Leads", icon: "person_add" },
  ] },
  { id: "business", label: "Business", items: [
    { id: "reports", label: "Reports", icon: "monitoring" }, { id: "settings", label: "Settings", icon: "settings" },
  ] },
];

export function CrmFrame({ current, children }) {
  return (
    <div className="ba-root">
      <aside id="ba-sidebar" className="ba-sidebar" aria-label="Main navigation">
        <SidebarBrand caption="Beauty & Salon CRM" />
        <div className="ba-sidebar-scroll">
          <SidebarNav groups={GROUPS} isActive={(item) => item.id === current} onOpen={() => {}} badges={{ attention: 2 }} />
        </div>
      </aside>
      <div className="ba-main">
        <header className="ba-header">
          <span className="tw:font-semibold">Example Salon</span>
          <label className="ba-search"><Icon name="search" size="sm" /><input placeholder="Search clients" aria-label="Search clients" /></label>
        </header>
        <main className="ba-content tw:p-6">{children}</main>
      </div>
    </div>
  );
}
