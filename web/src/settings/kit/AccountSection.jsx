// Settings, Your account: the signed in admin's own profile, sign in and security, alert emails, appearance and sign
// out. Admin roles and permissions moved to Security, Users and access (owner, 20 Dec 2026).
import { useState } from "react";
import { Switch } from "@/components/ui/switch";
import { supabase } from "../../supabase";
import { useAsync } from "../SettingsKit";
import { AccountSecurityPanel, MyProfilePanel, SignOutPanel } from "../PersonalPanels";
import { AppearancePanel } from "../AppearancePanel";
import { LinkRow, Loaded, SWITCH_TAP, SettingsCard, SettingsField } from "./SettingsParts.jsx";

export default function AccountSection({ email, go, onSignOut }) {
  return (
    <>
      <SettingsCard title="Your profile" description="Seen by other Zella Voice admins and on your changes in the audit log."><div className="tw:py-2"><MyProfilePanel email={email} /></div></SettingsCard>
      <SettingsCard title="Sign in and security" description="Zella Voice admins must use two step sign in."><div className="tw:py-2"><AccountSecurityPanel email={email} adminRequired /></div></SettingsCard>
      <AlertEmails />
      <SettingsCard title="Appearance" description="How the dashboard looks and sounds for you."><div className="tw:py-2"><AppearancePanel /></div></SettingsCard>
      <SettingsCard title="Admins and roles" description="Who is an admin, and what each role can do.">
        <LinkRow go={go} to="/users" label="In Security, Users and access" description="Beside the list of admins." />
      </SettingsCard>
      <SettingsCard><div className="tw:py-2"><SignOutPanel who="you" onSignOut={onSignOut} /></div></SettingsCard>
    </>
  );
}

// The email digest of platform alerts, for this admin only (zella_my_admin_alert_email).
function AlertEmails() {
  const state = useAsync(async () => {
    const { data, error } = await supabase.rpc("zella_my_admin_alert_email");
    if (error) throw error;
    return data;
  }, []);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  return (
    <SettingsCard title="Notifications" description="Platform alerts, for you only. Failed onboarding, payment failures, cancellations, provider outages, security findings and automation failures raise alerts.">
      <Loaded state={state} rows={1}>{(on) => (
        <SettingsField inline label="Email me platform alerts" description={error ? <span role="alert" className="tw:text-destructive">{error}</span> : on ? "You get the email digest." : "You don't get the email digest. Alerts still show in the bell."}>
          <Switch className={SWITCH_TAP} aria-label="Email me platform alerts" checked={Boolean(on)} disabled={busy} onCheckedChange={async (v) => {
            setBusy(true); setError("");
            const { error: e } = await supabase.rpc("zella_my_admin_alert_email", { p_enabled: v });
            setBusy(false);
            if (e) setError(`Not changed: ${e.message}`); else state.reload();
          }} />
        </SettingsField>
      )}</Loaded>
    </SettingsCard>
  );
}
