# 20 Dec 2026: Block everywhere on a spam incident really blocks (owner)

- **Decision (owner):** "Block everywhere" on an incident in Security and abuse must really block that sender for
  every Zella Voice business, not just open the Rules tab.
- **Built on `claude/security-audit-kit-build` (#893):** `spam_admin_incident_block` in
  `web/supabase/functions/owner-provision-business/platform.ts` (`security.manage`). The page sends only the incident's
  id and a reason, after a confirm. The server reads the full sender, adds the platform block rule (`source`
  incident, `incident_id`) and returns it masked. It is idempotent: a live rule for that sender on that channel or every
  channel is returned as it is, with no second audit row. It is audited as `platform.spam_incident_blocked`, without the
  value. A rule made from an incident shows masked in the Rules list. No schema change: `spam_list_entries` already has
  `source` incident and `incident_id`.
- **Tests:** `owner-provision-business/spam_incident_block_test.ts` (Deno, local) and `web/tests/securityAuditKit.test.mjs`.
  Not live until #893 merges and the edge function is deployed (with the owner's approval).
