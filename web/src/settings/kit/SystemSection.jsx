// Settings, System (owner, 20 Dec 2026: one read only System page, in plain words): where this is, whether each
// server key is added (never its value or its name in code), every feature switch, the daily safety checks and where
// events come in. Switches are changed only in AI and phone, Switches. Read with platform_status, dev_overview and
// security_overview (businesses.view and security.view, checked by the server).
import { Alert, AlertDescription, AlertTitle } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { useAsync, when } from "../SettingsKit";
import { Loaded, OnOff, SettingsCard, SettingsField, TAP, Value } from "./SettingsParts.jsx";
import { can } from "./canDo.js";
import { EVENT_SOURCES, environmentWords, keyGroups, switchRows } from "./system.js";

const call = (action, payload) => callOwnerFunction(action, payload);

export default function SystemSection({ me, go }) {
  const state = useAsync(() => Promise.all([call("platform_status"), call("dev_overview")]), []);
  const security = useAsync(() => (can(me, "security.view") ? call("security_overview") : Promise.resolve(null)), []);
  return (
    <>
      <Alert><Icon name="info" size="sm" /><AlertTitle>Read only</AlertTitle>
        <AlertDescription>How Zella Voice is set up. Switches are changed in AI and phone, Switches; keys are added on the server and never shown.
          <span className="tw:mt-2 tw:block"><Button type="button" variant="outline" size="sm" className={TAP} onClick={() => go("/ai-phone/switches")}>Open AI and phone, Switches</Button></span></AlertDescription></Alert>
      <Loaded state={state}>{([p, d]) => {
        const switches = switchRows(d.flags);
        return (
          <>
            <SettingsCard title="Environment">
              <SettingsField inline label="Where this is"><Value>{environmentWords(d)}</Value></SettingsField>
              <SettingsField inline label="App address for links sent to people" description="Needed before go live."><StatusBadge tone={p.appUrl ? "success" : "warning"}>{p.appUrl ? "Set" : "Not set"}</StatusBadge></SettingsField>
              <SettingsField inline label="Switches on"><Value>{switches.filter((s) => s.on).length} of {switches.length}</Value></SettingsField>
              <SettingsField inline label="Settings last changed"><Value>{when(d.configVersion)}</Value></SettingsField>
            </SettingsCard>
            {keyGroups(p.configuration).map((g) => (
              <SettingsCard key={g.group} title={`Keys: ${g.title.toLowerCase()}`} description="Whether each is added on the server. Values never leave the server.">
                {g.rows.map((r) => <SettingsField key={r.name} inline label={r.name}><StatusBadge tone={r.tone}>{r.state}</StatusBadge></SettingsField>)}
              </SettingsCard>
            ))}
            <SettingsCard title="Feature switches" description="Read only. Changed in AI and phone, Switches, where turning one on needs a second Zella Voice owner.">
              {switches.length === 0 ? <p className="tw:m-0 tw:py-2 tw:text-sm tw:text-muted-foreground">No switches are stored yet.</p>
                : switches.map((s) => <SettingsField key={s.name} inline label={s.name} description={s.updated_at ? `Changed ${when(s.updated_at)}.` : undefined}><OnOff on={s.on} /></SettingsField>)}
            </SettingsCard>
          </>
        );
      }}</Loaded>
      {can(me, "security.view") && (
        <Loaded state={security}>{(s) => s && (
          <SettingsCard title="Safety checks" description="Checked daily. A problem raises an alert.">
            <SettingsField inline label="Tables with row security"><Value>{s.rls ? `${s.rls.with_rls} of ${s.rls.tables}` : "Not available"}</Value></SettingsField>
            <SettingsField inline label="Business tables open to every signed in person"><Value>{s.leak ? (s.leak.open_policies?.length ?? 0) || "None" : "Not available"}</Value></SettingsField>
            <SettingsField inline label="Business tables anyone signed out can read"><Value>{s.leak ? (s.leak.anon_can_read?.length ?? 0) || "None" : "Not available"}</Value></SettingsField>
            <SettingsField inline label="Admins with two step sign in"><Value>{s.adminCount - s.adminsWithoutMfa} of {s.adminCount}</Value></SettingsField>
            <SettingsField inline label="Stored business connection keys" description="Values are never shown."><Value>{s.integrationSecrets}</Value></SettingsField>
            {s.refusals24h !== null && s.refusals24h !== undefined && <SettingsField inline label="Admin actions refused, last 24 hours"><Value>{s.refusals24h}</Value></SettingsField>}
          </SettingsCard>
        )}</Loaded>
      )}
      <SettingsCard title="Where events come in" description="Services that send Zella Voice events. Each is checked on arrival and tied to its business.">
        {EVENT_SOURCES.map(([n, how]) => <SettingsField key={n} inline label={n}><Value>{how}</Value></SettingsField>)}
      </SettingsCard>
    </>
  );
}
