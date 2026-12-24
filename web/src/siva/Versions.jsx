// The receptionist's page, Versions (D-380): what was published, by whom and what changed, with Restore; and the draft beside what is live.
import { useState } from "react";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { StateView } from "@/components/zv/StateView.jsx";
import { initials } from "../BusinessUI";
import { useLoad } from "../BusinessShared";
import { whenWords } from "../calls/callWords";
import { Ask } from "../clients/parts";
import { supabase } from "../supabase";
import { Panel } from "../tasks/TaskPanel";
import { Box, Columns, H, MUTED, NOTE, TINT, Tag, TextButton } from "./parts";
import { changeSentence, draftRows } from "./sivaModel";

const SYNC = { pending: "Used from the next call", failed: "Calls can't use it yet" };
const Said = ({ title, children, now }) => <p className={`tw:m-0 tw:rounded-lg tw:px-3 tw:py-2 tw:break-words tw:whitespace-pre-wrap ${now ? "tw:bg-[var(--zella-success-bg)]" : "tw:bg-muted tw:text-muted-foreground"}`}><span className="tw:block tw:pb-0.5 tw:text-xs">{title}</span>{children}</p>;
const cut = (t) => (t && t.length > 400 ? `${t.slice(0, 400).trimEnd()}…` : t);

function OneVersion({ v, live, voices, onClose }) {
  const { data, error, reload } = useLoad(async () => { const { data: row, error: e } = await supabase.from("agent_config_versions").select("config").eq("id", v.id).single(); if (e) throw e; return row.config; }, [v.id]);
  const rows = data && draftRows(live, data, voices);
  return (
    <Panel title={`Version ${v.version}`} description="Compared with what is live now" onClose={onClose}>
      {error ? <StateView state="error" title="This version didn't load" onRetry={reload} /> : !data ? <StateView state="loading" /> : !rows.length ? <p className="tw:m-0 tw:text-sm">The same as what is live now.</p>
        : rows.map(([w, now, then]) => <div key={w} className="tw:flex tw:flex-col tw:gap-2 tw:text-sm"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">{w}</h3>{now === null ? <p className={`tw:m-0 ${MUTED}`}>Different</p> : <><Said title="Live now">{cut(now)}</Said><Said title={`Version ${v.version}`} now>{cut(then)}</Said></>}</div>)}
    </Panel>
  );
}

export function Versions({ workspace, page, draft, name, onNotice }) {
  const tz = workspace.timezone, voices = page.voice?.choices, off = !page.can_change, [asking, setAsking] = useState(null), [open, setOpen] = useState(null), [busy, setBusy] = useState("");
  const rows = draftRows(page.live, draft.form, voices);
  async function act(key, rpc, args, said) { setAsking(null); setBusy(key); if (await draft.run(rpc, args)) onNotice(said); setBusy(""); }
  return (<>
    <Columns left={
      <Box title="Published versions">
        {!page.versions.length ? <StateView state="empty" title="No versions yet" detail="Each time you publish, a version is kept here." /> : (
          <ol className="tw:m-0 tw:list-none tw:p-0">{page.versions.map((v, i) => { const last = i === page.versions.length - 1; return (
            <li key={v.id} className="tw:grid tw:grid-cols-[auto_minmax(0,1fr)] tw:gap-x-4"><div className="tw:flex tw:flex-col tw:items-center"><Avatar className="tw:size-11"><AvatarFallback className={TINT[v.by === "Zella Voice" ? "brand" : "info"]}>{initials(v.by)}</AvatarFallback></Avatar>{!last && <span className="tw:w-px tw:flex-1 tw:bg-border" />}</div>
              <div className={`tw:flex tw:flex-wrap tw:items-center tw:gap-3 ${last ? "" : "tw:pb-7"}`}><div className="tw:min-w-0 tw:flex-1 tw:basis-52 tw:text-sm"><h3 className="tw:m-0 tw:flex tw:items-center tw:gap-2 tw:text-sm tw:font-semibold">Version {v.version}{v.live && <Tag tint={v.sync === "failed" ? "danger" : "success"}>Live</Tag>}</h3>
                  <p className="tw:m-0 tw:pt-1">{v.changes === null ? "First version" : changeSentence(v.changes) || "Nothing changed"}</p><p className={`${NOTE} tw:pt-1`}>{v.by}, {whenWords(v.at, tz)}{v.live && SYNC[v.sync] ? `. ${SYNC[v.sync]}` : ""}</p></div>
                <div className="tw:flex tw:gap-2">{!v.live && <><TextButton aria-label={`View version ${v.version}`} onClick={() => setOpen(v)}>View</TextButton>{!off && <Button type="button" variant="outline" className={H} aria-label={`Restore version ${v.version}`} disabled={Boolean(busy)} onClick={() => setAsking(v)}>{busy === v.id ? "Restoring…" : "Restore"}</Button>}</>}</div></div></li>); })}</ol>)}
      </Box>
    } right={
      <Box title="Draft" sub={rows.length ? `${rows.length} change${rows.length === 1 ? "" : "s"}, not published` : null}>
        {!rows.length ? <p className={`tw:m-0 tw:text-sm ${MUTED}`}>Nothing is waiting. {name} uses the live version.</p> : <>
          {rows.map(([w, was, now]) => <div key={w} className="tw:flex tw:flex-col tw:gap-2 tw:text-sm"><h3 className="tw:m-0 tw:text-sm tw:font-semibold">{w}</h3>{was !== null && <><Said title="Now">{cut(was)}</Said><Said title="New" now>{cut(now)}</Said></>}</div>)}
          {!off && <Button type="button" variant="outline" className={H} disabled={Boolean(busy)} onClick={() => setAsking("draft")}>{busy === "draft" ? "Discarding…" : "Discard draft"}</Button>}</>}
      </Box>
    } />
    {open && <OneVersion v={open} live={page.live} voices={voices} onClose={() => setOpen(null)} />}
    {asking === "draft" ? <Ask title="Discard the draft?" yes="Discard" onNo={() => setAsking(null)} onYes={() => act("draft", "zella_siva_draft_discard", {}, "Draft discarded.")}>Your unpublished changes are removed. Calls aren't affected.</Ask>
      : asking && <Ask title={`Restore version ${asking.version}?`} yes="Restore" onNo={() => setAsking(null)} onYes={() => act(asking.id, "zella_siva_restore", { p_version_id: asking.id }, `Version ${asking.version} is live again.`)}>It goes live right away as a new version. An unpublished draft stays a draft.</Ask>}
  </>);
}
