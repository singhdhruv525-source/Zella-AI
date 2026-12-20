// One business's page, Automations tab, in the kit's layout (owner-approved mock-ups KitBusinessTabs.jsx and
// KitBusinessSetupTabs.jsx): every automation with its status in a word, and (UI-09) Pause and Resume with a reason
// through zella_admin_automation_set_status (integrations.manage, audited as automation.paused or .resumed), "Set up"
// for ones not set up (the wizard's Automations step), and a link to the Automations page. Before live a strip says
// what the server's go live checks still want here and that nothing is sent yet.
import { useState } from "react";
import AutomationOverview from "../AutomationOverview";
import { navigate } from "../router";
import { rpc } from "../admin/adminOps";
import { Button } from "@/components/ui/button";
import { describeSettings } from "./shared";
import { Notice, Section, ToDo } from "./kit";
import { sectionTodo, wentLive } from "./sectionKit.js";
import { ActionConfirm } from "../ui/ConfirmPopup";

export default function AutomationsTab({ data, b, term, can, canManage, onOpenSetup, isCancelled, load, setupDone, checks }) {
  const [dialog, setDialog] = useState(null);
  const [notice, setNotice] = useState("");
  // BIZ-07: live = went live, not suspended, not cancelled. Resume only then (the Automations page still treats drafts as
  // live until its own rule changes).
  const live = b.onboarding_status === "active" && !b.suspended_at && !b.cancelled_at;
  const canPause = can?.("integrations.manage") && !isCancelled;
  const setUp = (data.automations ?? []).length;
  // turned on means active: a paused one isn't (the old count included it)
  const on = (data.automations ?? []).filter((a) => a.status === "active").length;
  // Set up opens the Automations step once setup is finished; before that, setup resumes in order (no skipping)
  const action = (row) => {
    if (!row) return canManage && !isCancelled && (setupDone || !b?.suspended_at) ? <Button type="button" variant="outline" size="sm" onClick={() => (setupDone ? onOpenSetup(b.id, "automations") : onOpenSetup(b.id))}>Set up</Button> : null;
    if (!canPause || !row.id) return null;
    if (row.status === "active") return <Button type="button" variant="outline" size="sm" onClick={() => setDialog({ row, to: "paused" })}>Pause</Button>;
    if (row.status === "paused" && live) return <Button type="button" variant="outline" size="sm" onClick={() => setDialog({ row, to: "active" })}>Resume</Button>;
    return null;
  };
  return (
    <div className="tw:flex tw:flex-col tw:gap-4">
      {!wentLive(b) && <ToDo todo={sectionTodo(checks, "automations")} />}
      {notice && <Notice tone="success">{notice}</Notice>}
      <Section title="Automations"
        description={live
          ? "What this business sends automatically. Messages go out only while texting and email are switched on for Zella Voice."
          : `What this business sends automatically. ${setUp} set up so far.`}
        action={<Button type="button" variant="outline" size="sm" onClick={() => navigate("/automations")}>Manage in Automations</Button>}>
        <AutomationOverview rows={data.automations} industryName={data.industryName} appointmentWord={String(term("appointment")).toLowerCase()}
          describeSettings={describeSettings} renderAction={action} />
        <p className="tw:m-0 tw:mt-4 tw:border-t tw:pt-4 tw:text-sm tw:text-muted-foreground">
          {on > 0 ? `${on} turned on. ` : ""}Pausing or resuming asks for a reason, kept in the activity log.
        </p>
      </Section>
      {dialog && (
        <ActionConfirm title={dialog.to === "paused" ? "Pause this automation?" : "Resume this automation?"}
          body={dialog.to === "paused" ? "It stops sending until it is resumed." : "It starts again for this live business."}
          button={dialog.to === "paused" ? "Pause" : "Resume"} danger={dialog.to === "paused"} reason={{ min: 3, max: 300 }}
          onRun={(reason) => rpc("zella_admin_automation_set_status", { p_id: dialog.row.id, p_status: dialog.to, p_reason: reason })}
          onDone={async () => { setNotice(dialog.to === "paused" ? "Automation paused." : "Automation resumed."); setDialog(null); await load(); }}
          onClose={() => setDialog(null)} />
      )}
    </div>
  );
}
