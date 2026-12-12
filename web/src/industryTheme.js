// Industry themes in the CRM (owner, 9 Dec 2026): a business's CRM takes its industry's identity, the one definition in
// industries.identity (sql/zella_industry_identity.sql: tint, deep, ink, picture), as CSS variables on the CRM root.
// They colour only identity places (Today's header band and its picture); coral stays for selected or live, midnight
// for actions (docs/DESIGN_SYSTEM.md "Industry themes"). No identity, or one that isn't valid: the neutral identity.
import { DEFAULT_IDENTITY, identityOf } from "./admin/spaces/identity.js";

export function industryTheme(workspace) {
  const id = identityOf({ identity: workspace?.industry_identity });
  return {
    themed: id !== DEFAULT_IDENTITY,
    art: id.art,
    identity: id,
    style: { "--ind-tint": id.tint, "--ind-deep": id.deep, "--ind-ink": id.ink },
  };
}
