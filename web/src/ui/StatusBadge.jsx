// A status as the approved CRM pill (Pill, BusinessUI.jsx): the word always shows, the tone from the design system's
// badge table (blocksLogic.badgeTone) unless given. Live gets the pill's live dot.
import { Pill } from "../BusinessUI";
import { badgeTone } from "./blocksLogic";

export function StatusBadge({ status, tone, children }) {
  const t = tone ?? badgeTone(status);
  const live = /^live$/i.test(String(status ?? ""));
  return <Pill tone={t} dot={live} pulse={live}>{children ?? status}</Pill>;
}
