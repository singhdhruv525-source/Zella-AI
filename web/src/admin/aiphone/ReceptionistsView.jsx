// Receptionists (design 2.7, 3.3; owner decisions AP2, AP11, AA4): the platform receptionist with its settings and
// the platform AI changes as steps (evaluation, owner or partner, one pilot, 5% for 48 hours, approved again, every
// business), then every business's receptionist with its status from the server's one definition of live and
// answering. Reads ai_models (zella_ai_model_overview), ai_rollouts, agents_list and zella_admin_routing_get. The
// evaluation runner isn't built, so the server refuses every approval; this says so instead of drawing a fake grid.
import { useState } from "react";
import { callOwnerFunction } from "../../CreateBusinessWizard";
import { can, rpc } from "../adminOps.jsx";
import AgentDeliveries from "../../AgentDeliveries";
import BusinessPicker from "../../settings/panels/BusinessPicker";
import { settingLabel } from "../../copy/settingLabels.js";
import { formatPhone } from "../voiceView.js";
import { RECEPTIONIST_FILTERS, openRollouts, receptionistChips, receptionistStatus, rolloutApproval, rolloutCanCancel, rolloutSteps } from "../aiPhone.js";
import { listOrNull } from "../../copy/secondPerson.js";
import { routingEmptyWords } from "../honestNumbers.js";
import { useRead, useRegister } from "./useRead";
import { Chips, ReadState, Skel, St, Steps } from "./parts";
import { GuardConfirm } from "../../ui/ConfirmPopup";
import { Popup } from "../../ui/Popup";
import { Alert, Box, Fill, IconRow, IconRows, Mini, Minis, Tag } from "../../ui/PopupParts";
import { isDirty, tagTone } from "../../ui/popupLogic.js";
import { viewerZone } from "../../lib/time";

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
              {agent && <AgentPanel a={agent} available={available} ctx={ctx} asOf={agents.okAt} onBack={() => setPicked(null)} />}
            </div>
          </>
        )}
      </ReadState>
      <MissingRouting ctx={ctx} />
      {dialog && <RolloutDialog dialog={dialog} models={models.data} onClose={() => setDialog(null)} done={done} />}
    </>
  );
}

// Missing routing (moved here from Voice & numbers with PR #175, owner decision 4 Dec 2026): businesses with an AI
// receptionist and no number to put callers through to, or no fallback number, from zella_admin_routing_missing. With
// nothing missing it says how many receptionists were checked (routingEmptyWords), so none is never "every" (NN-11).
function MissingRouting({ ctx }) {
  const [offset, setOffset] = useState(0);
  const list = useRead(() => rpc("zella_admin_routing_missing", { p_limit: PAGE, p_offset: offset }), [offset]);
  useRegister(ctx.register, list.reload);
  return (
    <section aria-label="Missing routing" data-missing-routing={list.data?.total ?? ""}>
      <div className="ap-sect"><h3>Missing routing</h3><span className="ap-muted">Businesses with an AI receptionist and no number to put callers through to, or no fallback number. Canceled businesses aren&apos;t listed.</span></div>
      <ReadState r={list} what="missing routing">
        {(d) => {
          const total = Number(d?.total);
          const rows = Array.isArray(d?.rows) ? d.rows : null;
          if (!rows || !Number.isFinite(total)) return <div className="ap-nb" data-state="error"><St tone="red">Unavailable</St><span className="ap-muted">Couldn&apos;t read Missing routing.</span></div>;
          if (!rows.length) return <div className="ap-nb" data-state="empty"><span className="ap-muted">{total > 0 ? "Nothing on this page. Go back a page to see the businesses still missing a number." : routingEmptyWords(d)}</span></div>;
          return (
            <>
              <div role="list">
                {rows.map((r) => (
                  <div key={r.business_id} role="listitem" className="ap-lrow">
                    <St tone="amb">{[r.missing_transfer && "Transfer number", r.missing_fallback && "Fallback number"].filter(Boolean).join(" and ")} missing</St>
                    <span className="r">{r.suspended ? "Suspended" : "Open"}</span>
                    <b>{r.name}</b>
                  </div>
                ))}
              </div>
              <div className="ap-lfoot">
                <span>Showing {offset + 1} to {Math.min(offset + rows.length, total)} of {total.toLocaleString("en-US")}</span>
                <span className="ap-acts">
                  <button type="button" className="ap-link" disabled={offset === 0} onClick={() => setOffset(Math.max(0, offset - PAGE))}>Previous</button>
                  <button type="button" className="ap-link" disabled={offset + PAGE >= total} onClick={() => setOffset(offset + PAGE)}>Next</button>
                </span>
              </div>
            </>
          );
        }}
      </ReadState>
    </section>
  );
}

function Rollout({ r, runner, onAct, who }) {
  const ap = rolloutApproval(r, runner);
  return (
    <div className="ap-card" data-rollout={r.id}>
      <div className="ap-sect"><h3>{settingLabel(r.key)}: {r.value}</h3><span className="ap-tag">{STATUS_WORD[r.status] ?? "Unknown"}</span></div>
      <p className="ap-muted">Proposed by {r.proposed_by_email ?? "a former admin"} on {new Date(r.created_at).toLocaleDateString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric" })}: {r.reason}</p>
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
  const [start] = useState(() => ({ key: settings[0]?.key ?? "", value: "", biz: "" }));
  const choices = settings.find((s) => s.key === key)?.choices ?? [];
  if (dialog.kind === "propose") {
    return (
      <GuardConfirm tint="nova" icon="science" title="Propose a platform AI change" confirmLabel="Propose" onClose={onClose} dirty={isDirty(start, { key, value, biz })}
        what={[["checklist", "Only values on the owner's allowed list"], ["storefront", "A business picking from the approved list doesn't need this"]]}
        onConfirm={async ({ reason }) => {
          if (!key || !value) throw new Error("Choose a setting and a value from the allowed list.");
          await callOwnerFunction("ai_rollout_propose", { key, value, reason });
          done("Proposed. It needs a passing evaluation, then either Zella Voice owner, before it reaches one pilot business.");
        }}>
        {settings.length ? (
          <div className="ap-dlg-fields">
            <label className="owner-field"><span>Setting</span><select value={key} onChange={(e) => { setKey(e.target.value); setValue(""); }}>{settings.map((s) => <option key={s.key} value={s.key}>{settingLabel(s.key)}</option>)}</select></label>
            <label className="owner-field"><span>New value</span><select value={value} onChange={(e) => setValue(e.target.value)}><option value="">Choose…</option>{choices.map((c) => <option key={c.value} value={c.value}>{c.value}</option>)}</select></label>
          </div>
        ) : <p className="ap-muted">The allowed list is empty, so there is nothing to propose yet.</p>}
      </GuardConfirm>
    );
  }
  const r = dialog.r;
  const what = `${settingLabel(r.key)}: ${r.value}`;
  if (dialog.kind === "pilot") {
    return (
      <GuardConfirm tint="nova" icon="flag" title={`Choose one pilot business for ${what}`} dirty={isDirty(start, { key, value, biz })}
        what={[["storefront", "A live business outside regulated industries"], ["gpp_bad", "The server refuses any other"]]} reasonRequired={false} confirmLabel="Start the pilot" onClose={onClose}
        onConfirm={async () => { if (!biz) throw new Error("Choose a business."); await callOwnerFunction("ai_rollout_pilot", { id: r.id, businessId: biz }); done("The pilot is recorded for that business."); }}>
        <div className="ap-dlg-fields"><BusinessPicker value={biz} onChange={setBiz} /></div>
      </GuardConfirm>
    );
  }
  const act = { approve: ["ai_rollout_approve", "Approve", "Approved."], reject: ["ai_rollout_reject", "Reject", "Rejected. Nothing changed."],
    widen: ["ai_rollout_widen", "Move to 5%", "Moved to 5% of live businesses outside regulated industries for 48 hours."], cancel: ["ai_rollout_cancel", "Cancel the change", "Canceled. Nothing more rolls out."] }[dialog.kind];
  return (
    <GuardConfirm tint="nova" icon="science" tone={dialog.kind === "reject" || dialog.kind === "cancel" ? "danger" : ""} title={`${act[1]}: ${what}`} reasonRequired={dialog.kind !== "widen"} confirmLabel={act[1]} onClose={onClose}
      onConfirm={async ({ reason }) => { await callOwnerFunction(act[0], { id: r.id, reason }); done(act[2]); }}>
      <IconRows>
        <IconRow icon="person" label="Proposed by" value={r.proposed_by_email ?? "A former admin"} />
        <IconRow icon="chat" label="Why" value={r.reason} />
      </IconRows>
    </GuardConfirm>
  );
}

// One receptionist in a side panel (the pop-up system, owner decision MA3): its setup as mini cards, its facts as icon
// rows, who callers are put through to, and the calls it served.
function AgentPanel({ a, available, ctx, asOf, onBack }) {
  const s = receptionistStatus(a, available);
  const routing = useRead(() => rpc("zella_admin_routing_get", { p_business_id: a.businessId }), [a.businessId]);
  const [edit, setEdit] = useState(null);
  const [served, setServed] = useState(false);
  const d = a.delivery;
  return (
    <Popup size="narrow" tint="nova" icon="support_agent" title={a.businessName} label={`Receptionist for ${a.businessName}`} onClose={onBack}
      eyebrow={<span>AI and phone, Receptionists</span>}
      sub={<><Tag tone={tagTone(s.tone)}>{s.word}</Tag><span>{a.industry}</span></>}
      footer={<>
        <button type="button" className="zp-btn ghost" onClick={() => setServed(true)}>Calls served</button>
        <span className="zp-sp" />
        {ctx.onOpenBusiness ? <button type="button" className="zp-btn" onClick={() => ctx.onOpenBusiness(a.businessId)}>Open business</button>
          : <button type="button" className="zp-btn ghost" onClick={onBack}>Back to receptionists</button>}
      </>}>
      <Minis>
        <Mini tint="nova" label="AI calls, 30 days" value={a.aiCallsLast30Days.toLocaleString("en-US")} />
        <Mini label="Setup" value={`${a.ready} of 5`} note="Checks done" />
        <Mini tint="cust" label="Knowledge" value={a.faqs.toLocaleString("en-US")} note={`Answers, ${a.services} services`} />
      </Minis>
      <Fill label="Setup checks" value={`${a.ready} of 5 done`} part={a.ready / 5} />
      <IconRows>
        <IconRow icon="event" label="Last call" value={a.lastCallAt ? new Date(a.lastCallAt).toLocaleString("en-US", { timeZone: viewerZone(), month: "short", day: "numeric", hour: "numeric", minute: "2-digit" }) : "Never"} />
        {d && <IconRow icon="call" label="Calls served, 7 days" value={`${d.served7d ?? 0}, ${d.notReady7d ?? 0} not ready`} />}
        {d && <IconRow icon="sell" label="Version in use" value={d.servedVersion != null ? `Version ${d.servedVersion}` : "Not recorded"}
          right={d.servedVersion != null && d.publishedVersion != null && d.publishedVersion !== d.servedVersion ? <Tag tone="w">{`Version ${d.publishedVersion} published`}</Tag> : null} />}
      </IconRows>
      <Box title="Transfers go to">
        <ReadState r={routing} what="call routing">
          {(rt) => (
            <>
              <IconRows>
                <IconRow icon="phone_forwarded" label="Transfer number" value={rt.transfer_enabled === false ? "Transfers are off. Callers leave a message." : rt.transfer_number ? formatPhone(rt.transfer_number) : "None. Callers leave a message."}
                  right={rt.transfer_enabled === false ? <Tag>Off</Tag> : rt.transfer_number && rt.transfer_open_hours_only ? <Tag tone="plain">Opening hours</Tag> : null} />
                {rt.fallback_number && <IconRow icon="call_split" label="Fallback" value={formatPhone(rt.fallback_number)} />}
              </IconRows>
              <p className="zp-muted">Only numbers the business authorized. A Zella Voice number or the business&apos;s own forwarded number is refused.</p>
              {can(ctx.me, "telephony.manage") && rt.has_agent && <div><button type="button" className="zp-btn ghost sm" onClick={() => setEdit(rt)}>Edit transfers</button></div>}
            </>
          )}
        </ReadState>
      </Box>
      <Alert tone="n" title="Answer rate, safety lines and failed transfers per receptionist">These have no server read for one receptionist yet. <Tag>Not built yet</Tag></Alert>
      {served && <AgentDeliveries agent={a} asOf={asOf} onClose={() => setServed(false)} />}
      {edit && <RoutingDialog rt={edit} businessId={a.businessId} onClose={() => setEdit(null)} done={(t) => { ctx.say(t); routing.reload(); }} />}
    </Popup>
  );
}

// the transfer form as it opens, from the saved routing
const routingForm = (rt) => ({ transfer_enabled: rt.transfer_enabled !== false, transfer_number: rt.transfer_number ?? "", fallback_number: rt.fallback_number ?? "",
  transfer_route: rt.transfer_route ?? "primary", transfer_open_hours_only: rt.transfer_open_hours_only !== false });

export function RoutingDialog({ rt, businessId, onClose, done }) {   // exported for web/tests/render (one-outcome render test)
  const [start] = useState(() => routingForm(rt));
  const [f, setF] = useState(start);
  const set = (k, v) => setF({ ...f, [k]: v });
  return (
    <GuardConfirm tint="nova" icon="phone_forwarded" title="Edit transfers" confirmLabel="Save" onClose={onClose} dirty={isDirty(start, f)}
      onConfirm={async ({ reason }) => { await rpc("zella_admin_routing_save", { p_business_id: businessId, p_rules: f, p_reason: reason }); done("Transfers saved."); }}>
      <div className="ap-dlg-fields">
        <label className="owner-field"><span><input type="checkbox" checked={f.transfer_enabled} onChange={(e) => set("transfer_enabled", e.target.checked)} /> Put callers through to a person</span></label>
        <label className="owner-field"><span>Transfer number</span><input value={f.transfer_number} onChange={(e) => set("transfer_number", e.target.value)} placeholder="+15555550100" /></label>
        <label className="owner-field"><span>Fallback number</span><input value={f.fallback_number} onChange={(e) => set("fallback_number", e.target.value)} placeholder="+15555550101" /></label>
        <label className="owner-field"><span>Send transfers to</span><select value={f.transfer_route} onChange={(e) => set("transfer_route", e.target.value)}><option value="primary">The transfer number</option><option value="fallback">The fallback number</option></select></label>
        <label className="owner-field"><span><input type="checkbox" checked={f.transfer_open_hours_only} onChange={(e) => set("transfer_open_hours_only", e.target.checked)} /> Only during opening hours</span></label>
      </div>
    </GuardConfirm>
  );
}
