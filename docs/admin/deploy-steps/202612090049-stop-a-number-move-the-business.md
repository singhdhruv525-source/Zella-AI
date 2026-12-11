## Stop a number move: the business (owner decision D-93, 4 Dec 2026)

`sql/zella_business_number_moves.sql` lets an owner or admin of the business stop a move of its own number until
Zella Voice completes it (M8 "Stop the move"), and makes a new move need consent given after the stop. Each step needs
the owner's approval (`NN-4`):

1. Needs `sql/zella_platform_approvers.sql`, then `sql/zella_number_moves.sql`, applied first. If the M8 email file
   (`sql/zella_email_number_moves.sql`) is applied, it goes before this one: this file then changes its consent note
   check to the same rule the business page uses (CodeAnt on #275, TEN-8; `zella_email_number_move_trg` md5 becomes
   `15bad7b4802312397485e53d1ae23b36`, the old version archived). Applied after this file, the M8 file refuses.
2. Apply `sql/zella_business_number_moves.sql` (read committed; it takes the schema change lock). Verify:
   `select md5(pg_get_functiondef('public.zella_number_move_prepare(uuid,uuid,uuid,text,timestamp with time zone,text)'::regprocedure));`
   is `4d7f021fdbd1f47066300e8941098dfb`, and `select count(*) from public.number_moves where stopped_at is not null;` is 0.
3. Deploy `owner-provision-business` (the admin's words for `CONSENT_BEFORE_STOP`) and the web app (the move card on
   Phone numbers).
4. Rollback if needed: the web app and the function first, then `sql/rollback/zella_business_number_moves_rollback.sql`
   (exact; refused once a business has stopped a move: roll forward; it puts M8's trigger function back as archived,
   only when the archive row is the pair this file made, whole: its stored md5 and the md5 of its text both
   `b44d9626b5121b205e43232d6f5b4a0a`; otherwise `ROLLBACK_DRIFT`, or `ROLLBACK_ARCHIVE_MISSING` without the row).
   Roll this file back before `sql/zella_number_moves.sql` and before `sql/zella_email_number_moves.sql`.
