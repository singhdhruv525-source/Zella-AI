// Receptionists (design 2.7, 3.3; owner decisions AP2, AP11, AA4): the platform receptionist with its settings and
// the platform AI changes as steps (evaluation, owner or partner, one pilot, 5% for 48 hours, approved again, every
// business), then every business's receptionist with its status from the server's one definition of live and
// answering. Reads ai_models (zella_ai_model_overview), ai_rollouts, agents_list and zella_admin_routing_get. The
// evaluation runner isn't built, so the server refuses every approval; this says so instead of drawing a fake grid.
import { useState } from "react";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { can, rpc } from "../adminOps.jsx";
import GuardDialog from "../GuardDialog";
import AgentDeliveries from "../../AgentDeliveries";
import BusinessPicker from "../../settings/panels/BusinessPicker";
import { settingLabel } from "../../copy/settingLabels.js";
import { formatPhone } from "../voiceView.js";
import { RECEPTIONIST_FILTERS, openRollouts, receptionistChips, receptionistStatus, rolloutApproval, rolloutCanCancel, rolloutSteps } from "../aiPhone.js";
import { listOrNull } from "../../copy/secondPerson.js";
import { useRead, useRegister } from "./useRead";
import { Chips, KV, NotBuilt, ReadState, Skel, St, Steps } from "./parts";

const PAGE = 25;
const STATUS_WORD = { proposed: "Waiting for the evaluation and approval", approved_for_pilot: "Approved, choose one pilot business", pilot: "In its pilot", canary: "On 5% for 48 h",
  held: "Held after a regression", awaiting_owner: "Waiting for approval again", approved_all: "Approved for every business", done: "On for every business", rejected: "Rejected", cancelled: "Canceled" };

export default function ReceptionistsView({ ctx }) {
  const models = useRead(() => callOwnerFunction("ai_models"), []);
  const rollouts = useRead(() => callOwnerFunction("ai_rollouts"), []);
  const agents = useRead(() => callOwnerFunction("agents_list"), []);
  useRegister(ctx.register, models.reload);
  useRegister(ctx.register, rollouts.reload);
  useRegister(ctx.register, agents.reload);
  const [chip, setChip] = useState("all");
  const [q, setQ] = useState("");
  const [offset, setOffset] = useState(0);
  const [picked, setPicked] = useState(null);
  const [dialog, setDialog] = useState(null);
  const done = (t) => { ctx.say(t); rollouts.reload(); ctx.refreshToday(); };
  const list = agents.data?.agents ?? [];
  const available = agents.data?.connectionsAvailable !== false;
  const query = q.trim().toLowerCase();
  const shown = list.filter(RECEPTIONIST_FILTERS[chip]).filter((a) => !query || `${a.businessName} ${a.industry} ${a.name}`.toLowerCase().includes(query));
  const page = shown.slice(offset, offset + PAGE);
  const agent = list.find((a) => a.agentId === picked) ?? null;
  const live = list.filter((a) => a.live).length;

  return (
    <>
      <div className="ap-vhead">
        <div><h1 tabIndex={-1}>Receptionists</h1><p>{agents.data ? `${list.length.toLocaleString("en-US")} receptionists, ${live.toLocaleString("en-US")} live.` : "Every business's AI receptionist and the platform receptionist."}</p></div>
        {rollouts.data?.can_propose && <button type="button" className="ap-btn" onClick={() => setDialog({ kind: "propose" })}>Propose a change</button>}
      </div>
      <div className="ap-tint ap-nova" data-platform>
        <ReadState r={models} what="the platform receptionist" skeleton={<Skel h={90} label="Loading the platform receptionist" />}>
          {(m) => (
            <>
              <h3>Platform receptionist</h3>
              {/* a settings list the server didn't send is unavailable, never an empty row (UX-1) */}
              {listOrNull(m, "settings") ? <div className="ap-acts">{m.settings.filter((s) => /^voice_llm_/.test(s.key)).map((s) => (
                <span key={s.key}>{settingLabel(s.key)}: <b>{s.value == null ? "Not set" : String(s.value)}</b></span>
              ))}</div> : <span data-state="error"><St tone="red">Unavailable</St> The model settings couldn&apos;t be read. <button type="button" className="ap-link" onClick={models.reload}>Try again</button></span>}
              <span className="ap-muted">Values come from settings; nothing here is typed in.</span>
            </>
          )}
        </ReadState>
        <ReadState r={rollouts} what="platform AI changes">
          {(d) => {
            const open = openRollouts(d);
            return (
              <>
                {!d.evaluation_runner && <span><St tone="grey">Not built yet</St> No evaluation runner yet, so nothing can pass and no change can be approved.</span>}
                {!open && <span data-state="error"><St tone="red">Unavailable</St> The platform AI changes couldn&apos;t be read, so none are shown. <button type="button" className="ap-link" onClick={rollouts.reload}>Try again</button></span>}
                {(open ?? []).map((r) => <Rollout key={r.id} r={r} runner={d.evaluation_runner} onAct={setDialog} who={{ approver: Boolean(ctx.viewer), email: ctx.me?.email ?? "" }} />)}
                {open && !open.length && <span className="ap-muted">No platform AI change is open.</span>}
              </>
            );
          }}
        </ReadState>
      </div>
      <ReadState r={agents} what="receptionists" skeleton={<Skel h={400} label="Loading receptionists" />}>
        {() => (
          <>
            <Chips label="Show receptionists" items={receptionistChips(list).filter((c) => available || c.key === "all" || c.key === "missing")} value={chip}
              onChange={(k) => { setChip(k); setOffset(0); setPicked(null); }} />
            {!available && <p className="ap-muted">Live and answering can&apos;t be checked right now, so those filters are hidden rather than guessed.</p>}
            <div className={`ap-ld ap-nova${agent ? " open" : ""}`}>
              <div className="ap-lcol">
                <label className="ap-inp"><span className="ap-sr">Search receptionists</span>
                  <input type="search" value={q} onChange={(e) => { setQ(e.target.value); setOffset(0); }} placeholder="Business, industry or receptionist" maxLength={60} /></label>
                {page.length ? (
                  <div role="list">
                    {page.map((a) => {
                      const s = receptionistStatus(a, available);
                      return (
                        <button key={a.agentId} type="button" role="listitem" className="ap-lrow" aria-current={a.agentId === picked ? "true" : undefined} onClick={() => setPicked(a.agentId)}>
                          <St tone={s.tone}>{s.word}</St><span className="r">{a.aiCallsLast30Days} AI calls, 30 days</span>
                          <b>{a.businessName}</b>
                          <small>{a.industry}. {a.checks?.knowledge ? "Has knowledge." : "Missing knowledge."}</small>
                        </button>
                      );
                    })}
                  </div>
                ) : <div className="ap-nb" data-state="empty"><b>{list.length ? "No receptionists match." : "No receptionists yet."}</b><span className="ap-muted">{list.length ? "Try another search or filter." : "Each business gets one when it is set up."}</span></div>}
                <div className="ap-lfoot">
                  <span>Showing {shown.length ? offset + 1 : 0} to {Math.min(offset + PAGE, shown.length)} of {shown.length.toLocaleString("en-US")}</span>
                  <span className="ap-acts">
                    <button type="button" className="ap-link" disabled={offset === 0} onClick={() => setOffset(offset - PAGE)}>Previous</button>
                    <button type="button" className="ap-link" disabled={offset + PAGE >= shown.length} onClick={() => setOffset(offset + PAGE)}>Next</button>
                  </span>
                </div>
              </div>
              {agent ? <AgentPanel a={agent} available={available} ctx={ctx} asOf={agents.okAt} onBack={() => setPicked(null)} /> : (
                <div className="ap-panel"><div className="ap-pbody"><p className="ap-muted">Choose a receptionist to see its setup, its calls and who callers are put through to.</p></div></div>
              )}
            </div>
          </>
        )}
      </ReadState>
      {dialog && <RolloutDialog dialog={dialog} models={models.data} onClose={() => setDialog(null)} done={done} />}
    </>
  );
}

function Rollout({ r, runner, onAct, who }) {
  const ap = rolloutApproval(r, runner);
  return (
    <div className="ap-card" data-rollout={r.id}>
      <div className="ap-sect"><h3>{settingLabel(r.key)}: {r.value}</h3><span className="ap-tag">{STATUS_WORD[r.status] ?? "Unknown"}</span></div>
      <p className="ap-muted">Proposed by {r.proposed_by_email ?? "a former admin"} on {new Date(r.created_at).toLocaleDateString("en-US", { month: "short", day: "numeric" })}: {r.reason}</p>
      <Steps steps={rolloutSteps(r)} label="Rollout steps" />
      <p className="ap-muted">Evaluation: {r.evaluation ? `${r.evaluation.passed ? "passed" : "failed"}, ${r.evaluation.failed} of ${r.evaluation.cases} cases failed` : "none recorded"}. The 5% step holds by itself on a regression. Going back needs the evaluation again.</p>
      {r.pilot_business_name && <p className="ap-muted">Pilot: {r.pilot_business_name}.</p>}
      {r.hold_reason && <p className="ap-muted"><St tone="red">Held</St> {r.hold_reason}</p>}
      <div className="ap-acts">
        {ap.show && <button type="button" className="ap-btn" disabled={!ap.enabled} aria-disabled={!ap.enabled} onClick={() => onAct({ kind: "approve", r })}>Approve</button>}
        {r.can_approve && <button type="button" className="ap-btn ghost" onClick={() => onAct({ kind: "reject", r })}>Reject</button>}
        {r.can_choose_pilot && <button type="button" className="ap-btn ghost" onClick={() => onAct({ kind: "pilot", r })}>Choose the pilot business</button>}
        {r.can_widen && <button type="button" className="ap-btn ghost" onClick={() => onAct({ kind: "widen", r })}>Move to 5% for 48 h</button>}
        {rolloutCanCancel(r, who) && <button type="button" className="ap-btn ghost" onClick={() => onAct({ kind: "cancel", r })}>Cancel</button>}
      </div>
      {ap.why && <p className="ap-muted">{ap.why}</p>}
    </div>
  );
}

function RolloutDialog({ dialog, models, onClose, done }) {
  const settings = (models?.settings ?? []).filter((s) => (s.choices ?? []).length);
  const [key, setKey] = useState(settings[0]?.key ?? "");
  const [value, setValue] = useState("");
  const [biz, setBiz] = useState("");
  const choices = settings.find((s) => s.key === key)?.choices ?? [];
  if (dialog.kind === "propose") {
    return (
      <GuardDialog icon="science" title="Propose a platform AI change" confirmLabel="Propose" onClose={onClose}
        onConfirm={async ({ reason }) => {
          if (!key || !value) throw new Error("Choose a setting and a value from the allowed list.");
          await callOwnerFunction("ai_rollout_propose", { key, value, reason });
          done("Proposed. It needs a passing evaluation, then the owner or the partner, before it reaches one pilot business.");
        }}>
        <p>Only values on the owner&apos;s allowed list. A business picking from the approved list doesn&apos;t need this.</p>
        {settings.length ? (
          <div className="ap-dlg-fields">
            <label className="owner-field"><span>Setting</span><select value={key} onChange={(e) => { setKey(e.target.value); setValue(""); }}>{settings.map((s) => <option key={s.key} value={s.key}>{settingLabel(s.key)}</option>)}</select></label>
            <label className="owner-field"><span>New value</span><select value={value} onChange={(e) => setValue(e.target.value)}><option value="">Choose…</option>{choices.map((c) => <option key={c.value} value={c.value}>{c.value}</option>)}</select></label>
          </div>
        ) : <p className="ap-muted">The allowed list is empty, so there is nothing to propose yet.</p>}
      </GuardDialog>
    );
  }
  const r = dialog.r;
  const what = `${settingLabel(r.key)}: ${r.value}`;
  if (dialog.kind === "pilot") {
    return (
      <GuardDialog icon="flag" title={`Choose one pilot business for ${what}`} reasonRequired={false} confirmLabel="Start the pilot" onClose={onClose}
        onConfirm={async () => { if (!biz) throw new Error("Choose a business."); await callOwnerFunction("ai_rollout_pilot", { id: r.id, businessId: biz }); done("The pilot is recorded for that business."); }}>
        <p>A live business outside regulated industries. The server refuses any other.</p>
        <div className="ap-dlg-fields"><BusinessPicker value={biz} onChange={setBiz} /></div>
      </GuardDialog>
    );
  }
  const act = { approve: ["ai_rollout_approve", "Approve", "Approved."], reject: ["ai_rollout_reject", "Reject", "Rejected. Nothing changed."],
    widen: ["ai_rollout_widen", "Move to 5%", "Moved to 5% of live businesses outside regulated industries for 48 hours."], cancel: ["ai_rollout_cancel", "Cancel the change", "Canceled. Nothing more rolls out."] }[dialog.kind];
  return (
    <GuardDialog tone={dialog.kind === "reject" || dialog.kind === "cancel" ? "danger" : ""} title={`${act[1]}: ${what}`} reasonRequired={dialog.kind !== "widen"} confirmLabel={act[1]} onClose={onClose}
      onConfirm={async ({ reason }) => { await callOwnerFunction(act[0], { id: r.id, reason }); done(act[2]); }}>
      <p>Proposed by {r.proposed_by_email}: {r.reason}</p>
    </GuardDialog>
  );
}

function AgentPanel({ a, available, ctx, asOf, onBack }) {
  const s = receptionistStatus(a, available);
  const routing = useRead(() => rpc("zella_admin_routing_get", { p_business_id: a.businessId }), [a.businessId]);
  const [edit, setEdit] = useState(null);
  const [served, setServed] = useState(false);
  const d = a.delivery;
  return (
    <div className="ap-panel" aria-label={`Receptionist for ${a.businessName}`}>
      <div className="ap-phead">
        <button type="button" className="ap-link ap-back" onClick={onBack}>Back to receptionists</button>
        <span>AI receptionist</span><h3>{a.businessName}</h3><St tone={s.tone}>{s.word}</St>
      </div>
      <div className="ap-pbody">
        <KV rows={[
          ["Industry", a.industry],
          ["Setup", `${a.ready} of 5 checks done`],
          ["Knowledge", `${a.services} services, ${a.faqs} answers`],
          ["AI calls, 30 days", a.aiCallsLast30Days.toLocaleString("en-US")],
          ["Last call", a.lastCallAt ? new Date(a.lastCallAt).toLocaleString("en-US", { month: "short", day: "numeric", hour: "numeric", minute: "2-digit" }) : "Never"],
          d && ["Calls served, 7 days", `${d.served7d ?? 0}, ${d.notReady7d ?? 0} not ready`],
          d && ["Version in use", d.servedVersion != null ? `Version ${d.servedVersion}${d.publishedVersion != null && d.publishedVersion !== d.servedVersion ? `, version ${d.publishedVersion} published` : ""}` : "Not recorded"],
        ]} />
        <h4 className="ap-h4">Transfers go to</h4>
        <ReadState r={routing} what="call routing">
          {(rt) => (
            <>
              <p>{rt.transfer_enabled === false ? "Transfers are off. Callers leave a message." : rt.transfer_number ? `${formatPhone(rt.transfer_number)}${rt.transfer_open_hours_only ? ", during opening hours" : ""}.` : "No transfer number. Callers leave a message."}
                {rt.fallback_number ? ` Fallback ${formatPhone(rt.fallback_number)}.` : ""}</p>
              <p className="ap-muted">Only numbers the business authorized. A Zella Voice number or the business&apos;s own forwarded number is refused.</p>
              {can(ctx.me, "telephony.manage") && rt.has_agent && <div><button type="button" className="ap-btn ghost" onClick={() => setEdit(rt)}>Edit transfers</button></div>}
            </>
          )}
        </ReadState>
        <NotBuilt title="Answer rate, safety lines and failed transfers per receptionist">These have no server read for one receptionist yet.</NotBuilt>
        <div className="ap-acts">
          <button type="button" className="ap-btn ghost" onClick={() => setServed(true)}>Calls served</button>
          {ctx.onOpenBusiness && <button type="button" className="ap-link" onClick={() => ctx.onOpenBusiness(a.businessId)}>Open business ›</button>}
        </div>
      </div>
      {served && <AgentDeliveries agent={a} asOf={asOf} onClose={() => setServed(false)} />}
      {edit && <RoutingDialog rt={edit} businessId={a.businessId} onClose={() => setEdit(null)} done={(t) => { ctx.say(t); routing.reload(); }} />}
    </div>
  );
}

function RoutingDialog({ rt, businessId, onClose, done }) {
  const [f, setF] = useState({ transfer_enabled: rt.transfer_enabled !== false, transfer_number: rt.transfer_number ?? "", fallback_number: rt.fallback_number ?? "",
    transfer_route: rt.transfer_route ?? "primary", transfer_open_hours_only: rt.transfer_open_hours_only !== false });
  const set = (k, v) => setF({ ...f, [k]: v });
  return (
    <GuardDialog icon="phone_forwarded" title="Edit transfers" confirmLabel="Save" onClose={onClose}
      onConfirm={async ({ reason }) => { await rpc("zella_admin_routing_save", { p_business_id: businessId, p_rules: f, p_reason: reason }); done("Transfers saved."); }}>
      <div className="ap-dlg-fields">
        <label className="owner-field"><span><input type="checkbox" checked={f.transfer_enabled} onChange={(e) => set("transfer_enabled", e.target.checked)} /> Put callers through to a person</span></label>
        <label className="owner-field"><span>Transfer number</span><input value={f.transfer_number} onChange={(e) => set("transfer_number", e.target.value)} placeholder="+15555550100" /></label>
        <label className="owner-field"><span>Fallback number</span><input value={f.fallback_number} onChange={(e) => set("fallback_number", e.target.value)} placeholder="+15555550101" /></label>
        <label className="owner-field"><span>Send transfers to</span><select value={f.transfer_route} onChange={(e) => set("transfer_route", e.target.value)}><option value="primary">The transfer number</option><option value="fallback">The fallback number</option></select></label>
        <label className="owner-field"><span><input type="checkbox" checked={f.transfer_open_hours_only} onChange={(e) => set("transfer_open_hours_only", e.target.checked)} /> Only during opening hours</span></label>
      </div>
    </GuardDialog>
  );
}
