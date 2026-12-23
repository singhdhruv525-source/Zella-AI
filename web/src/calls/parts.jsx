// Small pieces the Calls tabs share.
import { useRef, useState } from "react";
import { Avatar, AvatarFallback } from "@/components/ui/avatar";
import { Button } from "@/components/ui/button";
import { Icon } from "@/Icon";
import { initials } from "../BusinessUI";
import { plural } from "../BusinessShared";
import { placeWords } from "./callWords";

export const FIELD = "tw:flex tw:flex-col tw:gap-2 tw:[&>[data-slot=native-select-wrapper]]:w-full";
export const CARD = "tw:gap-4 tw:py-5";

export function PersonAvatar({ name }) {
  return <Avatar className="tw:size-9" aria-hidden="true"><AvatarFallback>{initials(name)}</AvatarFallback></Avatar>;
}

// One choice out of a few inside a tab ("Waiting" or "Handled"): buttons, so it never looks like a second row of tabs.
export function Choices({ label, value, onChange, options }) {
  return (
    <div role="group" aria-label={label} className="tw:flex tw:flex-wrap tw:gap-1">
      {options.map(([key, text, count]) => (
        <Button key={key} variant={key === value ? "secondary" : "ghost"} aria-pressed={key === value} onClick={() => onChange(key)}>
          {text}{count > 0 && <span className="tw:tabular-nums tw:text-muted-foreground">{count}</span>}
        </Button>
      ))}
    </div>
  );
}

// page is zero based. Nothing to page through: only how many there are.
export function PageRow({ page, total, shown, size, hasNext, busy, onPrev, onNext, noun }) {
  if (page === 0 && !hasNext) return <p className="tw:m-0 tw:border-t tw:border-border tw:px-4 tw:py-3 tw:text-sm tw:text-muted-foreground">{plural(total, noun)}</p>;
  return (
    <nav aria-label="Pages" className="tw:flex tw:flex-wrap tw:items-center tw:justify-between tw:gap-2 tw:border-t tw:border-border tw:px-4 tw:py-2">
      <p className="tw:m-0 tw:text-sm tw:text-muted-foreground" aria-live="polite">Showing {(page * size + 1).toLocaleString("en-US")} to {(page * size + shown).toLocaleString("en-US")} of {total.toLocaleString("en-US")}</p>
      <div className="tw:flex tw:gap-2">
        <Button variant="outline" disabled={page === 0 || busy} onClick={onPrev}>Previous</Button>
        <Button variant="outline" disabled={!hasNext || busy} onClick={onNext}>Next</Button>
      </div>
    </nav>
  );
}

const clock = (s) => `${Math.floor(s / 60)}:${String(Math.floor(s % 60)).padStart(2, "0")}`;

// Nothing is fetched until Play. length: the call's own length, shown until the file says its own.
export function RecordingPlayer({ src, length }) {
  const audio = useRef(null);
  const [playing, setPlaying] = useState(false);
  const [at, setAt] = useState(0);
  const [total, setTotal] = useState(Number(length) || 0);
  const [failed, setFailed] = useState(false);
  const play = () => { setFailed(false); audio.current.play().catch((e) => { if (e.name !== "AbortError") setFailed(true); }); };
  const retry = () => { audio.current.load(); play(); };
  return (
    <div className="tw:flex tw:flex-col tw:gap-2">
      <audio ref={audio} src={src} preload="none" onPlay={() => setPlaying(true)} onPause={() => setPlaying(false)} onEnded={() => setPlaying(false)}
        onTimeUpdate={(e) => setAt(e.currentTarget.currentTime)} onError={() => { setPlaying(false); setFailed(true); }}
        onLoadedMetadata={(e) => { if (Number.isFinite(e.currentTarget.duration)) setTotal(e.currentTarget.duration); }} />
      <div className="tw:flex tw:items-center tw:gap-3">
        <Button size="icon" aria-label={playing ? "Pause the recording" : "Play the recording"} onClick={() => (playing ? audio.current.pause() : play())}><Icon name={playing ? "pause" : "play_arrow"} size="sm" /></Button>
        <input type="range" min="0" max={Math.max(1, Math.floor(total))} step="1" value={Math.min(Math.floor(at), Math.max(1, Math.floor(total)))} disabled={!total} aria-label="Place in the recording"
          aria-valuetext={`${placeWords(at)} of ${placeWords(total)}`} onChange={(e) => { const t = Number(e.target.value); audio.current.currentTime = t; setAt(t); }}
          className="tw:h-[var(--zella-tap-min)] tw:min-w-0 tw:flex-1 tw:cursor-pointer tw:accent-primary tw:outline-none tw:focus-visible:ring-[3px] tw:focus-visible:ring-ring" />
        <span className="tw:text-sm tw:tabular-nums tw:text-muted-foreground">{clock(at)} / {clock(total)}</span>
      </div>
      {failed && <p role="alert" className="tw:m-0 tw:flex tw:flex-wrap tw:items-center tw:gap-2 tw:text-sm tw:text-destructive">The recording couldn't be played.<Button variant="outline" onClick={retry}>Try again</Button></p>}
    </div>
  );
}
