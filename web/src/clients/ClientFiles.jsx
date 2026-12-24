// A person's files and photos (sql/zella_client_files.sql): staff and up add; the person who added one removes it within a day, a manager
// always. Stored privately; opened through a link that lasts five minutes.
import { useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Notice } from "@/components/zv/Notice.jsx";
import { Icon } from "@/Icon";
import { explain, orThrow, useLoad } from "../BusinessShared";
import { formatDay } from "../businessTime";
import { FILE_TYPES, addFile, checkUpload, discardUpload } from "../recordFiles";
import { supabase } from "../supabase";
import { Ask, Box } from "./parts";
import { notYet } from "./clientModel";

const SMALL = "tw:text-xs tw:text-muted-foreground", DAY = 864e5;

export function ClientFiles({ id, workspace, tz, canEdit, manage, refreshKey, onNotice }) {
  const input = useRef(null);
  const [busy, setBusy] = useState(false), [problem, setProblem] = useState(""), [asking, setAsking] = useState(null);
  const list = useLoad(async () => {
    const [ready, me] = await Promise.all([supabase.rpc("zella_client_files", { p_business_id: workspace.id, p_customer_id: id }), supabase.auth.getUser()]);
    if (notYet(ready.error)) return null;
    const uid = me.data?.user?.id ?? null;
    // their own uploads the check hasn't passed yet; nobody else is shown them
    const waiting = uid ? orThrow(await supabase.from("crm_record_files").select("id, path, file_name, caption").eq("business_id", workspace.id).eq("customer_id", id).eq("uploaded_by", uid).in("status", ["pending", "checking"]).order("created_at")) : [];
    return { rows: orThrow(ready) ?? [], waiting, uid };
  }, [id, refreshKey]);
  if (!list.data && !list.error) return null;

  const work = async (fn) => { setBusy(true); setProblem(""); const wrong = await fn(); setBusy(false); if (wrong) setProblem(wrong); list.reload(); return !wrong; };
  const add = (files) => files.length && work(async () => { const wrong = []; for (const f of files) wrong.push(await addFile(f, ["zella_begin_client_file", { p_customer_id: id }])); return wrong.filter(Boolean).join(" "); });
  const open = async (f) => {
    // a photo opens; a document always downloads, never shown inside the app's own address
    const { data, error } = await supabase.storage.from("record-files").createSignedUrl(f.path, 300, f.kind === "photo" ? undefined : { download: f.file_name });
    if (error || !data?.signedUrl) setProblem("The file couldn't be opened. Try again."); else window.open(data.signedUrl, "_blank", "noopener,noreferrer");
  };
  const remove = async () => { const f = asking; setAsking(null); if (await work(async () => { const { error } = await discardUpload(f); return error ? explain(error) : ""; })) onNotice("File removed."); };
  const { rows = [], waiting = [], uid } = list.data ?? {};
  return (
    <Box title="Files and photos" action={canEdit && list.data && <><input ref={input} type="file" multiple hidden accept={FILE_TYPES.join(",")} aria-label="Choose files" onChange={(e) => { const files = [...e.target.files]; e.target.value = ""; add(files); }} /><Button variant="ghost" disabled={busy} onClick={() => input.current.click()}><Icon name="attach_file" size="sm" />{busy ? "Adding…" : "Add file"}</Button></>}>
      {problem && <Notice tone="warning" icon="error" role="alert">{problem}</Notice>}
      {list.error && <Notice tone="warning" icon="attach_file" role="alert" title="The files didn't load" action={<Button variant="outline" onClick={list.reload}>Try again</Button>}>{list.error}</Notice>}
      {list.data && !rows.length && !waiting.length && <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No files yet{canEdit ? ". Photos and PDFs, up to 10 MB each." : ""}</p>}
      {rows.length + waiting.length > 0 && <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-1 tw:p-0">
        {rows.map((f) => <li key={f.id} className="tw:flex tw:items-center tw:gap-2">
          <Button variant="ghost" className="tw:h-auto tw:min-h-[var(--zella-tap-min)] tw:min-w-0 tw:flex-1 tw:justify-start tw:text-left tw:whitespace-normal" onClick={() => open(f)}><Icon name={f.kind === "photo" ? "image" : "description"} size="sm" /><span className="tw:min-w-0"><span className="tw:block tw:break-words">{f.caption || f.file_name}</span><span className={`tw:block tw:font-normal ${SMALL}`}>{formatDay(f.created_at, tz)}{f.private ? ", private" : ""}</span></span></Button>
          {canEdit && (manage || (f.uploaded_by === uid && Date.now() - new Date(f.created_at) < DAY)) && <Button variant="ghost" size="icon" disabled={busy} aria-label={`Remove ${f.caption || f.file_name}`} onClick={() => setAsking(f)}><Icon name="delete" size="sm" /></Button>}
        </li>)}
        {waiting.map((f) => <li key={f.id} className="tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm"><span className="tw:min-w-0 tw:flex-1 tw:basis-40 tw:ps-3"><span className="tw:block tw:break-words">{f.caption || f.file_name}</span><span className={SMALL}>Awaiting the file check. Only you can see it.</span></span>
          <Button variant="outline" disabled={busy} onClick={() => work(async () => (await checkUpload(f)).message)}>Check again</Button><Button variant="ghost" disabled={busy} onClick={() => setAsking(f)}>Discard</Button></li>)}
      </ul>}
      {asking && <Ask title="Remove this file?" yes="Remove" onYes={remove} onNo={() => setAsking(null)}>{asking.caption || asking.file_name} is deleted for everyone.</Ask>}
    </Box>
  );
}
