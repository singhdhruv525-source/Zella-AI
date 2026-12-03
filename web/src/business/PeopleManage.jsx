// People tab: seats on the plan (business_limits), inviting a staff member (member_invite) and changing a member's role
// (member_role_set, sent with the role the page showed so a stale page is refused). A role change is sensitive, so it
// is confirmed twice (SEC-18). docs/admin/MANAGE_BACKEND.md §2.
import { useState } from "react";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { Pill } from "../OwnerOverview";
import ActionDialog from "./ActionDialog";
import { Choices, ManageState, Outcome, StaleNote } from "./ManageParts";
import { shows, useManageRead } from "./useManageRead";
import { INVITE_ROLES, ROLE_HELP, changeWords, inviteAnswer, inviteOutcome, lastActiveOwner, limitLine, roleAnswer, roleChoices, roleWord } from "./manage";
import { Card } from "./shared";

const emailOk = (v) => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v.trim());

export function RoleDialog({ member, members, businessId, platformRole, onClose, onDone, onStale }) {
  const [role, setRole] = useState("");
  const [confirmed, setConfirmed] = useState(false);
  const choices = roleChoices(member.role, platformRole);
  const last = lastActiveOwner(members, member);
  const who = member.name || member.email || "This member";
  const pick = (r) => { setRole(r); setConfirmed(false); };
  return (
    <ActionDialog title={`Change ${who}'s role?`} button="Change role"
      body={`Now: ${roleWord(member.role)}. Choose the new role, then confirm it.`}
      reason={{ min: 5, max: 300, label: "The business's request" }} ready={Boolean(role) && confirmed}
      sayError={(err) => { if (err?.code === "STALE") onStale?.(); return changeWords(err); }}
      // success only from the server's own answer for this member and this role; anything else stays in the dialog
      onRun={async (reason) => roleAnswer(await callOwnerFunction("member_role_set", { businessId, userId: member.user_id, role, expectedRole: member.role, reason }),
        { userId: member.user_id, role, expected: member.role })}
      onDone={(r) => onDone({ tone: "ok", text: `${who}'s role changed from ${roleWord(r.before)} to ${roleWord(r.role)}.` })}
      onClose={onClose}>
      {last && <p className="ic-warning">This is the business's only active owner. A business must keep one, so make someone else owner first.</p>}
      {platformRole !== "zella_owner" && <p className="op-muted bd-hint">Only a Zella Voice owner can make or remove an owner.</p>}
      <Choices label="New role" name={`role-${member.user_id}`} value={role} onChange={pick}
        options={choices.map((r) => ({ value: r, label: roleWord(r), help: ROLE_HELP[r] }))} />
      {role && (
        <label className="bd-check">
          <input type="checkbox" checked={confirmed} onChange={(e) => setConfirmed(e.target.checked)} />
          <span>I checked this with the business: change {who} from {roleWord(member.role)} to {roleWord(role)}.</span>
        </label>
      )}
    </ActionDialog>
  );
}

function InviteDialog({ businessId, onClose, onDone }) {
  const [f, setF] = useState({ email: "", name: "", role: "staff" });
  return (
    <ActionDialog title="Invite a staff member" button="Send invitation"
      body="They get an email with a link that works only for this address and expires in 14 days. Owners are invited with the owner invitation instead."
      reason={{ min: 5, max: 300, label: "The business's request" }} ready={emailOk(f.email)} sayError={changeWords}
      onRun={async (reason) => inviteAnswer(await callOwnerFunction("member_invite", { businessId, email: f.email.trim(), name: f.name.trim() || undefined, role: f.role, reason }))}
      onDone={(r) => onDone(inviteOutcome(r))} onClose={onClose}>
      <div className="bd-form">
        <label className="owner-field"><span>Email</span>
          <input type="email" value={f.email} onChange={(e) => setF({ ...f, email: e.target.value })} maxLength={254} autoComplete="off" /></label>
        <label className="owner-field"><span>Name (optional)</span>
          <input value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} maxLength={120} autoComplete="off" /></label>
        <Choices label="Role" name="invite-role" value={f.role} onChange={(role) => setF({ ...f, role })}
          options={INVITE_ROLES.map((r) => ({ value: r, label: roleWord(r), help: ROLE_HELP[r] }))} />
      </div>
    </ActionDialog>
  );
}

// Seats and the invite button. canManage: businesses.manage (the server checks it again).
export function SeatsCard({ businessId, canManage, onChanged }) {
  const read = useManageRead("business_limits", businessId);
  const [dialog, setDialog] = useState(false);
  const [outcome, setOutcome] = useState(null);
  const line = shows(read) ? limitLine(read.data?.seats, "seat") : null;
  return (
    <Card title="Team seats" description="Active members and open invitations count toward the plan's seats. Owners are invited separately."
      action={canManage && <button type="button" className="owner-primary-button op-small bd-act" onClick={() => { setOutcome(null); setDialog(true); }}>Invite a staff member</button>}>
      <Outcome outcome={outcome} />
      <ManageState read={read} what="Team seats" />
      {shows(read) && (
        <>
          <StaleNote read={read} />
          {line ? (
            <div className="bd-limit">
              <strong>{line.text}</strong>
              {line.limit && <span className="op-muted">{line.limit}</span>}
              {line.state && <Pill tone="warning">{line.state}</Pill>}
              {line.notes.map((n) => <span key={n} className="bd-limit-note">{n}</span>)}
            </div>
          ) : <div className="op-empty">The plan's seat count isn't in this answer. Refresh the page to try again.</div>}
        </>
      )}
      {dialog && (
        <InviteDialog businessId={businessId} onClose={() => setDialog(false)}
          onDone={async (o) => { setDialog(false); setOutcome(o); read.reload(); await onChanged?.(); }} />
      )}
    </Card>
  );
}
