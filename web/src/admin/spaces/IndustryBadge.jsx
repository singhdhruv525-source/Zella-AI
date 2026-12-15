// A business's badge, tinted with its industry's identity: its initials in the industry's ink on its tint.
import { displayIdentity } from "./identity.js";

const initialsOf = (name) => String(name ?? "").trim().split(/\s+/).slice(0, 2).map((w) => w[0] ?? "").join("").toUpperCase() || "?";

export default function IndustryBadge({ identity, name }) {
  const id = displayIdentity({ identity });
  return <span className="sp-badge" style={{ "--ind-tint": id.tint, "--ind-ink": id.ink }} aria-hidden="true">{initialsOf(name)}</span>;
}
