# Failed payment stop R12f: the renewal stop and no packs while paused (#691 rebuilt, 20 Dec 2026)

Two files, each needing the owner's approval (NN-4). While `payment_stop_live` is off, neither stops a business or
refuses anything it does (a dry run, D-125). Applying is a separate matter: the renewal file itself refuses to apply
(`CHECKOUT_MISSING`) until the renewal checkout exists, switch on or off (below).

## `sql/zella_payment_stop_packs.sql` (202612202201): can be applied now

1. Apply at read committed (it refuses otherwise). It needs nothing pending.
2. Check: `select md5(pg_get_functiondef('public.zella_owner_pack_buy(uuid,text,text)'::regprocedure));` is
   `a76d8def5379a38527f019160ad30a3e` and `select md5(pg_get_functiondef('public.zella_billing_maybe_reload(uuid,text)'::regprocedure));`
   is `ad37056b1203609301542ac6284b60d2`.

Rollback: `sql/rollback/zella_payment_stop_packs_rollback.sql` (exact; refuses while `payment_stop_live` is on).

## `sql/zella_payment_stop_renewal.sql` (202612202200): held until the renewal checkout

No stop without a way back (owner, 20 Dec 2026). The file refuses `CHECKOUT_MISSING` until the renewal checkout (D-217,
D-218; its own pull request) has created `public.zella_owner_renewal_checkout(uuid)`.

1. Apply `sql/zella_payment_stop_automations.sql` (202612202000) and `sql/zella_payment_stop_notice.sql` (202612202100),
   then the renewal checkout's file.
2. Apply `sql/zella_payment_stop_renewal.sql` at read committed. It gives up after a 2 second lock wait on
   `payment_stop_events` or `subscriptions`, changing nothing; run it again when calls are quiet.
3. Check: `zella_payment_stop` is `3eaa55d5686219a617a5078946cd11df`, `zella_payment_stop_notify_due` is
   `ed2d075206a9c46faa875a6495781c72`, `zella_payment_stop_state` is `d43eab2108ce50d0392b5a57dc09478d`.

Rollback: `sql/rollback/zella_payment_stop_renewal_rollback.sql` (exact; before the R12e, R12d and R12a rollbacks, which
refuse while it is applied; refuses while `payment_stop_live` is on).
