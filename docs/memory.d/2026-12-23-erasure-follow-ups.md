# 23 Dec 2026: the customer erasure follow-ups and the export file purge, on today's production

- #690, #692, #696, #698 and #700 are rebuilt on main in that order (built, not applied). They go after the tenant isolation files
  `zella_quarantined_events` and `zella_export_list`, whose versions of the shared functions they accept.
- Found while updating them: an erased customer's words stayed in `ai_text_replies` (the handover note and the tool log), a table newer
  than the follow-ups. #698 clears them and cancels a reply still waiting.
- Still open: the old copies `automation_runs_pre_partition`, `notifications_pre_partition` and `audit_logs_pre_partition` keep a customer's
  details after an erasure. They are backups whose removal is its own approved step; remove them before the first real erasure.
- **Lesson:** a new table with a customer's words must be added to the erasure in the same change (PRV-5).
