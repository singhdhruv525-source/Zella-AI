// Settings, Data and privacy: how long a canceled business is kept (retention_days, a Zella Voice owner only, the
// server checks 30 to 3650 days), every canceled business with its retention date, customer data request counts, and
// the approvals that wait for a Zella Voice owner: account deletions, the period of each kind of data, legal
// holds and deleting runs (DataRetention: each checked again by the server), and the list of whole business exports. Nothing here deletes a
// business by itself. The old /settings/security/retention and /settings/tenants/data addresses open this page.
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { useAsync, useForm, when, words } from "../SettingsKit";
import { retentionState } from "../../businessLifecycle";
import { isPlatformOwner } from "../../lib/platformOwner.js";
import DataRetention from "../panels/DataRetention";
import BusinessExport from "../panels/BusinessExport";
import { Amount, Loaded, ReadOnlyNote, SettingsCard, SettingsField, SettingsFormCard, Value } from "./SettingsParts.jsx";
import { can } from "./canDo.js";

const call = (action, payload) => callOwnerFunction(action, payload);
const TONE = { success: "success", warning: "warning", danger: "danger", accent: "info" };

export default function DataSection({ me }) {
  const state = useAsync(() => (can(me, "security.view") ? call("privacy_overview") : Promise.resolve(null)), []);
  if (!can(me, "security.view")) return <ReadOnlyNote>Data and privacy needs the security permission. A Zella Voice owner can give it in Security, Users and access.</ReadOnlyNote>;
  return (
    <>
      <Loaded state={state}>{(p) => (
        <>
          <KeptCard me={me} days={p.retentionDays} unset={p.retentionSetting === "default"} />
          <CanceledCard rows={p.cancelled ?? []} />
          <SettingsCard title="Customer data requests" description="A copy, a correction, stop using, or erase. Each business handles its own, in its CRM, within 30 days. Counts only.">
            <SettingsField inline label="Open"><Value>{p.requests.open}</Value></SettingsField>
            <SettingsField inline label="Overdue"><Value>{p.requests.overdue}</Value></SettingsField>
            {/* byKind counts every request, closed ones too (privacy_overview), so each kind says so */}
            {Object.entries(p.requests.byKind).map(([k, v]) => <SettingsField key={k} inline label={`${words(k)}, every request kept`}><Value>{v}</Value></SettingsField>)}
          </SettingsCard>
        </>
      )}</Loaded>
      <SettingsCard title="Whole business exports" description="A business's full copy of its data. Only its owner asks for one, and only they receive it.">
        <div className="tw:py-2"><BusinessExport /></div>
      </SettingsCard>
      <SettingsCard title="How long each kind of data is kept" description="Each period waits for legal review. Account deletions, legal holds and deleting runs are approved here; a run lists what it would delete first.">
        <div className="tw:py-2"><DataRetention me={me} /></div>
      </SettingsCard>
    </>
  );
}

function KeptCard({ me, days, unset }) {
  const form = useForm({ value: String(days ?? "") });
  const owner = isPlatformOwner(me);
  return (
    <SettingsFormCard form={form} readOnly={!owner} title="A canceled business" description="How long its records are kept after it is canceled. Changing it changes the date for businesses canceled from now on."
      hint={unset ? "Not set, so the database keeps 90 days now. The server accepts 30 to 3650 days." : "The server accepts 30 to 3650 days. Waiting for legal review."}
      onSave={() => form.save(async (v) => { await call("platform_setting_save", { key: "retention_days", value: v.value }); })}>
      <SettingsField id="kept-days" label="Kept for" description={owner ? "After a final export offer." : "Only a Zella Voice owner can change this."}>
        <Amount id="kept-days" value={form.values.value} onChange={form.set("value")} unit="days" />
      </SettingsField>
    </SettingsFormCard>
  );
}

function CanceledCard({ rows }) {
  const past = rows.filter((b) => b.past_retention).length;
  return (
    <SettingsCard title="Canceled businesses" description="Their records stay until the retention date. Nothing is deleted automatically."
      action={past > 0 ? <StatusBadge tone="warning">{past} past the date</StatusBadge> : null}>
      {rows.length === 0 ? <p className="tw:m-0 tw:py-2 tw:text-sm tw:text-muted-foreground">No canceled businesses.</p> : (
        <Table>
          <TableHeader><TableRow><TableHead>Business</TableHead><TableHead>Canceled</TableHead><TableHead>Retention date</TableHead><TableHead>State</TableHead></TableRow></TableHeader>
          <TableBody>{rows.map((b) => {
            const [label, tone] = retentionState(b);
            return (
              <TableRow key={b.id ?? `${b.name}${b.cancelled_at}`}>
                <TableCell className="tw:whitespace-normal tw:font-medium">{b.name}</TableCell><TableCell>{when(b.cancelled_at)}</TableCell>
                <TableCell>{b.retention_until ? when(b.retention_until) : "Not set"}</TableCell><TableCell><StatusBadge tone={TONE[tone] ?? "neutral"}>{label}</StatusBadge></TableCell>
              </TableRow>
            );
          })}</TableBody>
        </Table>
      )}
    </SettingsCard>
  );
}
