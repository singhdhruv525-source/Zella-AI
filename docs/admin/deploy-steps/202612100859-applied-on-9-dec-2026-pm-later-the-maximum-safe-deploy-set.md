## Applied on 9 Dec 2026 pm, later: the maximum safe deploy set (98 files)

The owner approved all five batches ("Yes, all 5 batches"). 98 files, each the file as on main `b53172dc`, in deploy
order: files 1 to 29 through the migration tool (log 20261209122354 to 20261209132112), files 30 to 98 by the owner in
the Supabase SQL editor (no migration log rows). All are in `sql/MANIFEST` ("max 1" to "max 98") and out of
the deploy order (`docs/admin/deploy-order.d/`); the plan, the apply order, the per-batch md5 lists and every check are in
`docs/archive/admin/handoff/deploy-9dec-max/`. After file 98, production's fingerprint (read only) was 256 groups, 6,530 items,
aggregate `5020a1bb`, equal to the isolated build. No live switch changed; no edge function or workflow deployed. The
other deploy step files still describe each file's step in words; where a step's file is in `sql/MANIFEST`, it is done. 54
files stayed pending, in the deploy order (`docs/admin/deploy-order.d/`), each with the reason it was left out in the plan's section (2).
