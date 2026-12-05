## What

`NN-12` and `BRD-1` say "Zella Voice", always in full. `docs/ZELLA_PRODUCT_VOICE.md` told writers to say "Couldn't reach Zella", and about 70 lines across 33 docs used a bare "Zella" (or "Zella AI" in titles).

- Every bare "Zella" in running text in `docs/*.md` now reads "Zella Voice" (69 lines changed, 35 files).
- `docs/ZELLA_PRODUCT_VOICE.md` gains one line: the brand is always "Zella Voice" in full, in running sentences too.
- Glossary decisions from the UX writer:
  - **Paused for payment**: a business whose service is stopped because its plan is unpaid (D-63, D-112); a badge says "Paused". Not "Suspended", "Stopped", "Locked" or "Read only". A business can't pause itself (D-25).
  - **Viewer**: the read-only business role. Not "Read only user", "Guest" or "Observer".
  - Added to the `docs/DESIGN_SYSTEM.md` word table and `docs/ZELLA_STATUS_LANGUAGE_GUIDE.md` (roles now list viewer).

## Kept as written, on purpose

- `zella_*` identifiers, the repository name `Zella-AI`, the `X-Zella-Secret` header.
- Live n8n credential and workflow names ("Zella Google mail client", "Zella - Knowledge" and so on): renaming them in docs would make the docs wrong until the live names change.
- Quotes that show the banned wording (the "Don't use" column, "never 'I'm Zella'", the old "Zella AI" name).
- Quoted UI copy in dated audits and the copy changelog (history of what a screen said on that date).
- `PROJECT_STATE.md`: "Trademark check for the name 'Zella'" (about the word itself; the owner's call).

## Found, not changed (code, outside this docs-only PR)

- The server reason "Only messages Zella sent can be retried." is still in `sql/zella_admin_ops.sql` (an applied migration, so it needs a new migration).
- A code comment in `web/src/navigation/AdminPhone.jsx` says "Zella" alone (`BRD-1` covers code comments).
- The Supabase verification-code email template in production may still say "including Zella staff"; `docs/EMAIL_TEMPLATES.md` now says "Zella Voice staff". Changing the live template is an owner action (`NN-4`).

## Impact and rollback

Docs only. No code, migration, workflow or live change. Rollback: revert the commit.

Rules: `NN-12`, `BRD-1`, `BRD-4`, `UX-9`, `NN-11`.

🤖 Generated with [Claude Code](https://claude.com/claude-code)

https://claude.ai/code/session_01MYG5NQqqzuDW5S9qj14eRN
