// The page's one draft (D-380). Every change is kept in the database a moment after it is made, so nothing typed is lost; calls use it only once it is
// published. Saves go one at a time, each on the state the last one gave; when somebody else saved in between, the page says so and writes nothing over it.
import { useCallback, useEffect, useRef, useState } from "react";
import { explain } from "../BusinessShared";
import { supabase } from "../supabase";
import { CHANGED, changesOf, refused } from "./sivaModel";

const WAIT = 700;
export async function call(name, args) { const { data, error } = await supabase.rpc(name, args); if (error) throw error; return data; }

export function useDraft({ businessId, page, onPage, ask = call }) {
  const [form, setForm] = useState(() => page.draft?.config ?? page.live), [status, setStatus] = useState("saved"), [problem, setProblem] = useState(""), [conflict, setConflict] = useState(false), [shown, setShown] = useState(0);
  const now = useRef(null), timer = useRef(0), line = useRef(Promise.resolve(true));
  now.current ??= { form, saved: form, state: page.state };
  const took = useCallback((next) => { now.current.state = next.state; onPage(next); }, [onPage]);

  // puts one save in the line; answers whether everything typed so far is kept
  const flush = useCallback(() => {
    clearTimeout(timer.current);
    line.current = line.current.then(async () => {
      const n = now.current, sent = n.form;
      if (sent === n.saved) return true;
      setStatus("saving");
      try {
        took(await ask("zella_siva_draft_save", { p_business_id: businessId, p_config: sent, p_state: n.state }));
        n.saved = sent; setProblem(""); setStatus(n.form === sent ? "saved" : "waiting");
        return true;
      } catch (e) {
        setStatus("failed");
        if (String(e?.message).includes(CHANGED)) setConflict(true); else setProblem(refused(e, explain));
        return false;
      }
    });
    return line.current;
  }, [ask, businessId, took]);

  const change = useCallback((patch) => {
    const n = now.current; n.form = { ...n.form, ...(typeof patch === "function" ? patch(n.form) : patch) };
    setForm(n.form); setStatus("waiting"); clearTimeout(timer.current); timer.current = setTimeout(flush, WAIT);
  }, [flush]);
  // leaving the page keeps what was typed last; closing the tab before that asks first
  useEffect(() => () => { if (now.current.form !== now.current.saved) flush(); }, [flush]);
  useEffect(() => { if (status === "saved") return undefined; const stay = (e) => { e.preventDefault(); e.returnValue = ""; }; window.addEventListener("beforeunload", stay); return () => window.removeEventListener("beforeunload", stay); }, [status]);

  // the page as the database has it now becomes what is on screen
  const show = useCallback((next) => { const f = next.draft?.config ?? next.live; now.current = { form: f, saved: f, state: next.state }; setForm(f); setStatus("saved"); setProblem(""); setConflict(false); setShown((x) => x + 1); onPage(next); }, [onPage]);
  // publish, discard, restore: after what was typed is kept. Answers the page, or null when it was refused
  const run = useCallback(async (name, args = {}) => {
    if (!(await flush())) return null;
    try { const next = await ask(name, { p_business_id: businessId, ...args, p_state: now.current.state }); show(next); return next; }
    catch (e) { if (String(e?.message).includes(CHANGED)) setConflict(true); else setProblem(refused(e, explain)); return null; }
  }, [ask, businessId, flush, show]);
  // shown: goes up when what is on screen was replaced as a whole, so a field with words of its own starts again
  return { form, change, shown, status, problem, conflict, flush, run, show, took, changes: changesOf(page.live, form), errors: status === "saved" ? page.draft?.errors ?? [] : [] };
}
