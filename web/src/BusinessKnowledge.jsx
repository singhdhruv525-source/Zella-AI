import { useState } from "react";
import { supabase } from "./supabase";
import { Field, Icon, Modal, Pill } from "./BusinessUI";
import { timeAgo } from "./businessTime";
import { Empty, Notice, PageHead, Segment, changed, friendly, orThrow, plural, useLoad } from "./BusinessShared";
import { gapActions, itemActions, knowledgeAccess } from "./knowledgeRoles.js";
import { receptionistName } from "./receptionistName.js";

// What the AI receptionist is allowed to say. An answer is only used once it
// says "Ready": every change is checked and sent to your assistant first.

const KINDS = [["faq", "FAQ"], ["service", "Service"], ["policy", "Policy"], ["hours", "Opening hours"], ["other", "Other"]];
const KIND_LABEL = Object.fromEntries(KINDS);
const STATUS = {
  ready: ["Ready", "success"],
  processing: ["Checking", "warning"],
  draft: ["Draft", ""],
  failed: ["Needs attention", "danger"],
  archived: ["Archived", ""],
};

function AnswerModal({ title, description, initial, askKind, submitLabel, onClose, onSubmit }) {
  const [form, setForm] = useState({
    title: initial?.title ?? "", kind: initial?.kind ?? "faq", question: initial?.question ?? "", answer: initial?.answer ?? "",
  });
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const set = (k) => (e) => setForm({ ...form, [k]: e.target.value });

  async function submit(event) {
    event.preventDefault();
    if (!form.answer.trim()) return setError("Write the answer Zella Voice should give.");
    if (askKind && !form.title.trim()) return setError("Give this a short title.");
    setBusy(true);
    setError("");
    const message = await onSubmit({ ...form, title: form.title.trim(), answer: form.answer.trim(), question: form.question.trim() });
    setBusy(false);
    if (message) setError(message);
  }

  return (
    <Modal
      title={title}
      description={description}
      onClose={onClose}
      busy={busy}
      footer={
        <>
          <button type="button" className="ba-btn" onClick={onClose} disabled={busy}>Cancel</button>
          <button type="submit" form="ba-knowledge" className="ba-btn primary" disabled={busy}>{busy ? "Saving…" : submitLabel}</button>
        </>
      }
    >
      <form id="ba-knowledge" className="ba-modal-body" onSubmit={submit}>
        {error && <p className="ba-error" role="alert">{error}</p>}
        <div className="ba-form-grid">
          {askKind && (
            <>
              <Field label="Title"><input value={form.title} onChange={set("title")} autoFocus placeholder="e.g. Accepted insurance" /></Field>
              <Field label="Type">
                <select value={form.kind} onChange={set("kind")}>{KINDS.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>
              </Field>
              <Field label="Question callers ask" full hint="Optional. Helps Zella Voice match the right answer.">
                <input value={form.question} onChange={set("question")} />
              </Field>
            </>
          )}
          <Field label="Answer Zella Voice should give" full>
            <textarea rows={5} value={form.answer} onChange={set("answer")} autoFocus={!askKind} />
          </Field>
        </div>
      </form>
    </Modal>
  );
}

export function KnowledgePage({ workspace, refreshKey, onNotice }) {
  const [tab, setTab] = useState("gaps");
  const [gapFilter, setGapFilter] = useState("open");
  const [modal, setModal] = useState(null);
  const [working, setWorking] = useState(null);
  const [actionError, setActionError] = useState("");

  const { data, error, loading, reload } = useLoad(async () => {
    const [gaps, items] = await Promise.all([
      supabase.from("knowledge_gaps").select("*").eq("business_id", workspace.id).order("last_asked_at", { ascending: false }).limit(200),
      supabase.from("knowledge_items").select("*").eq("business_id", workspace.id).neq("status", "archived").order("updated_at", { ascending: false }).limit(500),
    ]);
    return { gaps: orThrow(gaps), items: orThrow(items) };
  }, [workspace.id, refreshKey]);

  const gaps = data?.gaps ?? [];
  const items = data?.items ?? [];
  const openGaps = gaps.filter((g) => g.status === "open");
  const shownGaps = gapFilter === "open" ? openGaps : gaps.filter((g) => g.status !== "open");
  const waiting = items.filter((i) => i.status === "processing").length;
  // only an owner, admin or manager approves; staff suggest drafts; a viewer reads (owner, 9 Dec 2026, D-276)
  const access = knowledgeAccess(workspace.role);

  async function run(key, work, message) {
    setWorking(key);
    setActionError("");
    const { error: failure } = await work();
    setWorking(null);
    if (failure) return setActionError(friendly(failure));
    onNotice?.(message);
    reload();
  }

  const answerGap = (gap) => setModal({
    kind: "answer", gap,
    submit: async (v) => {
      const { error: failure } = await supabase.rpc("zella_answer_knowledge_gap", { p_gap_id: gap.id, p_answer: v.answer, p_kind: v.kind, p_title: v.title });
      if (failure) return friendly(failure);
      setModal(null);
      onNotice?.("Submitted. Zella Voice will use it once it has been checked.");
      reload();
      return "";
    },
  });

  const dismissGap = (gap) => run(`d-${gap.id}`, () => supabase.rpc("zella_dismiss_knowledge_gap", { p_gap_id: gap.id }), "Question dismissed.");

  // the database checks an answer as it is saved (sql/zella_knowledge_live.sql)
  const CHECK = {
    KNOWLEDGE_TITLE_EMPTY: "Give it a title.", KNOWLEDGE_ANSWER_EMPTY: "Write the answer.", KNOWLEDGE_ANSWER_TOO_LONG: "Keep the answer under 4,000 characters.",
    // the plan's word cap (sql/zella_knowledge_cap.sql); the words used and the limit come with the page's next design
    KNOWLEDGE_LIMIT: "This would take your knowledge base over your plan's words. Shorten or remove an answer, or upgrade your plan, then try again. Nothing was published.",
    NOT_ALLOWED: "Only an owner, admin or manager can approve an answer.",
  };
  const checked = (failure) => CHECK[Object.keys(CHECK).find((k) => (failure?.message ?? "").includes(k))] ?? friendly(failure);

  // an approver adds an approved answer; staff save a draft for an owner, admin or manager to approve
  const addItem = (initial) => setModal({
    kind: "add", initial,
    submit: async (v) => {
      const { error: failure } = await supabase.from("knowledge_items").insert({
        business_id: workspace.id, kind: v.kind, title: v.title, question: v.question || null, answer: v.answer, status: access.approve ? "processing" : "draft",
      });
      if (failure) return checked(failure);
      setModal(null);
      onNotice?.(access.approve ? "Added. Zella Voice uses it from the next call." : "Saved as a draft. An owner, admin or manager approves it before Zella Voice uses it.");
      reload();
      return "";
    },
  });

  const editItem = (item) => setModal({
    kind: "edit", item,
    submit: async (v) => {
      const { error: failure } = await changed(supabase.from("knowledge_items")
        .update({ title: v.title, kind: v.kind, question: v.question || null, answer: v.answer }).eq("id", item.id));
      if (failure) return checked(failure);
      setModal(null);
      onNotice?.(item.status === "draft" ? "Saved. It stays a draft until an owner, admin or manager approves it." : "Saved. Zella Voice uses the new version from the next call.");
      reload();
      return "";
    },
  });

  const retry = (item) => run(`r-${item.id}`, () => changed(supabase.from("knowledge_items").update({ status: "processing" }).eq("id", item.id)), "Checking again.");
  const approve = (item) => run(`p-${item.id}`, () => changed(supabase.from("knowledge_items").update({ status: "processing" }).eq("id", item.id)), "Approved. Zella Voice uses it once it shows Ready.");
  const archive = (item) => run(`a-${item.id}`, () => changed(supabase.from("knowledge_items").update({ status: "archived" }).eq("id", item.id)), "Removed. Zella Voice will stop using it.");

  return (
    <>
      <PageHead
        crumb={`${receptionistName(workspace)} and growth / Knowledge base`}
        title="Knowledge base"
        sub="What your AI receptionist is allowed to say. It only uses an answer once it shows Ready."
      >
        {access.suggest && (
          <button type="button" className="ba-btn primary" onClick={() => addItem()}><Icon name="add" size="sm" />{access.approve ? "Add an answer" : "Suggest an answer"}</button>
        )}
        <Segment label="Knowledge view" value={tab} onChange={setTab} options={[["gaps", `Questions to review (${openGaps.length})`], ["items", `Approved answers (${items.length})`]]} />
      </PageHead>
      <Notice error={error || actionError} onRetry={reload} />
      {waiting > 0 && tab === "items" && <p className="ba-muted">{plural(waiting, "answer")} being checked. Zella Voice can't use {waiting === 1 ? "it" : "them"} yet.</p>}

      {loading && !data ? <p className="ba-muted">Loading…</p> : tab === "gaps" ? (
        <>
          <div className="ba-page-tools">
            <Segment label="Review filter" value={gapFilter} onChange={setGapFilter} options={[["open", "Waiting"], ["done", "Resolved"]]} />
          </div>
          {!shownGaps.length ? (
            <Empty title={gapFilter === "open" ? "No questions to review" : "Nothing resolved yet"}>
              {gapFilter === "open" ? "When a caller asks something Zella Voice can't answer, the question shows up here for you to approve an answer." : "Answered and dismissed questions are kept here."}
            </Empty>
          ) : (
            <div className="ba-stack">
              {shownGaps.map((g) => (
                <article key={g.id} className="ba-panel">
                  <div className="ba-panel-body">
                    <strong>{g.question}</strong>
                    <p className="ba-muted">
                      Asked {plural(g.times_asked, "time")}, last {timeAgo(g.last_asked_at)}
                      {g.status !== "open" && `, ${g.status === "answered" ? "answered" : "dismissed"} ${timeAgo(g.resolved_at)}`}
                    </p>
                    {g.status === "open" && g.suggested_answer && (
                      <div className="ba-draft">
                        <p className="ba-draft-label">
                          Zella Voice's draft{g.suggestion_source ? `, from ${g.suggestion_source}` : ""}
                          {g.suggestion_confidence === "low" && <Pill tone="warning">Check the facts</Pill>}
                        </p>
                        <p className="ba-item-text">{g.suggested_answer}</p>
                      </div>
                    )}
                    {g.status === "open" && !g.suggested_answer && (
                      <p className="ba-muted">{g.suggested_at ? "Zella Voice couldn't find this in your information, so it needs your answer." : "Zella Voice is drafting an answer…"}</p>
                    )}
                    {g.status === "open" && gapActions(workspace.role).length > 0 && (
                      <div className="ba-form-actions">
                        {gapActions(workspace.role).includes("answer") && <button type="button" className="ba-btn primary sm" disabled={working === `d-${g.id}`} onClick={() => answerGap(g)}>{g.suggested_answer ? "Check and submit" : "Write the answer"}</button>}
                        {gapActions(workspace.role).includes("suggest") && <button type="button" className="ba-btn primary sm" onClick={() => addItem({ title: g.suggested_title || g.question.slice(0, 60), kind: g.suggested_kind || "faq", question: g.question, answer: g.suggested_answer || "" })}>Suggest an answer</button>}
                        {gapActions(workspace.role).includes("dismiss") && <button type="button" className="ba-btn sm" disabled={working === `d-${g.id}`} onClick={() => dismissGap(g)}>Dismiss</button>}
                      </div>
                    )}
                  </div>
                </article>
              ))}
            </div>
          )}
        </>
      ) : !items.length ? (
        <Empty title="No approved answers yet">Add the questions your callers ask most, plus your services and policies. Zella Voice answers from these and nothing else.</Empty>
      ) : (
        <div className="ba-stack">
          {items.map((i) => {
            const [label, tone] = STATUS[i.status] ?? [i.status, ""];
            return (
              <article key={i.id} className="ba-panel">
                <div className="ba-panel-body">
                  <div className="ba-kn-head">
                    <strong>{i.title}</strong>
                    <Pill tone={tone}>{label}</Pill>
                    <Pill>{KIND_LABEL[i.kind] ?? i.kind}</Pill>
                  </div>
                  {i.question && <p className="ba-muted">{i.question}</p>}
                  <p className="ba-item-text">{i.answer}</p>
                  {i.status === "failed" && <p className="ba-error">{i.error || "This couldn't be checked."} Edit it or try again.</p>}
                  <p className="ba-muted">Version {i.version}, updated {timeAgo(i.updated_at)}</p>
                  {itemActions(workspace.role, i).length > 0 && (
                    <div className="ba-form-actions">
                      {itemActions(workspace.role, i).includes("edit") && <button type="button" className="ba-btn sm" onClick={() => editItem(i)}>Edit</button>}
                      {itemActions(workspace.role, i).includes("approve") && <button type="button" className="ba-btn sm" disabled={working === `p-${i.id}`} onClick={() => approve(i)}>Approve</button>}
                      {itemActions(workspace.role, i).includes("retry") && <button type="button" className="ba-btn sm" disabled={working === `r-${i.id}`} onClick={() => retry(i)}>Try again</button>}
                      {itemActions(workspace.role, i).includes("remove") && <button type="button" className="ba-btn sm danger-outline" disabled={working === `a-${i.id}`} onClick={() => archive(i)}>Remove</button>}
                    </div>
                  )}
                </div>
              </article>
            );
          })}
        </div>
      )}

      {modal?.kind === "answer" && (
        <AnswerModal title={modal.gap.suggested_answer ? "Check Zella Voice's draft" : "Answer this question"} description={modal.gap.suggested_answer ? `${modal.gap.question} Edit anything that isn't right, then submit.` : modal.gap.question} askKind submitLabel="Submit answer"
          initial={{ title: modal.gap.suggested_title || modal.gap.question.slice(0, 60), kind: modal.gap.suggested_kind || "faq", question: modal.gap.question, answer: modal.gap.suggested_answer || "" }} onClose={() => setModal(null)} onSubmit={modal.submit} />
      )}
      {modal?.kind === "add" && (
        <AnswerModal title={access.approve ? "Add an answer" : "Suggest an answer"} description={access.approve ? "Zella Voice will use this once it has been checked." : "It is saved as a draft. An owner, admin or manager approves it before Zella Voice uses it."}
          askKind initial={modal.initial} submitLabel={access.approve ? "Add answer" : "Save draft"} onClose={() => setModal(null)} onSubmit={modal.submit} />
      )}
      {modal?.kind === "edit" && (
        <AnswerModal title="Edit answer" description={modal.item.status === "draft" ? "It stays a draft until an owner, admin or manager approves it." : "Zella Voice stops using the old version until the new one is checked."} askKind initial={modal.item} submitLabel="Save changes" onClose={() => setModal(null)} onSubmit={modal.submit} />
      )}
    </>
  );
}
