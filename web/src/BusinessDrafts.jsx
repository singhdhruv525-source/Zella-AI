import { useState } from "react";
import { supabase } from "./supabase";
import { Field, Icon, Modal } from "./BusinessUI";
import { friendly, useLoad } from "./BusinessShared";

// Live notices ("full tonight"). The review link is on Settings, Communication (settings/crm/CommunicationTab.jsx). Suggested messages are a tab of Messages (messages/Suggested.jsx).
// Every action goes through a Supabase function that checks the person's role itself.

const ERRORS = {
  NOT_ALLOWED: "You don't have permission to do this.",
  NO_MARKETING_OR_PRICES: "Messages can't include prices or promotions.",
  BAD_URL: "Enter a full link that starts with https://",
  MESSAGE_REQUIRED: "Write a short message first.",
};
const say = (error) => {
  const code = Object.keys(ERRORS).find((k) => (error?.message ?? "").includes(k));
  return code ? ERRORS[code] : friendly(error);
};

/* ---------- Live notices ---------- */
const KINDS = [
  ["full", "Fully booked today", "We are fully booked for the rest of today."],
  ["closing_early", "Closing early", "We are closing earlier than usual today."],
  ["closed", "Closed for the day", "We are closed for the rest of today."],
  ["custom", "Something else", ""],
];

export function LiveNoticeModal({ workspace, onClose, onSaved }) {
  const [kind, setKind] = useState("full");
  const [text, setText] = useState(KINDS[0][2]);
  const [busy, setBusy] = useState(false);
  const [problem, setProblem] = useState("");

  const pick = (k) => { setKind(k); setText(KINDS.find((x) => x[0] === k)[2]); };
  async function save() {
    setBusy(true); setProblem("");
    const { error } = await supabase.rpc("zella_set_live_notice", { p_business_id: workspace.id, p_kind: kind, p_message: text, p_hours: null });
    setBusy(false);
    if (error) return setProblem(say(error));
    onSaved("Done. Your AI receptionist will tell callers until midnight.");
  }

  return (
    <Modal title="Tell callers something" description="Your AI receptionist mentions this on calls and stops offering times that clash with it. It clears itself at midnight." onClose={onClose} busy={busy}
      footer={<><button type="button" className="ba-btn" onClick={onClose} disabled={busy}>Cancel</button>
        <button type="button" className="ba-btn primary" onClick={save} disabled={busy || text.trim().length < 3}>{busy ? "Saving…" : "Tell callers"}</button></>}>
      <div className="ba-form">
        {problem && <div className="ba-banner error" role="alert"><span>{problem}</span></div>}
        <Field label="What's happening">
          <select value={kind} onChange={(e) => pick(e.target.value)}>{KINDS.map(([k, label]) => <option key={k} value={k}>{label}</option>)}</select>
        </Field>
        <Field label="What callers hear" hint="Keep it short and plain." full>
          <textarea rows={3} maxLength={200} value={text} onChange={(e) => setText(e.target.value)} />
        </Field>
      </div>
    </Modal>
  );
}

export function LiveNoticeBanner({ workspace, tick, canManage, onNotice }) {
  const { data, reload } = useLoad(async () => {
    const { data: rows, error } = await supabase.rpc("zella_active_notices", { p_business_id: workspace.id });
    if (error) return [];
    return rows ?? [];
  }, [workspace.id, tick]);

  async function clear(id) {
    const { error } = await supabase.rpc("zella_clear_live_notice", { p_business_id: workspace.id, p_notice_id: id });
    if (error) return onNotice(say(error));
    onNotice("Cleared. Callers will no longer hear it.");
    reload();
  }

  if (!data?.length) return null;
  return (
    <>
      {data.map((n) => (
        <div key={n.id} className="ba-banner" role="status">
          <span><Icon name="campaign" size="sm" /> <strong>Callers are being told:</strong> {n.message}</span>
          {canManage && <button type="button" className="ba-btn sm" onClick={() => clear(n.id)}>Clear</button>}
        </div>
      ))}
    </>
  );
}
