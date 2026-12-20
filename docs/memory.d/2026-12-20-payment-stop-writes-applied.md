# 20 Dec 2026: the payment stop's write guard applied (#746, owner approved)

`zella_payment_stop_writes`, the final file (md5 `e83b335f`, #874 and #878), pasted by the owner into the SQL editor (no
log row), on the first paste. It carries the owner's answers for the 7 tables added since 8 Dec, all not locked:
`business_messaging_profiles`, `texting_registration_details`, `irs_ein_prefixes`, `business_ai_models`,
`call_recording_optouts`, `call_costs` and `plan_change_verifications`. Checked read only before and after against an
isolated build of the same queue: the guard trigger on 103 tables and its 3 functions (106 objects). `payment_stop_live`
was off before and stays off, so no business's writes change until the owner switches it on (its own approval, two
people). Production and that build then had the same text for all 1,917 public functions (aggregate `7d1e9d5f...`) and
the same fingerprint (7,502 items, lines `d15899f2...`). Other switches unchanged.

Tests (isolated local test database, production with the reminder envelopes): `payment_stop_writes` 70 passed, 0
failed; `tests/lib/live_check.sh` PASS, 256 of 256 groups, 7,502 items.

A table added from now on must be classified in this file's list before its own migration is applied, or the payment
stop rollback and re-run refuse (`VERSION_MISMATCH`), as #874 and #878 did.
