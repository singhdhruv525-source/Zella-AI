// The automation list shown to the admin on a business's Automations tab, in the kit's rows (owner-approved mock-up
// web/src/dev/KitBusinessTabs.jsx): every automation (even ones not set up yet), the ones preferred for the industry
// first, each with its status in a word (UX-14), what it does, how the owner is told and its settings.
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { CATALOG, NOTIFY_LABEL, automationStatusPill, catalogEntry, isPreferred, orderTypes } from "./automationCatalog";
import { IconRow } from "./business/kit";

// one icon per kind of automation (the same for every industry, BIZ-10); an industry's own rule has the generic one
const ICON = {
  appointment_reminder: "event_upcoming", appointment_confirmation: "event_available", no_show_follow_up: "event_busy",
  missed_call_follow_up: "phone_missed", new_lead_callback: "person_add", post_appointment_follow_up: "rate_review",
  quote_follow_up: "request_quote", lead_reactivation: "replay", waitlist_offer: "hourglass_top", staff_unavailable: "person_off",
};

// renderAction(row, type): the row's action (the business page puts Pause, Resume or Set up there).
export default function AutomationOverview({ rows, industryName, appointmentWord = "appointment", describeSettings, renderAction }) {
  const list = rows ?? [];
  const baseTypes = CATALOG.map(([t]) => t);
  // The ten standard automations (listed even when not set up) plus each industry rule, preferred first.
  const items = [
    ...baseTypes.map((type) => ({ key: type, type, row: list.find((r) => r.trigger_type === type) ?? null })),
    ...list.filter((r) => !baseTypes.includes(r.trigger_type)).map((row, i) => ({ key: row.id ?? `${row.trigger_type}-${i}`, type: row.trigger_type, row })),
  ];
  const order = orderTypes(items.map((i) => i.type), industryName);
  items.sort((a, b) => (isPreferred(b.type, industryName) - isPreferred(a.type, industryName)) || (order.indexOf(a.type) - order.indexOf(b.type)));
  return (
    <div className="tw:flex tw:flex-col tw:divide-y">
      {items.map(({ key, type, row }) => {
        const entry = catalogEntry(type);
        const name = row?.name || (entry ? entry[1](appointmentWord) : type);
        const on = row && row.status !== "disabled";
        const cfg = row?.trigger_config ?? {};
        const pill = row ? automationStatusPill(row.status) : null;
        const what = entry ? entry[2](appointmentWord) : row?.description;
        return (
          <IconRow key={key} icon={ICON[type] ?? "bolt"} title={name}
            badge={<>
              {pill ? <StatusBadge tone={pill.tone}>{pill.label}</StatusBadge> : <StatusBadge tone="neutral">Not set up</StatusBadge>}
              {industryName && isPreferred(type, industryName) && <StatusBadge tone="success">Preferred for this business</StatusBadge>}
            </>}
            action={renderAction ? renderAction(row, type) : null}>
            {what && <span className="tw:block">{what}</span>}
            <span className="tw:block">{on
              ? `Tells the owner by ${(NOTIFY_LABEL[cfg.notify_via] ?? "Text and email").toLowerCase()}. ${entry ? `Settings: ${describeSettings(cfg).replace(/^Default settings$/, "the defaults")}.` : "Industry rule."}`
              : "Not in use."}</span>
          </IconRow>
        );
      })}
    </div>
  );
}
