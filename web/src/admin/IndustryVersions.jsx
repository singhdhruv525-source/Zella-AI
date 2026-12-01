// Industry versions on the Industries desk (owner decisions E3 and E5, docs/admin/INDUSTRIES_BACKEND.md): the launch
// state and regulated flag (owner only), the draft's "What changes" with Publish, and the safety lines editor (owner
// only, inside a draft). Every decision is the database's: these screens call one action each and say what it did.
// Publishing records "update available" for each business and changes no business; accepting isn't built yet.
import { useEffect, useState } from "react";
import { createPortal } from "react-dom";
import { callOwnerFunction } from "../CreateBusinessWizard";
import { Pill } from "../OwnerOverview";
import { useDialogFocus } from "../useDialogFocus";
import { SheetGrip } from "../navigation/SheetGrip";
import { isUnknownAction } from "../businessList.js";
import { diffLines, industryError, launchState, publishedWords, safetyError, safetyView, statusCheck, versionsWords } from "./industries.js";

const when = (v) => (v ? new Date(v).toLocaleString("en-US", { dateStyle: "medium", timeStyle: "short" }) : "");

function Dialog({ title, busy, onClose, children }) {
  const ref = useDialogFocus(onClose, busy);
  return createPortal(
    <div className="owner-modal-overlay" onMouseDown={(e) => e.target === e.currentTarget && !busy && onClose()}>
      <div className="bd-confirm owner-modal" ref={ref} tabIndex={-1} role="dialog" aria-modal="true" aria-labelledby="ind-dialog-title">
        <SheetGrip />
        <h2 id="ind-dialog-title">{title}</h2>
        {children}
      </div>
    </div>,
    document.body,
  );
}

const LAUNCH_OPTIONS = [["not_launched", "Not launched"], ["pilot", "Pilot"], ["launched", "Launched"]];

// Launch state and regulated, with the owner's "Change launch state" (industry_status_set).
export function IndustryStatus({ industryId, name, diff, isOwner, onChanged }) {
  const [open, setOpen] = useState(false);
  if (!diff) return null;
  const launch = launchState(diff);
  return (
    <section className="wiz-section" aria-labelledby="ind-status-title">
      <div className="wiz-section-head">
        <div>
          <h3 id="ind-status-title">Launch state</h3>
          <p>Nothing is held back by the launch state yet. It records where {name} is in its launch.</p>
        </div>
        {isOwner && <button type="button" className="owner-secondary-button" onClick={() => setOpen(true)}>Change launch state</button>}
      </div>
      <div className="ind-status-pills">
        <Pill tone={launch.tone}>{launch.word}</Pill>
        <Pill tone="neutral">{diff.regulated ? "Regulated" : "Not regulated"}</Pill>
      </div>
      {!isOwner && <p className="op-muted">Only a Zella Voice owner can change the launch state or regulated.</p>}
      {open && <StatusDialog industryId={industryId} name={name} diff={diff} onClose={() => setOpen(false)} onChanged={onChanged} />}
    </section>
  );
}

function StatusDialog({ industryId, name, diff, onClose, onChanged }) {
  const from = { launch_state: diff.launch_state, regulated: Boolean(diff.regulated) };
  const [to, setTo] = useState(from);
  const [reason, setReason] = useState("");
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  const [tried, setTried] = useState(false);
  const check = statusCheck({ from, to, reason });
  async function go() {
    setTried(true);
    if (check) return;
    setBusy(true); setProblem("");
    try {
      const r = await callOwnerFunction("industry_status_set", {
        industryId, launchState: to.launch_state, regulated: to.regulated,
        expectedLaunchState: from.launch_state, expectedRegulated: from.regulated, reason: reason.trim(),
      });
      onClose();
      onChanged(`${name}: launch state is ${launchState(r).word.toLowerCase()}, ${r.regulated ? "regulated" : "not regulated"}.`);
    } catch (e) { setProblem(industryError(e)); setBusy(false); }
  }
  return (
    <Dialog title={`Change launch state for ${name}`} busy={busy} onClose={onClose}>
      <fieldset className="ind-choice">
        <legend>Launch state</legend>
        {LAUNCH_OPTIONS.map(([key, label]) => (
          <label key={key}><input type="radio" name="ind-launch" checked={to.launch_state === key} disabled={busy}
            onChange={() => setTo((t) => ({ ...t, launch_state: key }))} /> {label}</label>
        ))}
      </fieldset>
      <label className="ind-check"><input type="checkbox" checked={to.regulated} disabled={busy}
        onChange={(e) => setTo((t) => ({ ...t, regulated: e.target.checked }))} /> Regulated industry</label>
      <label className="owner-field"><span>Reason</span>
        <textarea data-autofocus rows={3} maxLength={500} value={reason} disabled={busy} onChange={(e) => setReason(e.target.value)} />
      </label>
      <p className="op-muted">10 to 500 characters. It goes in the audit log.</p>
      {(tried && check) || problem ? <p className="owner-form-error" role="alert">{problem || check}</p> : null}
      <div className="ic-actions">
        <button type="button" className="owner-secondary-button" onClick={onClose} disabled={busy}>Cancel</button>
        <button type="button" className="owner-primary-button" onClick={go} disabled={busy}>{busy ? "Saving…" : "Change launch state"}</button>
      </div>
    </Dialog>
  );
}

// The evaluation in words: passed only when the server recorded a pass for this exact draft revision.
function evalWords(diff) {
  const e = diff.eval;
  if (e?.recorded && e.passed === true && e.revision === diff.draft?.revision) return ["success", `AI evaluation passed for this draft${e.recorded_at ? `, ${when(e.recorded_at)}` : ""}`];
  if (e?.recorded && e.passed === false) return ["danger", "AI evaluation failed for this draft"];
  return ["neutral", "AI evaluation not run for this draft"];
}

// Versions: the current version, businesses per version, the draft's "What changes" and Publish (industry_publish).
export function VersionsPanel({ industryId, name, read, canConfigure, isOwner, onPublished }) {
  const [publishing, setPublishing] = useState(false);
  const { diff, state, error, reload } = read;
  return (
    <section className="wiz-section" aria-labelledby="ind-versions-title" aria-busy={state === "loading"}>
      <h3 id="ind-versions-title">Versions</h3>
      {state === "loading" && !diff ? <p className="op-muted" role="status">Loading versions…</p>
        : state === "error" ? (
          <p className="owner-form-error" role="alert">Versions didn't load. {error} <button type="button" className="op-link" onClick={reload}>Try again</button></p>
        ) : diff && (
          <>
            {error && <p className="owner-form-error" role="alert">Versions couldn't be refreshed. This shows what loaded before. <button type="button" className="op-link" onClick={reload}>Try again</button></p>}
            <dl className="ind-facts">
              <div><dt>Current version</dt><dd>{Number.isInteger(diff.current_version) ? `Version ${diff.current_version}` : "No version yet"}</dd></div>
              <div><dt>Businesses on each version</dt><dd className="ind-fact-words">{versionsWords(diff.businesses_by_version) || "Not counted"}</dd></div>
            </dl>
            <p className="op-muted">Every business stays on the version it runs until accepting updates is built.</p>
            {!diff.draft ? (
              <p className="op-muted">No draft waiting. Safety line changes start a draft.</p>
            ) : (
              <Draft diff={diff} name={name} canConfigure={canConfigure} isOwner={isOwner} onPublish={() => setPublishing(true)} />
            )}
          </>
        )}
      {publishing && diff?.draft && (
        <PublishDialog industryId={industryId} name={name} diff={diff} onClose={() => setPublishing(false)}
          onPublished={(words) => { reload(); onPublished(words); }} />
      )}
    </section>
  );
}

function Draft({ diff, name, canConfigure, isOwner, onPublish }) {
  const lines = diffLines(diff);
  const [tone, words] = evalWords(diff);
  const affected = diff.businesses_affected;
  const safety = (diff.sections ?? []).find((x) => x.section === "safety_rules" && x.changed);
  const ownerNeeded = diff.safety_lines_changed && !isOwner;
  const blocked = !diff.can_publish ? "The AI evaluation for this draft hasn't passed, so it can't be published."
    : ownerNeeded ? "This draft changes safety lines, so only a Zella Voice owner can publish it."
    : !canConfigure ? "Your admin role can't publish industry versions." : "";
  return (
    <div className="ind-draft">
      <div className="ind-draft-head">
        <b>Draft waiting</b>
        <span className="op-muted">Saved {diff.draft.revision === 1 ? "once" : `${diff.draft.revision} times`}{diff.draft.updated_at ? `, last ${when(diff.draft.updated_at)}` : ""}</span>
      </div>
      <h4>What changes</h4>
      {lines.length ? (
        <ul className="ind-diff">{lines.map((l) => <li key={l.section}><b>{l.section}</b><span>{l.words}</span></li>)}</ul>
      ) : <p className="op-muted">The draft is the same as version {diff.current_version}.</p>}
      {safety && (
        <details className="ind-safety-diff">
          <summary>Safety lines, before and after</summary>
          <p className="op-muted">Version {diff.current_version}</p><pre>{safety.before || "None"}</pre>
          <p className="op-muted">Draft</p><pre>{safety.after || "None"}</pre>
        </details>
      )}
      {affected && <p>If published, {affected.total ? `${affected.total.toLocaleString("en-US")} ${affected.total === 1 ? "business" : "businesses"} (${affected.live.toLocaleString("en-US")} live) get an update waiting` : `no business uses ${name} yet`}. No business changes until it accepts the update.</p>}
      <p className="ind-eval"><Pill tone={tone}>{words}</Pill></p>
      <div className="ind-draft-actions">
        {blocked && <span className="op-muted" role="note">{blocked}</span>}
        <button type="button" className="owner-primary-button" disabled={Boolean(blocked) || !lines.length} onClick={onPublish}>Publish version {(diff.current_version ?? 0) + 1}</button>
      </div>
    </div>
  );
}

function PublishDialog({ industryId, name, diff, onClose, onPublished }) {
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  const next = (diff.current_version ?? 0) + 1;
  const n = diff.businesses_affected?.total ?? 0;
  async function go() {
    setBusy(true); setProblem("");
    try {
      const r = await callOwnerFunction("industry_publish", { industryId, expectedRevision: diff.draft.revision, ...(note.trim() ? { note: note.trim() } : {}) });
      onClose();
      onPublished(publishedWords(r));
    } catch (e) { setProblem(industryError(e)); setBusy(false); }
  }
  return (
    <Dialog title={`Publish version ${next} of ${name}?`} busy={busy} onClose={onClose}>
      <p>Publishing records an update waiting for {n ? `the ${n.toLocaleString("en-US")} ${n === 1 ? "business" : "businesses"}` : "every business"} using {name}. It changes no business: each one stays on the version it runs until accepting updates is built.</p>
      <label className="owner-field"><span>Note for the version history (optional)</span>
        <textarea data-autofocus rows={3} maxLength={500} value={note} disabled={busy} onChange={(e) => setNote(e.target.value)} />
      </label>
      {problem && <p className="owner-form-error" role="alert">{problem}</p>}
      <div className="ic-actions">
        <button type="button" className="owner-secondary-button" onClick={onClose} disabled={busy}>Cancel</button>
        <button type="button" className="owner-primary-button" onClick={go} disabled={busy}>{busy ? "Publishing…" : `Publish version ${next}`}</button>
      </div>
    </Dialog>
  );
}

// Safety lines: read through industry_safety_lines (the lines in force, what the receptionist reads today, the draft's).
// Read only for everyone but a Zella Voice owner, who edits them inside a draft (industry_safety_lines_save, with a
// reason, counsel's review for a regulated industry, and the version the editor loaded, so a save never overwrites
// lines it didn't show). An older server without the read can't show them, so editing is off there.
export function SafetyLines({ industryId, name, isOwner, onSaved, onDirtyChange }) {
  const [read, setRead] = useState({ status: "loading", answer: null, error: "" });
  const [tick, setTick] = useState(0);
  const [text, setText] = useState(null);
  const [reason, setReason] = useState("");
  const [legal, setLegal] = useState(false);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");
  useEffect(() => {
    let live = true;
    callOwnerFunction("industry_safety_lines", { industryId })
      .then((a) => live && setRead(safetyView(a) ? { status: "ready", answer: a, error: "" } : { status: "error", answer: null, error: "The answer couldn't be read." }))
      .catch((e) => live && setRead(isUnknownAction(e) ? { status: "older", answer: null, error: "" } : { status: "error", answer: null, error: industryError(e) }));
    return () => { live = false; };
  }, [industryId, tick]);
  const reload = () => { setRead({ status: "loading", answer: null, error: "" }); setText(null); setProblem(""); setTick((t) => t + 1); };
  const view = read.status === "ready" ? safetyView(read.answer) : null;
  const shown = text ?? view?.start ?? "";
  const changed = Boolean(view) && text !== null && text !== view.start;
  useEffect(() => {
    onDirtyChange?.(changed);
    return () => onDirtyChange?.(false);
  }, [changed, onDirtyChange]);
  const hasDraft = Boolean(view) && view.expected.expectedRevision > 0;
  const regulated = Boolean(read.answer?.regulated);

  async function save() {
    const why = reason.trim();
    if (why.length < 10 || why.length > 500) return setProblem("Say why, in 10 to 500 characters. It goes in the audit log. Nothing was saved.");
    if (regulated && !legal) return setProblem("This industry is regulated. Confirm that counsel reviewed the safety lines. Nothing was saved.");
    setBusy(true); setProblem("");
    try {
      await callOwnerFunction("industry_safety_lines_save", {
        industryId, ...view.expected, safetyLines: shown.trim() ? shown : null, reason: why, legalReviewConfirmed: legal,
      });
      setReason(""); setLegal(false);
      onSaved(`Safety lines saved in the draft of ${name}. No business has changed.`);
      reload();
    } catch (e) { setProblem(safetyError(e)); }
    finally { setBusy(false); }
  }

  const lines = (value, empty) => <pre className="ind-lines-text">{value || empty}</pre>;
  return (
    <section className="wiz-section" aria-busy={read.status === "loading"}>
      <div className="wiz-section-head">
        <div>
          <h3>Safety lines</h3>
          <p>What the AI receptionist never says or does in {name}. Only a Zella Voice owner changes them, with legal review for regulated industries.</p>
        </div>
        <Pill tone="neutral">{isOwner && view ? "Saved in a draft" : "Read only"}</Pill>
      </div>
      {read.status === "loading" ? <p className="op-muted" role="status">Loading safety lines…</p>
        : read.status === "older" ? <p className="op-muted">Safety lines can't be shown on this page yet. This server needs the latest Zella Voice update. Editing is off until then.</p>
        : read.status === "error" ? (
          <p className="owner-form-error" role="alert">Safety lines didn't load. {read.error} <button type="button" className="op-link" onClick={reload}>Try again</button></p>
        ) : (
          <>
            <h4 className="ind-lines-head">In force, version {read.answer.current_version}</h4>
            {lines(view.inForce, "No safety lines in this version.")}
            {view.liveDiffers && (
              <>
                <h4 className="ind-lines-head">What the AI receptionist reads today</h4>
                <p className="op-muted">Businesses haven't accepted version {read.answer.current_version} yet, so the receptionist still reads these.</p>
                {lines(view.live, "No safety lines.")}
              </>
            )}
            {hasDraft && !isOwner && (
              <>
                <h4 className="ind-lines-head">In the draft</h4>
                {lines(view.draft, "The draft removes the safety lines.")}
              </>
            )}
            {isOwner && (
              <>
                <label className="owner-field"><span>{hasDraft ? "Safety lines in the draft" : "Safety lines for a new draft"}</span>
                  <textarea rows={8} maxLength={4000} value={shown} disabled={busy} onChange={(e) => setText(e.target.value)} />
                </label>
                <label className="owner-field"><span>Reason</span>
                  <input value={reason} maxLength={500} disabled={busy} onChange={(e) => setReason(e.target.value)} />
                </label>
                {regulated && (
                  <label className="ind-check"><input type="checkbox" checked={legal} disabled={busy} onChange={(e) => setLegal(e.target.checked)} /> Counsel reviewed these safety lines</label>
                )}
                {problem && <p className="owner-form-error" role="alert">{problem} {/Reload/.test(problem) && <button type="button" className="op-link" onClick={reload}>Reload</button>}</p>}
                <div className="ic-actions">
                  <button type="button" className="owner-secondary-button" disabled={busy || !changed} onClick={() => { setText(null); setProblem(""); }}>Discard</button>
                  <button type="button" className="owner-primary-button" disabled={busy || !changed} onClick={save}>{busy ? "Saving…" : "Save to draft"}</button>
                </div>
              </>
            )}
          </>
        )}
      <p className="op-muted">Saving here changes no business. A draft reaches businesses only as a published version they accept, and accepting isn't built yet.</p>
    </section>
  );
}
