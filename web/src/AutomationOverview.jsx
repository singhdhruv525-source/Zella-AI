// The automation list shown to the admin on a business's Automations tab, in the kit's rows (owner-approved mock-up
// web/src/dev/KitBusinessTabs.jsx): every automation (even ones not set up yet), the ones preferred for the industry
// first, the set up ones leading and the rest in a fold, each with its status in a word (UX-14), what it does and, for one
// that is on, how the owner is told and its settings.
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { CATALOG, NOTIFY_LABEL, automationStatusPill, catalogEntry, isPreferred, orderTypes } from "./automationCatalog";
import { Icon } from "@/Icon";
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
  // set up first (owner-approved density, compare/differences.md 13 Dec 2026); the ones not set up fold away
  const setUp = items.filter((i) => i.row);
  const notSet = items.filter((i) => !i.row);
  const line = ({ key, type, row }) => {
    const entry = catalogEntry(type);
    const name = row?.name || (entry ? entry[1](appointmentWord) : type);
    // only an active automation sends; a paused one is said by its pill
    const on = row?.status === "active";
    const cfg = row?.trigger_config ?? {};
    const pill = row ? automationStatusPill(row.status) : null;
    const what = entry ? entry[2](appointmentWord) : row?.description;
    return (
      <IconRow key={key} icon={ICON[type] ?? "bolt"} title={name}
        badge={pill ? <StatusBadge tone={pill.tone}>{pill.label}</StatusBadge> : <StatusBadge tone="neutral">Not set up</StatusBadge>}
        action={renderAction ? renderAction(row, type) : null}>
        {what && <span className="tw:block">{what}</span>}
        {/* how it runs, only for one that is on */}
        {on && <span className="tw:block">{`Tells the owner by ${(NOTIFY_LABEL[cfg.notify_via] ?? "Text and email").toLowerCase()}. ${entry ? `Settings: ${describeSettings(cfg).replace(/^Default settings$/, "the defaults")}.` : "Industry rule."}`}</span>}
      </IconRow>
    );
  };
  return (
    <div className="tw:flex tw:flex-col tw:gap-2">
      {setUp.length > 0 ? <div className="tw:flex tw:flex-col tw:divide-y">{setUp.map(line)}</div>
        : <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">None set up yet.</p>}
      {notSet.length > 0 && (
        <details className="tw:group tw:border-t tw:pt-2">
          <summary className="tw:flex tw:min-h-[var(--zella-tap-min)] tw:cursor-pointer tw:list-none tw:items-center tw:justify-between tw:gap-3 tw:rounded-[var(--zella-radius-control)] tw:text-sm tw:font-medium tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring tw:[&::-webkit-details-marker]:hidden">
            Not set up ({notSet.length})<Icon name="expand_more" size="sm" className="tw:motion-safe:transition-transform tw:group-open:rotate-180" />
          </summary>
          <div className="tw:flex tw:flex-col tw:divide-y tw:pt-2">{notSet.map(line)}</div>
        </details>
      )}
    </div>
  );
}
