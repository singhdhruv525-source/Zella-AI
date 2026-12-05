# Payments lead 2: state at the owner's stop (5 Dec 2026)

## Pushed heads (git rev-parse origin/<branch>, after git fetch)
| PR | Branch | Head | State |
|---|---|---|---|
| #671 | claude/payment-stop-switch | fa142a921e54a760972b4a60c2d846bf3e4ace6d | lead 1's P1 fix, verified; reply posted |
| #676 | claude/payment-stop-writes | 39643b1e97b92675d1efb72a2c0e74d74bbf6ec1 | #671 merged in; payment_stop 40/0, writes 59/0 |
| #679 | claude/payment-stop-calls | 4dc19c5daf691bf277f43124d506328b52966f82 | #676 merged in; calls 28/0, writes 59/0, stop 40/0 |
| #682 | claude/payment-stop-automations | 4fa918b094c6220ef9ca6737c9887fac860bc70f | engineer 8's eb5868cc + #679 merged in; stop 40, writes 59, calls 28, automations 29, sends 24, all 0 failed |
| #683 | claude/payment-stop-banner | cf2acf0c28f151ae477af5e9b3c18cd993fdd751 | #682 merged in; the six suites above plus notice 30/0, all 0 failed |
| #691 | claude/payment-stop-renewal | d38733bce3e58476ce9094ed41ed1a170cd13112 | D-210 packs commit; renewal 67/0; security 61/0 at this head. **Does NOT yet contain #683's cf2acf0c.** |
| #689 | claude/payments-architecture-v2 | ef9af269658e19ee9ed452875b96e0e4e113dd56 | both P1s fixed (docs); reply posted |
| #699 | claude/billing-stop-words | 4a08c0fb7b756a6bc641b45c2465c1caf5f8f9f1 | P1 fixed (next_payment_attempt); stop_words 35/0; reply posted |

Every worktree under scratchpad/chain (671, 676, 679, 682, 683, 691, 689, 699) is clean and at the head above.
No zpl2_ database is left on the test server.

## Exact next steps
1. In chain/691: `git fetch origin && git checkout --detach origin/claude/payment-stop-renewal && git merge --no-ff --no-commit origin/claude/payment-stop-banner`.
   Expect docs conflicts (SCHEMA_STATUS: `python3 ../rowmerge.py docs/SCHEMA_STATUS.md`, then check the rows like
   the #683 merge; ARCHITECTURE / PRODUCT / MEMORY / DEPLOY_ORDER: keep both, #691's step 5a and 5b after 4a and 5).
   Commit with the two trailers.
2. At that merge, recheck md5 guards (conduct 20): R12f's known versions of zella_payment_stop, _notify_due, _state;
   the packs file's purchase and reload versions. Then run the seven suites (payment_stop, _writes, _calls,
   _automations, _sends, _notice, _renewal) with `bash scratchpad/lead2/suite.sh <wt> <suite> 691`, and security with
   `bash scratchpad/lead2/sec.sh <wt> <log>`. Push only when all are green.
3. Ask the tenant isolation specialist (a1f9b0b5ee7a7d402) for a pass on: #691 (packs, d38733bc, and the merge head),
   #699 4a08c0fb (zella_stripe_payment_problem words), and the merge heads 39643b1e, 4dc19c5d, 4fa918b0, cf2acf0c.
   #671 fa142a92 and #682 eb5868cc content were already passed (eb5868cc by the specialist; fa142a92 changes no function).
4. Post a short merge-up reply on #676, #679, #682, #683, #691 (merge commit and suite counts), with the footer.
5. Send main the final heads (git rev-parse origin/<branch>), then send the final #691 head to engineer 4
   (aae81644a502282c4, #702) and engineer 8 (a9eb4cc365d3f0221, #703 and #708; #708 has local f20419dc to push).
6. Every changed head NEEDS FINAL REVIEW (CodeAnt has not seen: #676 39643b1e, #679 4dc19c5d, #682 4fa918b0, #683
   cf2acf0c, #691 d38733bc, #689 ef9af269, #699 4a08c0fb; #671 fa142a92 also has no CodeAnt answer after it).
7. On hold by main: the resume-checkout design (D-217, D-218). Not started.

## Notes
- Packs file deploy order: after R12f; sql/zella_money_dates.sql, if still unapplied, must go before it (its reload
  guard would refuse afterwards). Written into DEPLOY_ORDER 5b.
- Lead 1's leftover databases are still on the test server (zpay_c671, zpay_c676, zpay_c679, zpay_c682, zpay_c683,
  zpay_r_679, zpay_r_682, zpay_r_683, zpay_top_payment_stop*, about 28 MB each) plus the templates zpay_c671_tpl
  and zpay_ch_tpl (zpay_ch_tpl is the template my runs use). Not dropped: not mine except as offered templates.
- #683 screens need words for payment_stopped and payment_stopped_unconfirmed (main sent that to the UX writer).
