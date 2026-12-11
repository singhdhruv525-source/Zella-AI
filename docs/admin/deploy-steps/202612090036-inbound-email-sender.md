## Inbound email sender (pull request replacing #209)

`sql/zella_inbound_email_sender.sql` is built, not applied. It changes only how `zella_receive_inbound_email` reads
the From address. Each step needs the owner's approval on its own, with a backup before and proof after (`NN-4`,
`DEC-1`):

1. Read only, before applying: `select md5(pg_get_functiondef('public.zella_receive_inbound_email(text,jsonb)'::regprocedure));`
   must be `1f3faa7e6a9fe868b8fd87c4cf22c880`. Any other value: stop and report (the file refuses anyway).
2. Apply `sql/zella_inbound_email_sender.sql`. Verify: the same query returns `6a50df0218c690b415494d843fbacdcc`.
   No workflow, edge function or web change goes with it. Inbound email is switched off today, so no live email is
   affected until it is switched on.
3. Rollback if needed: `sql/rollback/run.sh sql/rollback/zella_inbound_email_sender_rollback.sql`, connected through PGHOST, PGPORT, PGUSER and PGDATABASE (or `-h`, `-p`, `-U`, `-d` after the file; refuses if the
   function changed since; brings back the loose From parse).
