// A status in a small pill, its tone from the words (blocksLogic.badgeTone) unless given.
import { badgeTone } from "./blocksLogic";

export function StatusBadge({ status, tone, children }) {
  const t = tone ?? badgeTone(status);
  return <span className={`zb-badge zb-badge-${t}`}>{t === "live" && <span className="zb-pulse" aria-hidden="true" />}{children ?? status}</span>;
}
