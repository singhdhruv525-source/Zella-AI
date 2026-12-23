// Security, Users and access: what each admin role may do, where it is checked, and the sign in policy (owner, 20 Dec
// 2026: admin roles, permissions and the sign in policy moved here from Settings, beside the list of admins). In the
// owner's UI Kit settings cards. Read with roles_get and security_overview; a change to a role is asked with
// roles_request and applies only once the other Zella Voice owner approves it (the server checks roles.manage); the
// request waits in the page's own Waiting for a second person list.
import { useState } from "react";
import { Alert, AlertDescription } from "@/components/ui/alert";
import { Button } from "@/components/ui/button";
import { Checkbox } from "@/components/ui/checkbox";
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from "@/components/ui/table";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { useAsync, useForm } from "../settings/SettingsKit";
import { Loaded, SettingsCard, SettingsField, TAP, Value } from "../settings/kit/SettingsParts.jsx";
import { can } from "../settings/kit/canDo.js";
import { failureNote } from "../copy/secondPerson";
import { GuardConfirm } from "../ui/ConfirmPopup";

const call = (action, payload) => callOwnerFunction(action, payload);

// onAsked: a new request reloads the page's waiting list (Users and access lists role requests with the others)
export default function RolesAccess({ me, onAsked }) {
  const state = useAsync(() => call("roles_get"), []);
  const reloadAll = () => { state.reload(); onAsked?.(); };
  return (
    <div className="zv tw:mt-6 tw:space-y-4">
      <Loaded state={state}>{(d) => (
        <>
          <RoleMatrix data={d} reload={reloadAll} canEdit={d.canEdit && can(me, "roles.manage")} />
          <SettingsCard title="Where permissions are checked" description="Admin roles only. Business roles (owner, admin, manager, staff, viewer) are separate and set inside each business.">
            <SettingsField label="Admin dashboard actions"><Value>The server checks the role and permission before every action.</Value></SettingsField>
            <SettingsField label="Database tools (health, incidents, offers)"><Value>Each checks the admin's role again in the database.</Value></SettingsField>
            <SettingsField label="Business data"><Value>Row security and role checks inside each business.</Value></SettingsField>
          </SettingsCard>
        </>
      )}</Loaded>
      <SignInPolicy />
    </div>
  );
}

function RoleMatrix({ data, reload, canEdit }) {
  const initial = Object.fromEntries(data.roles.map((r) => [r.key, r.permissions]));
  const form = useForm(initial);
  const [asking, setAsking] = useState(false);
  const [asked, setAsked] = useState("");
  // the permissions the form started from; when the server's ones change (an approval), an untouched form follows them,
  // and edits in progress are kept but can't be sent until discarded, so old permissions never read as new edits
  const serverKey = JSON.stringify(initial);
  const [base, setBase] = useState(serverKey);
  const stale = serverKey !== base;
  const restart = () => { form.rebase(initial); setBase(serverKey); };
  if (stale && !form.dirty) restart();   // an untouched form follows the server (set during render, React's pattern for derived state)
  const changed = stale ? [] : data.roles.filter((r) => !r.fixed && JSON.stringify([...form.values[r.key]].sort()) !== JSON.stringify([...initial[r.key]].sort()));
  const toggle = (role, perm) => form.setValues((v) => ({ ...v, [role]: v[role].includes(perm) ? v[role].filter((p) => p !== perm) : [...v[role], perm] }));
  return (
    <SettingsCard title="What each admin role can do" description="A Zella Voice owner and a super admin are fixed. The restricted roles get only what is ticked. Checked on the server for every action. A change applies once the other Zella Voice owner approves it."
      footer={canEdit && (
        <div className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:px-6">
          <p className="tw:m-0 tw:min-w-0 tw:flex-1 tw:text-xs tw:text-muted-foreground">{changed.length ? "You have unsaved changes." : "Nothing changes until it is approved."}</p>
          <Button type="button" variant="ghost" className={TAP} disabled={!changed.length} onClick={() => form.setValues(initial)}>Reset</Button>
          <Button type="button" className={TAP} disabled={!changed.length} onClick={() => setAsking(true)}>Ask for approval</Button>
        </div>
      )}>
      {!canEdit && <p className="tw:m-0 tw:pb-3 tw:text-sm tw:text-muted-foreground">Only a Zella Voice owner can ask to change what a role can do.</p>}
      {asked && <Alert className="tw:mb-3"><AlertDescription role="status">{asked}</AlertDescription></Alert>}
      {stale && <Alert className="tw:mb-3"><AlertDescription>These permissions changed since you started editing. Discard your changes to see the current ones, then edit again.
        <Button type="button" variant="outline" size="sm" className={`${TAP} tw:mt-2`} onClick={restart}>Discard my changes</Button></AlertDescription></Alert>}
      <Table>
        <TableHeader><TableRow><TableHead>Permission</TableHead>{data.roles.map((r) => <TableHead key={r.key} className="tw:text-center">{r.label}<div className="tw:text-xs tw:font-normal tw:text-muted-foreground">{r.admins} admin{r.admins === 1 ? "" : "s"}</div></TableHead>)}</TableRow></TableHeader>
        <TableBody>
          {data.catalog.map(([perm, label]) => (
            <TableRow key={perm}><TableCell className="tw:whitespace-normal">{label}</TableCell>
              {data.roles.map((r) => (
                <TableCell key={r.key} className="tw:text-center">
                  <span className={`tw:inline-flex ${TAP} tw:items-center`}><Checkbox aria-label={`${r.label}: ${label}`} checked={form.values[r.key].includes(perm)} disabled={r.fixed || !canEdit} onCheckedChange={() => toggle(r.key, perm)} /></span>
                </TableCell>
              ))}</TableRow>
          ))}
          <TableRow><TableCell className="tw:whitespace-normal">Manage admins and roles</TableCell>{data.roles.map((r) => <TableCell key={r.key} className="tw:text-center"><Checkbox checked={r.key === "zella_owner"} disabled aria-label={`${r.label}: manage admins`} /></TableCell>)}</TableRow>
        </TableBody>
      </Table>
      {asking && (
        <GuardConfirm title="Ask to change role permissions" confirmLabel="Ask for approval" onClose={() => setAsking(false)}
          onConfirm={async ({ reason }) => {
            // the form changed under it (a role approved meanwhile) or has nothing left to ask: nothing is sent and the
            // unsent changes are kept until the person resolves it (review 6182355085)
            if (stale) throw Object.assign(new Error("These permissions changed since you started editing. Nothing was asked. Discard your changes to see the current ones, then edit again."), { handled: true });
            if (!changed.length) throw Object.assign(new Error("There are no changes left to ask for. Nothing was asked."), { handled: true });
            // one request per role; a role already asked for leaves the form, so trying again sends only the rest
            const done = [];
            for (const r of changed) {
              try { await call("roles_request", { role: r.key, permissions: form.values[r.key], reason }); }
              catch (e) {
                if (!done.length) throw e;
                form.setValues((v) => ({ ...v, ...Object.fromEntries(done.map((x) => [x.key, initial[x.key]])) }));
                reload();
                const rest = changed.filter((x) => !done.includes(x)).map((x) => x.label).join(", ");
                throw Object.assign(new Error(`Asked for ${done.map((x) => x.label).join(", ")}. ${e.message} ${failureNote(e)} Not asked yet: ${rest}. Try again to ask for ${rest} only.`), { handled: true });
              }
              done.push(r);
            }
            setAsked(`Asked for ${done.map((r) => r.label).join(", ")}. Nothing changes until the other Zella Voice owner approves it.`);
            form.rebase(initial);
            reload();
          }}>
          <p>Changes for {changed.map((r) => r.label).join(", ")}. The other Zella Voice owner approves them; you can&apos;t approve your own request.</p>
        </GuardConfirm>
      )}
    </SettingsCard>
  );
}

function SignInPolicy() {
  const state = useAsync(() => call("security_overview"), []);
  return (
    <SettingsCard title="Sign in policy" description="Session length, sign up, leaked password checks and failed sign in monitoring are set in Supabase, the database service, not here: Zella Voice can't see their state, so it isn't shown.">
      <SettingsField label="Passwords on Zella Voice pages"><Value>At least 8 characters, with upper and lower case letters and a number.</Value></SettingsField>
      <SettingsField label="Two step sign in"><Value>An authenticator app. Admins who turn it on must use it; the server checks.</Value></SettingsField>
      <Loaded state={state} rows={1}>{(s) => <SettingsField inline label="Admins without two step sign in"><Value>{s.adminsWithoutMfa} of {s.adminCount}</Value></SettingsField>}</Loaded>
      <SettingsField label="Sign in options"><Value>Email and password. Google, Microsoft, Apple and Okta work once switched on in Supabase.</Value></SettingsField>
      <SettingsField label="Account recovery"><Value>An email reset link, used once.</Value></SettingsField>
    </SettingsCard>
  );
}
