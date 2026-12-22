# Tenant isolation: the 11 open findings (22 Dec 2026)

- **Built, not applied:** nine files, `zella_quarantined_events`, `zella_inbound_text_binding`, `zella_tenant_writer_links`,
  `zella_tenant_link_arrays`, `zella_invitation_keeps_role`, `zella_store_lookup_log_business`, `zella_export_list`,
  `zella_admin_reads_audited`, `zella_tenant_server_links`. Each applies and rolls back alone, except where `after:` says so.
- **Closed by them:** F-04, F-07, F-09, F-11, F-15, F-16, F-18, F-19, F-20, F-23, and F-10: the proof passes 19 of 19 with them.
  F-10's proof has an explicit list of the 19 columns that can't have a key with the business in it, one reason each.
- **A STOP is never lost.** A text the request names the wrong business for is kept, not refused outright: an error would have
  rolled the STOP back with it. Its opt out counts for the business that owns the number it reached.
- **Kept events hold little and not for long:** no message text, a whole number only for a STOP nobody could record, gone after 90
  days, cleared when the person is erased. `tests/tenant_isolation_fixes/proof_mutations.sh` breaks the fixes in 9 ways and shows the
  proof catches each.
- **Lesson:** a key on (business_id, id) broke the Help chat's own step when a person starts a second application (the chat keeps its
  business, the new application has none), and no suite caught it: before adding one, read who moves each side and when.
- **What a business sees when we look:** "Zella Voice viewed your calls" in its Security log, one entry per staff member and list a day.
- **The three business suite passes again:** its 9 failures were all stale set up (files applied twice, a test voice, an unregistered
  number, the sender setting's new rule), no real gap.
- **The proof's second F-07 case changed form:** it now also passes when the event is quarantined, and then only if the other
  business got nothing and the STOP counted for the right one, once. Before, any answer that wasn't an error failed.
- **`ZTI_FILES="sql/a.sql ..." tests/tenant_isolation/run.sh`** shows what built files close. Without it the proof reads production as
  it is, so its known failures stay until the files are applied.
- **Lesson:** a list made by "every table with a business_id" silently grew when tables were split by month: each partition
  joined the business export beside its parent.
- **Lesson:** a fix built on 5 Dec sat unmerged on a branch while the finding stayed "being built". Check the branches first.
- **Open pull requests that touch the same functions:** #705 (`zella_accept_staff_invitations_v2`), #692 and #700
  (`zella_export_rows`): whichever lands second is rebuilt on the other.
