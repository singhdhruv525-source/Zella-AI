// Small pieces the Calendar's parts share.
import { Icon } from "@/Icon";
import { TINT } from "../tasks/taskLook";

export const SMALL = "tw:text-xs tw:text-muted-foreground", H = "tw:min-h-[var(--zella-tap-min)]";
export { TINT };
// how a booking looks by its state: a tint, and the bar on its left edge. The state is always also said in words.
export const LOOK = {
  booked: ["tw:bg-[var(--zella-info-bg)]", "tw:border-l-[var(--zella-info)]"], arrived: ["tw:bg-[var(--zella-success-bg)]", "tw:border-l-[var(--zella-success)]"],
  request: ["tw:bg-[var(--zella-warning-bg)]", "tw:border-l-[var(--zella-warning)]"], done: ["tw:bg-secondary", "tw:border-l-[var(--zella-border-strong)]"],
  cancelled: ["tw:bg-card tw:opacity-80", "tw:border-l-[var(--zella-border)]"],
};
export const STRIPES = { backgroundImage: "repeating-linear-gradient(135deg, var(--zella-border) 0 1px, transparent 1px 9px)" };
export const BySiva = ({ name }) => <span className="tw:inline-flex tw:shrink-0" title={`Booked by ${name}`}><Icon name="record_voice_over" size="sm" /><span className="tw:sr-only">Booked by {name}</span></span>;
