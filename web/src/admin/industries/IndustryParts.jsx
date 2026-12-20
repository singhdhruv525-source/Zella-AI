// Small shared parts of the Industries pages: an industry's mark (its icon on the Zella Voice palette: D-283, no colour
// per industry) and its status badges, each with a word (UX-14).
import { StatusBadge } from "@/components/zv/StatusBadge.jsx";
import { displayIdentity, industryIcon } from "../spaces/identity.js";
import { statusWords } from "./industries.js";

// a small square with the industry's icon (decorative: the name is written next to it)
export function IndustryMark({ industry, size = 40 }) {
  const id = displayIdentity(industry);
  return (
    <span aria-hidden="true" className="tw:flex tw:shrink-0 tw:items-center tw:justify-center tw:rounded-[var(--zella-radius-control)]"
      style={{ width: size, height: size, background: id.tint, color: id.ink }}>
      <span className="ba-icon sm">{industryIcon(id.art)}</span>
    </span>
  );
}

export function IndustryTags({ industry }) {
  const s = statusWords(industry);
  return (
    <div className="tw:flex tw:flex-wrap tw:gap-1.5">
      <StatusBadge tone={s.tone}>{s.word}</StatusBadge>
      {industry?.is_active === false && <StatusBadge tone="neutral">{statusWordsLaunch(industry)}</StatusBadge>}
      {industry?.regulated === true && <StatusBadge tone="warning">Regulated</StatusBadge>}
      {industry?.sensitive === true && <StatusBadge tone="neutral">Sensitive</StatusBadge>}
    </div>
  );
}
// an industry no longer offered still has a launch status; it shows as a second badge
const statusWordsLaunch = (i) => ({ launched: "Launched", pilot: "Pilot", not_launched: "Not launched" }[i?.launch_state] ?? "Launch status not known");

