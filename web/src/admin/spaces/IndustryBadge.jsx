// A business's badge, tinted with its industry's identity: its initials in the industry's ink on its tint.
import { identityOf } from "./identity.js";
import { initialsOf } from "./initials.js";

export default function IndustryBadge({ identity, name }) {
  const id = identityOf({ identity });
  return <span className="sp-badge" style={{ "--ind-tint": id.tint, "--ind-ink": id.ink }} aria-hidden="true">{initialsOf(name)}</span>;
}
