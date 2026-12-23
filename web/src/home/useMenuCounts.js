import { useEffect, useState } from "react";
import { supabase } from "../supabase";
import { CB_CLOSED } from "../BusinessWork";
import { callbacksOverdue, messagesWaiting } from "./homeReads";

// The menu's counts beside the callers waiting (which the shell already reads): callbacks more than an hour late and
// conversations a person should answer. Read on entry, on a refresh and every minute. null until a read has worked; a
// failed read keeps the last count, and Home's own cards say when something couldn't be read.
export function useMenuCounts(workspace, { enabled, refreshKey }) {
  const [counts, setCounts] = useState({ callbacks: null, messages: null });
  useEffect(() => {
    if (!enabled) return undefined;
    let live = true;
    const read = async (key, query) => {
      const { count, error } = await Promise.resolve(query).catch((e) => ({ error: e }));
      if (live && !error && Number.isInteger(count)) setCounts((c) => ({ ...c, [key]: count }));
    };
    const all = () => {
      read("callbacks", callbacksOverdue(supabase.from("callbacks").select("id", { count: "exact", head: true }), workspace.id, CB_CLOSED));
      read("messages", messagesWaiting(supabase.from("conversations").select("id", { count: "exact", head: true }), workspace.id));
    };
    all();
    const timer = setInterval(all, 60000);
    return () => { live = false; clearInterval(timer); };
  }, [enabled, workspace.id, refreshKey]);
  return counts;
}
