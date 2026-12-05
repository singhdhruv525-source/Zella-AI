# Draft PRs #252 to #292: status (second closer, 5 Dec 2026, final)

Ready = no conflict (GitHub "clean"), base correct, own tests and security suite pass on the isolated Postgres, no
review threads (all 41 have 0). The owner marks "Ready for review" and merges. Security suite on main 56814a55: 59 PASS,
ALL PASSED. No draft's base branch has been merged into main yet, so no base change was needed.

| PR | Short title | State | What's left | Next action (whose) |
|---|---|---|---|---|
| 252 | Rollback runner restricted | Ready | - | Mark ready (owner) |
| 253 | Industry rollback keeps sensitive | Ready, test env caveat | 5 + 1 failures that main also has (test template has 19 industries, not 28) | Owner: accept, or provide a 28-industry test copy |
| 254 | contact_window test clock | Ready | - | Mark ready (owner) |
| 255 | Private record assignment (D-91) | Ready (main merged, pushed c6fccde7) | - | Mark ready (owner) |
| 256 | Inbound email sender | Ready (7a1c5fb4) | - | Mark ready (owner) |
| 257 | Billing audit rows | Ready (fcdea7af) | - | Mark ready (owner) |
| 258 | Exports: staff can't download | Ready (c3c7a212) | - | Mark ready (owner) |
| 259 | Docs D-83 to D-87 | Ready (90fc442c) | - | Mark ready (owner) |
| 260 | Owner invitation acceptance | Ready (3a07bf1b) | - | Mark ready (owner) |
| 261 | Offer code attempts | Ready (f1736897) | - | Mark ready (owner) |
| 262 | Caller lead match guard | Ready (f490741e + fix f879828f) | - | Mark ready (owner) |
| 263 | Phone routing identity | Ready (4a41a537) | - | Mark ready (owner) |
| 264 | Industry field privacy | Ready | - | Mark ready (owner) |
| 265 | Plan: Google sign-in | Ready (docs) | - | Mark ready (owner) |
| 266 | Released number moves | BLOCKED: waits for #263 (c9a873da) | - | Owner merges #263 first |
| 267 | Google sign-in 1: database | Ready (a338dbfd) | - | Mark ready (owner) |
| 268 | Google sign-in 2: edge | BLOCKED: waits for #267 (30bd437f) | - | Owner merges #267 first |
| 269 | Export owner delivery | BLOCKED: waits for #258 (4cda50fc) | - | Owner merges #258 first |
| 270 | Google sign-in 3: worker | BLOCKED: waits for #268 (90972ced) | - | after #268 |
| 271 | Google sign-in 4: page | BLOCKED: waits for #270 (3f2381c7) | screenshots not committed | after #270 |
| 272 | Email link paths | Ready (main merged, f2662afa) | - | Mark ready (owner) |
| 273 | Plan: email actions | Ready (docs) | - | Mark ready (owner) |
| 274 | End support access (M14) | BLOCKED: waits for #272 (3fb96ab0) | conflicts with #275/#276 once one merges | after #272; closer re-merges the other two |
| 275 | Stop a number move (M8) | BLOCKED: waits for #272 (b68b88ea) | same | after #272 |
| 276 | Texting Send it again (M10) | BLOCKED: waits for #272 (80182683) | same | after #272 |
| 277 | Texting registration email guard | Ready | - | Mark ready (owner) |
| 278 | One callback per refused transfer | Ready (62b352d7) | - | Mark ready (owner) |
| 279 | Block AI model names | Ready | 31 drafts give warnings (older commits): squash merge | Mark ready (owner) |
| 280 | Port-out plan, limits audit | Ready (docs) | - | Mark ready (owner) |
| 281 | Decision: model name to admins | Ready (docs) | - | Mark ready (owner) |
| 282 | Plan: model per business | Ready (docs) | - | Mark ready (owner) |
| 283 | Export without model name | Ready (0f4064bc) | - | Mark ready (owner) |
| 284 | Release rehearsal | Ready (b81a09f5 + fix b016b621) | full 117-file run not done here (disk) | Mark ready (owner) |
| 285 | Check-ins 1 per visit | Ready (77f29da6) | - | Mark ready (owner) |
| 286 | Callbacks at most 2 attempts | Ready | - | Mark ready (owner) |
| 287 | Calls at the same time | Ready | - | Mark ready (owner) |
| 288 | Pending migrations in order | BLOCKED: waits for #284 (640253b8) | - | Owner merges #284 first |
| 289 | Auto-reload cap from plan | Ready | - | Mark ready (owner) |
| 290 | Architecture: background isolation | Ready (docs) | - | Mark ready (owner) |
| 291 | Receptionist plain apology | Ready (2c7b8751) | - | Mark ready (owner) |
| 292 | Emergency callback late failure | BLOCKED: waits for #278 (71c03ab5) | - | Owner merges #278 first |
