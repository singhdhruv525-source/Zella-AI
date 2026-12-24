import { useState } from "react";
import { Button } from "@/components/ui/button";
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from "@/components/ui/dialog";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { Input } from "@/components/ui/input";
import { Label } from "@/components/ui/label";
import { Textarea } from "@/components/ui/textarea";
import { Notice } from "@/components/zv/Notice.jsx";
import { StateView } from "@/components/zv/StateView.jsx";
import { Icon } from "@/Icon";
import { explain, useLoad } from "../BusinessShared";
import { supabase } from "../supabase";

// Answers the business writes once and picks from (sql/zella_crm_messages.sql: its own rows of message_templates). Picking one only
// puts it in the reply box. An owner, Admin or manager changes the list.
const ITEM = "tw:min-h-[var(--zella-tap-min)]";
const WORDS = { TITLE_TAKEN: "You already have a saved reply with that name.", TOO_MANY: "You have 100 saved replies, which is the most. Remove one first.", NOT_FOUND: "Someone removed this one. Close this and open it again." };
const say = (error) => WORDS[Object.keys(WORDS).find((k) => (error?.message ?? "").includes(k))] ?? explain(error);

export function SavedReplies({ workspace, onPick, disabled }) {
  const [asked, setAsked] = useState(false), [managing, setManaging] = useState(false);
  const canManage = ["owner", "admin", "manager"].includes(workspace.role);
  const list = useLoad(async () => {
    if (!asked) return null;
    const { data, error } = await supabase.from("message_templates").select("id, subject, body").eq("business_id", workspace.id).eq("status", "active").like("key", "saved\\_reply\\_%").order("subject").limit(100);
    if (error) throw error;
    return data ?? [];
  }, [workspace.id, asked]);
  return (
    <>
      <DropdownMenu modal={false} onOpenChange={(o) => { if (!o) return; if (asked) list.reload(); else setAsked(true); }}>
        <DropdownMenuTrigger asChild><Button type="button" variant="ghost" disabled={disabled} aria-label="Saved replies"><Icon name="bookmark" size="sm" /><span aria-hidden="true" className="tw:max-sm:hidden">Saved replies</span></Button></DropdownMenuTrigger>
        <DropdownMenuContent align="start" side="top" className="zv tw:max-h-80 tw:w-80 tw:max-w-[calc(100vw-2rem)] tw:overflow-y-auto">
          {!list.data ? (list.error ? <DropdownMenuItem className={ITEM} onSelect={(e) => { e.preventDefault(); list.reload(); }}>They didn't load. Try again</DropdownMenuItem> : <DropdownMenuItem disabled className={ITEM}>Loading…</DropdownMenuItem>)
            : !list.data.length ? <DropdownMenuItem disabled className={ITEM}>{canManage ? "No saved replies yet" : "No saved replies yet. A manager can add them."}</DropdownMenuItem>
            : list.data.map((r) => (
              <DropdownMenuItem key={r.id} className={`${ITEM} tw:flex-col tw:items-start tw:gap-0`} onSelect={() => onPick(r.body)}>
                <span className="tw:font-medium">{r.subject}</span><span className="tw:line-clamp-2 tw:text-xs tw:text-muted-foreground">{r.body}</span>
              </DropdownMenuItem>
            ))}
          {canManage && <><DropdownMenuSeparator /><DropdownMenuItem className={ITEM} onSelect={() => setManaging(true)}><Icon name="edit" size="sm" />Add or change saved replies</DropdownMenuItem></>}
        </DropdownMenuContent>
      </DropdownMenu>
      {managing && <Manage workspace={workspace} list={list} onClose={() => setManaging(false)} />}
    </>
  );
}

function Manage({ workspace, list, onClose }) {
  const [form, setForm] = useState(null);   // { id, title, body }: one being added or changed
  const [removing, setRemoving] = useState(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  async function run(call, after) {
    setBusy(true); setError("");
    let failed;
    try { ({ error: failed } = await call()); } catch (e) { failed = e; }
    setBusy(false);
    if (failed) return setError(say(failed));
    after(); list.reload();
  }
  const save = (event) => {
    event.preventDefault();
    if (form.title.trim() && form.body.trim()) run(() => supabase.rpc("zella_saved_reply_save", { p_business_id: workspace.id, p_title: form.title.trim(), p_body: form.body.trim(), p_id: form.id }), () => setForm(null));
  };
  const set = (k) => (e) => setForm({ ...form, [k]: e.target.value });
  return (
    <Dialog open onOpenChange={(o) => { if (!o && !busy) onClose(); }}>
      <DialogContent className="zv tw:max-h-[90dvh] tw:overflow-y-auto">
        <DialogHeader><DialogTitle>Saved replies</DialogTitle><DialogDescription>Answers your team can pick when they write a text or email.</DialogDescription></DialogHeader>
        {error && <Notice role="alert" tone="warning" icon="error">{error}</Notice>}
        {form ? (
          <form onSubmit={save} className="tw:flex tw:flex-col tw:gap-3">
            <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="saved-title">Name</Label><Input id="saved-title" autoFocus value={form.title} maxLength={60} onChange={set("title")} placeholder="Directions" className={ITEM} /></div>
            <div className="tw:flex tw:flex-col tw:gap-2"><Label htmlFor="saved-body">Reply</Label><Textarea id="saved-body" rows={4} value={form.body} maxLength={1000} onChange={set("body")} /></div>
            <div className="tw:flex tw:justify-end tw:gap-2"><Button type="button" variant="outline" disabled={busy} onClick={() => { setForm(null); setError(""); }}>Cancel</Button><Button type="submit" disabled={busy || !form.title.trim() || !form.body.trim()}>{busy ? "Saving…" : "Save"}</Button></div>
          </form>
        ) : (
          <>
            {!list.data ? <StateView state={list.error ? "error" : "loading"} title="Saved replies didn't load" onRetry={list.reload} />
              : !list.data.length ? <StateView state="empty" title="No saved replies yet" detail="Start with the answers you write most, such as directions or parking." />
              : (
                <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:divide-y tw:divide-border tw:p-0">
                  {list.data.map((r) => (
                    <li key={r.id} className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:py-2">
                      <div className="tw:min-w-0 tw:flex-1 tw:basis-48"><p className="tw:m-0 tw:text-sm tw:font-medium">{r.subject}</p><p className="tw:m-0 tw:line-clamp-2 tw:text-xs tw:text-muted-foreground">{r.body}</p></div>
                      {removing === r.id ? (
                        <><Button variant="destructive" disabled={busy} onClick={() => run(() => supabase.rpc("zella_saved_reply_remove", { p_business_id: workspace.id, p_id: r.id }), () => setRemoving(null))}>Remove it</Button><Button variant="outline" disabled={busy} onClick={() => setRemoving(null)}>Keep it</Button></>
                      ) : (
                        <><Button variant="ghost" size="icon" aria-label={`Change ${r.subject}`} onClick={() => setForm({ id: r.id, title: r.subject, body: r.body })}><Icon name="edit" size="sm" /></Button><Button variant="ghost" size="icon" aria-label={`Remove ${r.subject}`} onClick={() => setRemoving(r.id)}><Icon name="delete" size="sm" /></Button></>
                      )}
                    </li>
                  ))}
                </ul>
              )}
            <Button className="tw:self-start" onClick={() => setForm({ id: null, title: "", body: "" })}><Icon name="add" size="sm" />Add a saved reply</Button>
          </>
        )}
      </DialogContent>
    </Dialog>
  );
}
