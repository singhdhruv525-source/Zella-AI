// Small pieces the Calls page shares.
import { useRef, useState } from "react";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { Icon } from "@/Icon";
import { initials } from "../BusinessUI";
import { plural } from "../BusinessShared";
import { placeWords } from "./callWords";

export const FIELD = "tw:flex tw:flex-col tw:gap-2 tw:[&>[data-slot=native-select-wrapper]]:w-full";
export const MUTED = "tw:m-0 tw:text-sm tw:text-muted-foreground";
export const SMALL = "tw:text-xs tw:text-muted-foreground";
export const BOX = "tw:rounded-[var(--zella-radius-lg)] tw:border tw:border-border";

export const PersonAvatar = ({ name, className = "tw:size-11" }) => <Avatar className={className} aria-hidden="true"><AvatarFallback>{initials(name)}</AvatarFallback></Avatar>;

// One row of the list, a link of its own: who, when, what, and what it came to. target: what it opens, as the hub knows it again.
export function ListItem({ href, target, current, onOpen, name, when, what, more, badge, tone }) {
  return (
    <li>
      <a href={href} data-item={target.call ?? target.callback} aria-current={current ? "true" : undefined}
        onClick={(e) => { if (e.metaKey || e.ctrlKey || e.shiftKey || e.altKey || e.button > 0) return; e.preventDefault(); onOpen(target); }}
        className={`tw:flex tw:scroll-my-24 tw:flex-col tw:gap-1 tw:rounded-[var(--zella-radius-md)] tw:border tw:p-3 tw:text-foreground tw:no-underline tw:outline-none tw:hover:bg-secondary/60 tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring ${current ? "tw:border-border tw:lg:border-primary tw:lg:bg-secondary" : "tw:border-border"}`}>
        <span className="tw:flex tw:items-baseline tw:justify-between tw:gap-2"><span className="tw:min-w-0 tw:truncate tw:text-sm tw:font-semibold">{name}</span><span className={`tw:shrink-0 ${SMALL}`}>{when}</span></span>
        <span className="tw:line-clamp-2 tw:text-sm">{what}</span>
        <span className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-x-2 tw:gap-y-1"><span className={`tw:min-w-0 tw:flex-1 tw:basis-28 ${SMALL}`}>{more}</span><StatusBadge tone={tone}>{badge}</StatusBadge></span>
      </a>
    </li>
  );
}

export function ListGroup({ title, children }) {
  return (
    <section aria-label={title} className="tw:flex tw:flex-col tw:gap-2">
      <h2 className="tw:m-0 tw:mt-1 tw:px-1 tw:text-xs tw:font-semibold tw:text-muted-foreground">{title}</h2>
      <ul className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:gap-2 tw:p-0">{children}</ul>
    </section>
  );
}

// page is zero based. Nothing to page through: only how many there are.
export function PageRow({ page, total, shown, size, hasNext, busy, onPrev, onNext, noun, nounMany }) {
  if (page === 0 && !hasNext) return <p className={`tw:m-0 tw:px-1 ${SMALL}`}>{plural(total, noun, nounMany)}</p>;
  return (
    <nav aria-label="Pages" className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:px-1">
      <p className={`tw:m-0 ${SMALL}`} aria-live="polite">{(page * size + 1).toLocaleString("en-US")} to {(page * size + shown).toLocaleString("en-US")} of {total.toLocaleString("en-US")}</p>
      <div className="tw:flex tw:gap-2">
        <Button variant="outline" disabled={page === 0 || busy} onClick={onPrev}>Previous</Button>
        <Button variant="outline" disabled={!hasNext || busy} onClick={onNext}>Next</Button>
      </div>
    </nav>
  );
}

const clock = (s) => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;
const RATES = [1, 1.5, 2];

// What was said, in one box: the recording on top (nothing is fetched until Play), its words under it. A line shows its time, can be played
// from, and is marked while it plays, only when the transcript was saved with times. src: null without a recording to play. length: the
// call's own length, shown until the file says its own. turns: [{ side, text, at? }]; names: { ai, caller }.
export function Heard({ src, length, turns, names, note, noRecording, empty }) {
  const audio = useRef(null);
  const [playing, setPlaying] = useState(false);
  const [at, setAt] = useState(0);
  const [total, setTotal] = useState(Number(length) || 0);
  const [rate, setRate] = useState(1);
  const [failed, setFailed] = useState(false);
  const play = () => { setFailed(false); audio.current.play().catch((e) => { if (e.name !== "AbortError") setFailed(true); }); };
  const retry = () => { audio.current.load(); play(); };
  const goTo = (t) => { audio.current.currentTime = t; setAt(t); play(); };
  const nextRate = () => { const r = RATES[(RATES.indexOf(rate) + 1) % RATES.length]; setRate(r); audio.current.playbackRate = r; };
  const timed = turns.length > 0 && turns.every((t) => t.at !== undefined);
  const now = timed && src && at > 0 ? turns.findLastIndex((t) => t.at <= at) : -1;
  const title = "Recording and transcript";   // always both, so a missing recording is said, never left to wonder about (owner, 23 Dec 2026)
  return (
    <section aria-label={title} className={BOX}>
      <div className="tw:flex tw:flex-col tw:gap-2 tw:border-b tw:border-border tw:p-4">
        <h3 className="tw:m-0 tw:text-sm tw:font-semibold">{title}</h3>
        {src && (
          <>
            <audio ref={audio} src={src} preload="none" onPlay={() => setPlaying(true)} onPause={() => setPlaying(false)} onEnded={() => setPlaying(false)}
              onTimeUpdate={(e) => setAt(e.currentTarget.currentTime)} onError={() => { setPlaying(false); setFailed(true); }}
              onLoadedMetadata={(e) => { e.currentTarget.playbackRate = rate; if (Number.isFinite(e.currentTarget.duration)) setTotal(e.currentTarget.duration); }} />
            <div className="tw:flex tw:items-center tw:gap-3">
              <Button size="icon" className="tw:shrink-0 tw:rounded-full" aria-label={playing ? "Pause the recording" : "Play the recording"} onClick={() => (playing ? audio.current.pause() : play())}><Icon name={playing ? "pause" : "play_arrow"} size="sm" /></Button>
              <input type="range" min="0" max={Math.max(1, Math.floor(total))} step="1" value={Math.min(Math.floor(at), Math.max(1, Math.floor(total)))} disabled={!total} aria-label="Place in the recording"
                aria-valuetext={`${placeWords(at)} of ${placeWords(total)}`} onChange={(e) => { const t = Number(e.target.value); audio.current.currentTime = t; setAt(t); }}
                className="tw:h-[var(--zella-tap-min)] tw:min-w-0 tw:flex-1 tw:cursor-pointer tw:accent-primary tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring" />
              <span className="tw:text-sm tw:tabular-nums tw:text-muted-foreground">{clock(at)} / {clock(total)}</span>
              <Button variant="outline" className="tw:px-3 tw:tabular-nums tw:max-sm:hidden" aria-label={`Speed: ${rate} times. Change`} onClick={nextRate}>{rate}x</Button>
            </div>
            {failed && <p role="alert" className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm tw:text-destructive">The recording couldn't be played.<Button variant="outline" onClick={retry}>Try again</Button></p>}
          </>
        )}
        {noRecording && <p className={`tw:m-0 tw:flex tw:items-center tw:gap-2 ${MUTED}`}><Icon name="mic_off" size="sm" />{noRecording}</p>}
        {note && <p className={`tw:m-0 ${SMALL}`}>{note}</p>}
      </div>
      {!turns.length ? <p className={`${MUTED} tw:p-4`}>{empty}</p> : (
        <ol className="tw:m-0 tw:flex tw:list-none tw:flex-col tw:p-2">
          {turns.map((t, i) => (
            <li key={i} aria-current={i === now ? "true" : undefined} className={`tw:grid tw:items-baseline tw:gap-x-2 tw:rounded-[var(--zella-radius-md)] tw:px-2 tw:py-1.5 tw:text-sm ${timed ? "tw:grid-cols-[44px_88px_minmax(0,1fr)]" : "tw:grid-cols-[88px_minmax(0,1fr)]"} ${i === now ? "tw:bg-secondary" : ""}`}>
              {timed && (src
                ? <button type="button" aria-label={`Play from ${placeWords(t.at)}`} onClick={() => goTo(t.at)} className="tw:relative tw:rounded-sm tw:bg-transparent tw:p-0 tw:text-left tw:text-xs tw:tabular-nums tw:text-muted-foreground tw:outline-none tw:before:absolute tw:before:-inset-x-2 tw:before:-inset-y-3.5 tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring">{clock(t.at)}</button>
                : <span className={`tw:tabular-nums ${SMALL}`}>{clock(t.at)}</span>)}
              {t.side ? <><span className="tw:font-semibold">{names[t.side]}</span><span className="tw:break-words">{t.text}</span></> : <span className="tw:col-span-2 tw:break-words">{t.text}</span>}
            </li>
          ))}
        </ol>
      )}
    </section>
  );
}

const STEP = { danger: "tw:bg-[var(--zella-danger-bg)] tw:text-[var(--zella-danger)]", success: "tw:bg-[var(--zella-success-bg)] tw:text-[var(--zella-success)]" };
export function Steps({ steps }) {
  return (
    <ol aria-label="What happened" className="tw:m-0 tw:grid tw:list-none tw:gap-x-4 tw:gap-y-3 tw:p-0 tw:sm:grid-cols-2">
      {steps.map((s, i) => (
        <li key={i} className="tw:flex tw:items-start tw:gap-3">
          <span aria-hidden="true" className={`tw:grid tw:size-9 tw:shrink-0 tw:place-items-center tw:rounded-full ${STEP[s.tone] ?? "tw:bg-secondary"}`}><Icon name={s.icon} size="sm" /></span>
          <span className="tw:min-w-0 tw:text-sm"><span className="tw:block tw:font-medium">{s.what}</span>{s.more && <span className={`tw:line-clamp-3 ${SMALL}`}>{s.more}</span>}</span>
        </li>
      ))}
    </ol>
  );
}
