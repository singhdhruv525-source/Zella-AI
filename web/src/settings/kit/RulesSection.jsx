// Settings, Rules: the timers and limits every business runs on (platform_settings, read with platform_settings_list
// and saved one setting at a time with platform_setting_save: a Zella Voice owner only, and the server checks each
// value against its own range, owner-provision-business index.ts EDITABLE_SETTINGS), the alert rules, and the weekly
// platform report. Unpaid bills and calling usage rules are on Plans and offers (owner, 20 Dec 2026).
import { useRef } from "react";
import { NativeSelect, NativeSelectOption } from "@/components/ui/native-select";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { supabase } from "../../supabase";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { useAsync, useForm, when } from "../SettingsKit";
import { isPlatformOwner } from "../../lib/platformOwner.js";
import AlertRulesPanel from "../panels/AlertRules";
import { NO_ANSWER, figureRows, readWeeklyReports, reportError, scheduleFacts, weekLabel } from "../weeklyReport";
import { Amount, LinkRow, Loaded, ReadOnlyNote, SettingsCard, SettingsField, SettingsFormCard, TAP, Value } from "./SettingsParts.jsx";
import { can } from "./canDo.js";
import { RULE_GROUPS, UNSET_DEFAULTS, asText, hourLabel } from "./rules.js";

const call = (action, fields = {}) => callOwnerFunction(action, fields);

export default function RulesSection({ me, go }) {
  const state = useAsync(() => call("platform_settings_list"), []);
  const owner = isPlatformOwner(me);
  return (
    <>
      {!owner && <ReadOnlyNote>Only a Zella Voice owner can change these rules. You can see the current values.</ReadOnlyNote>}
      <Loaded state={state}>{(s) => {
        const byKey = new Map(s.settings.map((x) => [x.key, x]));
        for (const [k, v] of Object.entries(UNSET_DEFAULTS)) if (!byKey.has(k)) byKey.set(k, { key: k, value: v });
        return RULE_GROUPS.map(([title, description, rows]) => <RuleGroup key={title} title={title} description={description} rows={rows} byKey={byKey} owner={owner} />);
      }}</Loaded>
      <SettingsCard title="Alerts" description="When Zella Voice admins are told about a problem, and how. Alerts show in the bell; emails start once emails are on for Zella Voice.">
        <div className="tw:py-2"><AlertRulesPanel me={me} /></div>
      </SettingsCard>
      <WeeklyReport me={me} />
      <SettingsCard>
        <LinkRow go={go} to="/plans" label="Unpaid bills and calling usage rules" description="They are on Plans and offers, beside the prices." action="Open Plans and offers" />
      </SettingsCard>
    </>
  );
}

// One card per group: each changed setting is saved on its own; if one is refused, the ones already stored count as
// saved (err.acknowledged) and Reset puts back only the rest.
function RuleGroup({ title, description, rows, byKey, owner }) {
  const present = rows.filter(([k]) => byKey.has(k));
  const initial = Object.fromEntries(present.map(([k]) => [k, asText(byKey.get(k).value)]));
  const form = useForm(initial);
  const base = useRef(initial);
  const save = () => form.save(async (v) => {
    const acknowledged = {};
    for (const [k] of present) {
      if (v[k] === base.current[k]) continue;
      try {
        await call("platform_setting_save", { key: k, value: v[k] });
      } catch (err) {
        if (Object.keys(acknowledged).length) err.acknowledged = acknowledged;
        throw err;
      }
      acknowledged[k] = v[k];
      base.current = { ...base.current, [k]: v[k] };
    }
  });
  const changedAt = present.map(([k]) => byKey.get(k).updated_at).filter(Boolean).sort().pop();
  return (
    <SettingsFormCard form={form} onSave={save} readOnly={!owner} title={title} description={description}
      hint={`The server checks each value. Every change is in the audit log.${changedAt ? ` Last changed ${when(changedAt)}.` : ""}`}>
      {rows.map(([k, label, help, unit]) => {
        const id = `rule-${k}`;
        if (!byKey.has(k)) return <SettingsField key={k} inline label={label} description={help}><StatusBadge tone="neutral">Not available yet</StatusBadge></SettingsField>;
        return (
          <SettingsField key={k} id={id} label={label} description={help}>
            {unit === "hour"
              ? <NativeSelect id={id} className={TAP} value={form.values[k]} onChange={form.set(k)}>
                {Array.from({ length: 24 }, (_, h) => <NativeSelectOption key={h} value={String(h)}>{hourLabel(h)}</NativeSelectOption>)}</NativeSelect>
              : <Amount id={id} value={form.values[k]} onChange={form.set(k)} unit={unit} inputMode={k === "response_sample_rate" ? "decimal" : "numeric"} />}
          </SettingsField>
        );
      })}
    </SettingsFormCard>
  );
}

// The weekly platform report (sql/zella_weekly_platform_report.sql): needs reports.view, checked again by the server.
function WeeklyReport({ me }) {
  const allowed = can(me, "reports.view");
  const state = useAsync(async () => {
    if (!allowed) return null;
    const { data, error } = await supabase.rpc("zella_admin_weekly_reports", { p_limit: 12 });
    if (error) throw new Error(reportError(error.message));
    const answer = readWeeklyReports(data);
    if (!answer) throw new Error(NO_ANSWER);
    return answer;
  }, [allowed]);
  return (
    <SettingsCard title="Weekly platform report" description="A summary of the week for Zella Voice owners. Counts only: no names, numbers or messages.">
      {!allowed ? <p className="tw:m-0 tw:py-2 tw:text-sm tw:text-muted-foreground">{reportError("NOT_ALLOWED")}</p> : (
        <Loaded state={state}>{(d) => {
          const [latest] = d.reports;
          return (
            <>
              {scheduleFacts(d.schedule, when).map(([label, value]) => <SettingsField key={label} label={label}><Value>{value}</Value></SettingsField>)}
              {latest
                ? <>
                  <SettingsField label="Latest report" description={`Made ${when(latest.created_at)}.`}><Value>{weekLabel(latest.period_start, latest.period_end)}</Value></SettingsField>
                  {figureRows(latest.summary).map((f) => <SettingsField key={f.key} inline label={f.label} description={f.definition}><Value>{f.value}</Value></SettingsField>)}
                </>
                : <SettingsField label="Reports so far" description="The first is made on the Monday after the weekly job is switched on."><Value>None yet</Value></SettingsField>}
            </>
          );
        }}</Loaded>
      )}
    </SettingsCard>
  );
}
