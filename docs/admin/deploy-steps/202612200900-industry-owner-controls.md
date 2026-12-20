# Deploy steps: industry launch status and safety lines (`sql/zella_industry_owner_controls.sql`)

Owner, 20 Dec 2026 (Industries page in the UI Kit): a Zella Voice owner changes an industry's launch status and its
safety lines from the dashboard, with a reason; every admin with `businesses.view` sees the safety lines.

Each step needs the owner's approval for that step (NN-4). Nothing here sends a message or switches anything on.

1. **Check first (read only):** `select count(*) from public.industries where launch_state is null;` gives 0, and
   `select count(*) from information_schema.columns where table_name = 'industries' and column_name in ('launch_state','regulated');`
   gives 2 (`sql/zella_industry_launch_gate.sql`, applied 15 Dec 2026). Stop if not.
2. **Apply** `sql/zella_industry_owner_controls.sql`. It adds three functions and changes no data. Verify:
   `select md5(pg_get_functiondef('public.zella_admin_industry_status_set(uuid,uuid,text,text,text,boolean)'::regprocedure));`
   gives `235745ff1ddc543b0583438671bb92ae`; the safety lines read `84be2906462891d9fe87303e04474f67`; the save
   `bd092075ca68a154cbb112a7deaef690`.
3. **Deploy** `owner-provision-business` (actions `industry_status_set`, `industry_safety_get`, `industry_safety_save`, and
   the industries list's `launchState`, `regulated` and `safetyLineCount`). Before step 2 the actions answer "This isn't
   installed on the database yet, so nothing was changed." (503) and the list still works.
4. **Web app:** the Industries page shows Change launch status and the safety lines editor to the two owners only.

**What changes for businesses:** a new launch status is read at the next business creation or industry change (the
launch gate); existing businesses keep working whatever the status. New safety lines reach every business of the industry
on its next call. Both are direct (owner, 20 Dec 2026: "Keep direct, with warning").

**Rollback:** `sql/rollback/zella_industry_owner_controls_rollback.sql` drops the three functions; launch states and
safety lines already set, and their audit rows, stay.
