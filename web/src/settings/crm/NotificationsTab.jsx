// Settings, Notifications: what the team is told and how, the daily report (sql/zella_report_schedules.sql) and the usage alerts. The rules are the server's own and can't be changed yet, so they are shown, not offered.
import { useId } from "react";
import { cn } from "@/lib/utils";
import { Checkbox } from "@/components/ui/checkbox";
import { Label } from "@/components/ui/label";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { useLoad } from "../../BusinessShared";
import { Field } from "../../calendar/NewBooking";
import { formatDateTime } from "../../lib/format";
import { useForm } from "../SettingsKit";
import { Box, Dot, Facts, Flip, H, HEAD, Links, Loaded, NOTE, Status, Two, WIDE } from "./parts";
import { ask } from "./settingsApi";
import { EVENTS, REPORT_HOURS, REPORT_ROLES } from "./settingsModel";

const RESULT = { sent: "Sent", nothing_to_report: "No activity", failed: "Failed", missed: "Not sent" };
function Report({ ctx, row, onSaved }) {
  const id = useId(), off = !ctx.edit, form = useForm({ enabled: row?.enabled === true, hour: Number.isInteger(row?.local_hour) ? String(row.local_hour) : "18", roles: row?.recipient_roles ?? ["owner"], period: row?.period ?? "yesterday" }), v = form.values;
  const save = () => form.save(async (x) => { if (!x.roles.length) throw new Error("Choose at least one recipient."); await ask("zella_set_report_schedule", { p_business_id: ctx.w.id, p_kind: "daily_summary", p_patch: { enabled: x.enabled, recipient_roles: x.roles, period: x.period, local_hour: Number(x.hour) } }); onSaved(); }, "Changes saved.");
  return <Box title="Daily report" sub="Delivered in the app" form={off ? null : form} onSave={save}>
    <Flip label="Send daily report" checked={v.enabled} disabled={off || form.busy} onCheckedChange={form.set("enabled")} />
    <div className="tw:flex tw:flex-col tw:gap-4 tw:[&_[data-slot=native-select-wrapper]]:w-full"><Field id={`${id}h`} label="Time"><NativeSelect id={`${id}h`} className={WIDE} disabled={off || form.busy} value={v.hour} onChange={form.set("hour")}>{REPORT_HOURS.map(([h, l]) => <NativeSelectOption key={h} value={h}>{l}</NativeSelectOption>)}</NativeSelect></Field>
      <Field id={`${id}p`} label="Period"><NativeSelect id={`${id}p`} className={WIDE} disabled={off || form.busy} value={v.period} onChange={form.set("period")}><NativeSelectOption value="yesterday">Previous day</NativeSelectOption><NativeSelectOption value="last_24_hours">Last 24 hours</NativeSelectOption></NativeSelect></Field>
      <fieldset className="tw:m-0 tw:border-0 tw:p-0"><legend className="tw:p-0 tw:text-sm tw:font-medium">Recipients</legend><div className="tw:flex tw:flex-wrap tw:gap-x-5">{REPORT_ROLES.map(([k, l]) => <Label key={k} className={cn(H, "tw:flex tw:cursor-pointer tw:items-center tw:gap-2 tw:font-normal")}><Checkbox checked={v.roles.includes(k)} disabled={off || form.busy} onCheckedChange={(on) => form.set("roles")(REPORT_ROLES.map(([x]) => x).filter((x) => (x === k ? on === true : v.roles.includes(x))))} />{l}</Label>)}</div></fieldset></div>
    <Facts rows={[["Next report", row?.enabled && row.next_run_at ? formatDateTime(row.next_run_at, row.timezone ?? ctx.w.timezone) : "Not scheduled"], row?.last_run && ["Last report", RESULT[row.last_run.status] ?? row.last_run.status]].filter(Boolean)} /></Box>;
}

export function NotificationsTab({ ctx }) {
  const id = ctx.w.id, load = useLoad(() => ask("zella_report_schedules", { p_business_id: id }), [id]), live = useLoad(() => ask("zella_messaging_status", { p_business_id: id }), [id]), usage = useLoad(() => ask("zella_usage_preferences", { p_business_id: id }), [id]);
  return <Two left={<><Box title="Notification rules" sub="Emails go to owners and admins"><Table><TableHeader><TableRow className="tw:hover:bg-transparent">{["Event", "Recipients", "Channel"].map((h, i) => <TableHead key={h} className={cn(HEAD, !i && "tw:ps-0", i === 1 && "tw:max-sm:hidden")}>{h}</TableHead>)}</TableRow></TableHeader>
    <TableBody>{EVENTS.map(([icon, tint, what, who, how]) => <TableRow key={what}><TableCell className="tw:py-3 tw:ps-0 tw:whitespace-normal"><span className="tw:flex tw:items-center tw:gap-3 tw:font-medium"><Dot icon={icon} tint={tint} />{what}</span></TableCell><TableCell className="tw:whitespace-normal tw:max-sm:hidden">{who}</TableCell><TableCell><span className="tw:flex tw:gap-1.5">{how.map((h) => <Status key={h} tint={h === "Email" ? "info" : null}>{h}</Status>)}</span></TableCell></TableRow>)}</TableBody></Table>
    {live.data && !live.data.emails && <p className={NOTE}>Email sending isn&apos;t turned on yet. Notifications are delivered in the app.</p>}</Box>
    <Links wide title="Related settings" ctx={ctx} items={[["Notification history", "settings/notifications/history"], ["Automations", "settings/automations/library"], ["Sound and appearance", "settings/me/appearance"]]} /></>} right={<>
    <Loaded load={load} what="The daily report" rows={4}>{(rows) => { const row = (rows ?? []).find((r) => r.kind === "daily_summary"); return <Report ctx={ctx} row={row} onSaved={load.reload} />; }}</Loaded>
    <Box title="Usage alerts" sub="Sent to the account owner"><Loaded load={usage} what="Usage alerts" rows={1}>{(p) => <Facts rows={[["Minutes, texts, emails", (p.notify_thresholds ?? []).map((n) => `${n}%`).join(" and ")]]} />}</Loaded></Box></>} />;
}
