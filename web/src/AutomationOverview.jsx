// The automation list shown to the admin on a business's Automations tab, a kit table (owner's UI Kit, 20 Dec 2026). It lists every automation
// (even ones not set up yet), the ones preferred for the industry first, and how the owner is told.
import { CATALOG, NOTIFY_LABEL, automationStatusPill, catalogEntry, isPreferred, orderTypes } from "./automationCatalog";
import { Pill } from "./business/shared";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";

// renderAction(row, type): an optional last column (the business page puts Pause, Resume or Set up there).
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
  const muted = (t) => <span className="tw:text-muted-foreground">{t}</span>;
  return (
    <Table>
      <TableHeader><TableRow><TableHead>Automation</TableHead><TableHead>Status</TableHead><TableHead>Tells owner by</TableHead><TableHead>Settings</TableHead>{renderAction && <TableHead aria-label="Actions" />}</TableRow></TableHeader>
      <TableBody>
        {items.map(({ key, type, row }) => {
          const entry = catalogEntry(type);
          const name = row?.name || (entry ? entry[1](appointmentWord) : type);
          const on = row && row.status !== "disabled";
          const cfg = row?.trigger_config ?? {};
          const pill = row ? automationStatusPill(row.status) : null;
          return (
            <TableRow key={key}>
              <TableCell className="tw:min-w-[220px] tw:whitespace-normal">
                <strong className="tw:font-medium">{name}</strong>
                {industryName && isPreferred(type, industryName) && <> <Pill tone="success">Preferred for this business</Pill></>}
                {entry && <div className="tw:text-sm tw:text-muted-foreground">{entry[2](appointmentWord)}</div>}
                {!entry && row?.description && <div className="tw:text-sm tw:text-muted-foreground">{row.description}</div>}
              </TableCell>
              <TableCell>{pill ? <Pill tone={pill.tone}>{pill.label}</Pill> : muted("Not set up")}</TableCell>
              <TableCell>{on ? NOTIFY_LABEL[cfg.notify_via] ?? "Text and email" : muted("Not in use")}</TableCell>
              <TableCell className="tw:whitespace-normal">{on ? (entry ? describeSettings(cfg) : "Industry rule") : muted("Not in use")}</TableCell>
              {renderAction && <TableCell className="tw:text-right">{renderAction(row, type)}</TableCell>}
            </TableRow>
          );
        })}
      </TableBody>
    </Table>
  );
}
