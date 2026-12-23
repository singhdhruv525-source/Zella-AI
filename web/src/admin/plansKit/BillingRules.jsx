// Plans and offers: the unpaid bills and calling usage rules (owner, 20 Dec 2026: they moved here from Settings, beside
// the prices). Grace and suspend after are saved with platform_setting_save, a Zella Voice owner only, and the server
// checks each (0 to 60 and 0 to 120 days, owner-provision-business index.ts EDITABLE_SETTINGS). Automatic suspension
// and the calling usage rules are read only here: neither has a change offered in the dashboard.
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { useAsync, useForm } from "../../settings/SettingsKit";
import { AdminCallingUsage } from "../../settings/CallingUsagePanels";
import { Amount, Loaded, SettingsCard, SettingsField, SettingsFormCard, Value } from "../../settings/kit/SettingsParts.jsx";
import { callOwnerFunction, rpc } from "./io.js";
import { EmptyValue } from "../adminOps.jsx";

const setting = (rows, key) => rows.find((x) => x.key === key)?.value;

export function UnpaidBillsCard({ isOwner }) {
  const state = useAsync(() => callOwnerFunction("platform_settings_list"), []);
  return <Loaded state={state} rows={2}>{(s) => <UnpaidBillsForm rows={s.settings ?? []} isOwner={isOwner} />}</Loaded>;
}

function UnpaidBillsForm({ rows, isOwner }) {
  const initial = { payment_grace_days: String(setting(rows, "payment_grace_days") ?? ""), payment_suspend_after_days: String(setting(rows, "payment_suspend_after_days") ?? "") };
  const form = useForm(initial);
  const auto = setting(rows, "payment_auto_suspend") === true;
  // each changed setting on its own; one refused keeps the ones already stored as saved
  const save = () => form.save(async (v) => {
    const acknowledged = {};
    for (const k of Object.keys(initial)) {
      if (v[k] === form.saved[k]) continue;
      try { await callOwnerFunction("platform_setting_save", { key: k, value: v[k] }); }
      catch (err) { if (Object.keys(acknowledged).length) err.acknowledged = acknowledged; throw err; }
      acknowledged[k] = v[k];
    }
  });
  return (
    <SettingsFormCard form={form} onSave={save} readOnly={!isOwner} title="Unpaid bills" description="What happens when a business's payment fails. The payment service retries the card itself."
      hint="The server accepts 0 to 60 days of grace and 0 to 120 days before suspending. Every change is in the audit log.">
      {!isOwner && <p className="tw:m-0 tw:py-2 tw:text-sm tw:text-muted-foreground">Only a Zella Voice owner can change these.</p>}
      <SettingsField id="bill-grace" label="Grace after a failed payment" description="The business keeps working and is told.">
        <Amount id="bill-grace" value={form.values.payment_grace_days} onChange={form.set("payment_grace_days")} unit="days" />
      </SettingsField>
      <SettingsField inline label="Suspend automatically" description={auto ? "On: a business unpaid for the days below is paused." : "Off: a Zella Voice owner decides each time. It isn't changed from the dashboard."}>
        <StatusBadge tone={auto ? "warning" : "neutral"}>{auto ? "On" : "Off"}</StatusBadge>
      </SettingsField>
      <SettingsField id="bill-suspend" label="Suspend after" description="Days unpaid, only while automatic suspension is on.">
        <Amount id="bill-suspend" value={form.values.payment_suspend_after_days} onChange={form.set("payment_suspend_after_days")} unit="days unpaid" wide />
      </SettingsField>
    </SettingsFormCard>
  );
}

// The rules calls are counted by (zella_admin_call_usage's policy), read only.
export function CallingUsageRules() {
  const state = useAsync(() => {
    const now = Date.now();   // one day of records is enough: only the policy is read
    return rpc("zella_admin_call_usage", { p_business_id: null, p_from: new Date(now - 86400000).toISOString(), p_to: new Date(now).toISOString(), p_limit: 1, p_offset: 0 });
  }, []);
  return (
    <SettingsCard title="Calling usage" description="How AI call minutes are counted for each business's plan. Nothing is estimated: a call without its length isn't counted until it is fixed.">
      <Loaded state={state} rows={2}>{(d) => {
        const p = d?.policy ?? {};
        return (
          <>
            <SettingsField inline label="Rounding"><Value>{p.increment_seconds === 1 ? "To the second" : p.increment_seconds ? `In steps of ${p.increment_seconds} seconds` : <EmptyValue />}{p.rounding ? `, ${String(p.rounding).replace(/_/g, " ")}` : ""}</Value></SettingsField>
            <SettingsField inline label="Minimum per call"><Value>{p.minimum_billable_seconds ? `${p.minimum_billable_seconds} seconds` : "None"}</Value></SettingsField>
            <SettingsField inline label="Calls not counted"><Value>{p.ignore_under_seconds ? `Shorter than ${p.ignore_under_seconds} seconds` : "None"}</Value></SettingsField>
          </>
        );
      }}</Loaded>
    </SettingsCard>
  );
}

// The usage ledger, its open issues and the threshold notices, for the Reports tab.
export function CallingUsageLedger() {
  return (
    <SettingsCard title="Calling usage records" description="Every business's counted calls, open issues and allowance notices. Read only unless your role can manage billing.">
      <div className="tw:py-2"><AdminCallingUsage /></div>
    </SettingsCard>
  );
}
