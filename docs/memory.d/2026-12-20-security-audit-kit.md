# Security and abuse and Audit logs in the UI Kit (20 Dec 2026)

The last two admin pages in the old look are rebuilt from the owner approved mock-ups (`web/src/dev/KitSecurityAudit.jsx`).

Owner decisions (20 Dec 2026):

- **Security and abuse has four tabs:** Overview, Incidents, Protection by business, Rules. Rules holds the platform
  defaults, the global block rules and the spam automation. The old tab names (`#policy`, `#automation`) open Rules.
- **Side panels:** an incident (Security and abuse) and an entry (Audit logs) open in a side panel on the right, full
  screen on a phone.
- **System changes hidden by default:** the database trigger's automatic records (`privileged_insert`, `_update`,
  `_delete`) name the table and the fields but not the values. The list and the export leave them out unless "Show
  system changes" is on or that action is chosen (edge `audit_logs` and `audit_export`, `system: true`). Nothing is
  deleted; the export's own audit row records the filter. On production on 20 Dec, 197 of 302 entries were these.
- **Phone filters:** the Audit logs filters fold behind a Filters button that says how many are on.
- **One Save per card:** each platform defaults card (Detection, Risk scores, Alerts and keeping) has its own Reset and
  Save. One server save stays behind them: a card sends the saved policy with only its own fields changed, so two cards
  never overwrite each other's unsaved edits.
- **Empty values:** a small en dash alone (same day's decision); a read that failed says so in words with Try again. These
  pages use a local constant in `web/src/admin/secaudit/parts.jsx` until the shared helper (claude/empty-value-dash) merges.

Also: the raw "Record id" and free text "Record type" fields are gone from Audit logs; the record type is a list in words,
and "Entries for this record" still filters by the record.

Lesson: a source test that checks a whole object (`cardPolicy`) caught a wrong destructuring of the three part POLICY
entries before any screenshot would have shown it.
