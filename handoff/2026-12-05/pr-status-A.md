# PR closer A: security drafts (5 Dec 2026), reviewer now CodeAnt AI

Main 9156f3f7 (#256 merged) merged into every open branch. Tests on the isolated Postgres only (zca_ databases, all
dropped).

| PR | Head | State | CodeAnt round 1, what changed |
|---|---|---|---|
| 256 | c39ce8eb | MERGED by the owner | no findings |
| 263 | 7cd7bd2c | NEEDS FINAL REVIEW at 7cd7bd2c | business_id direct change refused (md5 c65bb7d1 / 3538d8f4) |
| 266 | 42de945b | NEEDS FINAL REVIEW at 42de945b (base #263) | release race lock, routing guard version check, rollback table check, docs; D-127 recorded |
| 257 | fa675d65 | NEEDS FINAL REVIEW at fa675d65 | Activity total leaves out hidden plan save rows |
| 255 | ee50b953 | NEEDS FINAL REVIEW at ee50b953 | modal remounts per record; PRODUCT wording; archived-target answered |
| 260 | c608b0d1 | NEEDS FINAL REVIEW at c608b0d1 | expiry rechecked after the lock (md5 c1b95472); preflight; race tests |
| 258 | e7196aed | NEEDS FINAL REVIEW at e7196aed | last_error without file paths; "left out for now" wording; screenshots not retaken |
| 261 | 18786288 | NEEDS FINAL REVIEW at 18786288 | clock_timestamp hour (md5 5a6ad3f6); race test answers; idempotent retry answered |
| 262 | 1a430197 | NEEDS FINAL REVIEW at 1a430197 | PRODUCT wording; D-128 recorded; psqlrc answered |
| 264 | e2146e47 | draft, no review | owner question noted in body |
| 252 | 6761071c | draft, no review | - |
| 253 | d95e2795 | draft, no review | owner question noted in body |
| 678 (D-128) | e866ff25 | NEEDS FINAL REVIEW at e866ff25 (draft) | new PR: phone messages linked only on a real match; 21 behavior checks ALL PASSED |
