// The voices to choose from, each with its sample. The first few, with the chosen one always among them; the rest on request.
import { useEffect, useRef, useState } from "react";
import { cn } from "@/lib/utils";
import { Button } from "@/components/ui/button";
import { Label } from "@/components/ui/label";
import { RadioGroup, RadioGroupItem } from "@/components/ui/radio-group";
import { Spinner } from "@/components/ui/spinner";
import { Icon } from "@/Icon";
import { loadVoiceSample } from "../settings/voiceApi";
import { TINT } from "../tasks/taskLook";

const FIRST = 4, TINTS = ["brand", "info", "success", "warning"];
const NO_SAMPLE = { too_many: "Too many samples at once. Wait a minute, then try again.", not_available: "This sample isn't available yet." };

export function Voices({ voice, value, onChange, disabled, businessId, labelledBy, sample = loadVoiceSample }) {
  const [all, setAll] = useState(false), [playing, setPlaying] = useState(null), [said, setSaid] = useState("");
  const audio = useRef(null), turn = useRef(0);
  useEffect(() => () => { turn.current += 1; audio.current?.pause(); }, []);
  const choices = voice?.choices ?? [], chosen = value || voice?.default_voice_id, found = choices.find((c) => c.id === chosen);
  const first = [...(found && !choices.slice(0, FIRST).includes(found) ? [found] : []), ...choices].slice(0, FIRST), shown = all ? choices : first;

  async function play(id) {
    const mine = ++turn.current; audio.current?.pause(); setSaid("");
    if (playing?.id === id) return setPlaying(null);
    setPlaying({ id, loading: true });
    try {
      const { data, error } = await sample(id, { businessId });
      if (mine !== turn.current) return;
      if (error || !data?.ok || !data.url) throw new Error(data?.error ?? data?.state ?? "");
      audio.current = new Audio(data.url); audio.current.onended = () => { if (mine === turn.current) setPlaying(null); };
      await audio.current.play();
      if (mine === turn.current) setPlaying({ id });
    } catch (e) { if (mine === turn.current) { setPlaying(null); setSaid(NO_SAMPLE[e?.message] ?? "The sample didn't play. Try again."); } }
  }
  if (!choices.length) return <p className="tw:m-0 tw:text-sm tw:text-muted-foreground">No voices to choose from yet. Zella Voice adds them.</p>;
  return (
    <div className="tw:flex tw:flex-col tw:gap-3">
      <RadioGroup value={found?.id ?? ""} onValueChange={onChange} disabled={disabled} aria-labelledby={labelledBy} className="tw:grid tw:gap-3 tw:sm:grid-cols-2">
        {shown.map((v, i) => { const on = playing?.id === v.id; return (
          <div key={v.id} className="tw:flex tw:min-w-0 tw:items-center tw:gap-1 tw:rounded-xl tw:border tw:border-[var(--zella-border-strong)] tw:py-2 tw:ps-4 tw:pe-2 tw:has-data-[state=checked]:border-[var(--zella-live)] tw:has-data-[state=checked]:bg-[var(--zella-primary-soft)]">
            <Label className="tw:flex tw:min-h-12 tw:min-w-0 tw:flex-1 tw:cursor-pointer tw:items-center tw:gap-3 tw:font-normal"><RadioGroupItem value={v.id} />
              <span aria-hidden="true" className={cn("tw:flex tw:size-9 tw:shrink-0 tw:items-center tw:justify-center tw:rounded-full tw:text-sm tw:font-semibold", v === found ? "tw:bg-card" : TINT[TINTS[i % 4]])}>{v.name?.[0]}</span>
              <span className="tw:min-w-0"><span className="tw:block tw:truncate tw:font-semibold">{v.name}</span><span className="tw:block tw:pt-1 tw:text-xs tw:text-muted-foreground">{[v.gender && v.gender[0].toUpperCase() + v.gender.slice(1), v.id === voice.default_voice_id && "Default"].filter(Boolean).join(", ")}</span></span></Label>
            <Button type="button" variant="ghost" size="icon" className="tw:size-11 tw:shrink-0" aria-label={`${on ? "Stop" : "Play"} ${v.name}`} onClick={() => play(v.id)}>{on && playing.loading ? <Spinner /> : <Icon name={on ? "stop" : "play_arrow"} />}</Button>
          </div>); })}
      </RadioGroup>
      {value && !found && <p className="tw:m-0 tw:text-sm tw:text-destructive">The saved voice isn't offered any more. Choose another one.</p>}
      <p role="status" className="tw:m-0 tw:text-sm tw:text-muted-foreground tw:empty:hidden">{said}</p>
      {choices.length > FIRST && <Button type="button" variant="outline" className="tw:min-h-[var(--zella-tap-min)] tw:self-start" aria-expanded={all} onClick={() => setAll(!all)}>{all ? "Show fewer" : `Show all ${choices.length} voices`}</Button>}
    </div>
  );
}
