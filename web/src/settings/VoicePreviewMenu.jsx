// The preview line menu under the centred voice card (owner, 21 Dec 2026, like Cartesia's Voice Library): which line
// Play reads (Answering calls by default, Customer service, Booking, Sales, Emergency, After hours) or "Write your own".
// The chosen line shows in quotes with the business's name filled in. custom: "on" lets the person type a line (120
// characters, 5 custom previews a day, counted by the voice-sample function); "soon" shows it as available soon (the
// function on this branch doesn't read your own words yet). VoiceSelect shows it only when given `preview`.
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuRadioGroup, DropdownMenuRadioItem, DropdownMenuSeparator, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";
import { CUSTOM_MAX, CUSTOM_PER_DAY, PREVIEW_LINES, lineLabel, lineText } from "./voicePreview";
import { RECEPTIONIST } from "../receptionistName";

export function VoicePreviewMenu({ line, onLine, custom, onCustom, business, mode = "soon", note }) {
  const own = line === "custom";
  return (
    <div className="zs-vc-preview">
      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <Button variant="outline" size="sm" className="zs-vc-preview-trigger" aria-label={`Preview line: ${lineLabel(line)}`}>
            {lineLabel(line)}
            <svg viewBox="0 0 24 24" width="14" height="14" aria-hidden="true" focusable="false"><path d="M6 9l6 6 6-6" fill="none" stroke="currentColor" strokeWidth="2" strokeLinecap="round" strokeLinejoin="round" /></svg>
          </Button>
        </DropdownMenuTrigger>
        <DropdownMenuContent align="center" className="tw:min-w-[220px]">
          <DropdownMenuRadioGroup value={line} onValueChange={onLine}>
            {PREVIEW_LINES.map((l) => <DropdownMenuRadioItem key={l.key} value={l.key} className="tw:min-h-[var(--zella-tap-min)]">{l.label}</DropdownMenuRadioItem>)}
            <DropdownMenuSeparator />
            <DropdownMenuRadioItem value="custom" className="tw:min-h-[var(--zella-tap-min)]">Write your own</DropdownMenuRadioItem>
          </DropdownMenuRadioGroup>
        </DropdownMenuContent>
      </DropdownMenu>
      {own ? (
        <div className="zs-vc-preview-own">
          <label className="zs-sr-only" htmlFor="zs-vc-own">Your own preview line</label>
          <textarea id="zs-vc-own" rows={2} maxLength={CUSTOM_MAX} value={custom}
            placeholder={`Type a line for ${RECEPTIONIST} to say`} onChange={(e) => onCustom(e.target.value.slice(0, CUSTOM_MAX))} />
          <span className="zs-vc-preview-meta">
            <span>{mode === "on" ? `${CUSTOM_PER_DAY} custom previews a day` : `Playing your own words is available soon. ${CUSTOM_PER_DAY} custom previews a day.`}</span>
            <span aria-live="polite">{custom.length}/{CUSTOM_MAX}</span>
          </span>
        </div>
      ) : (
        <q className="zs-vc-preview-line">{lineText(line, business)}</q>
      )}
      {!own ? <small className="zs-vc-preview-meta">Or write your own: {CUSTOM_PER_DAY} custom previews a day</small> : null}
      {note ? <small className="zs-vc-preview-note" role="status">{note}</small> : null}
    </div>
  );
}
