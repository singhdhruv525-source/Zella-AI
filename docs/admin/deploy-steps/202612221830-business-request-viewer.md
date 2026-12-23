# A viewer can't send a request to Zella Voice, and none is stored twice (22 Dec 2026)

Needs the owner's approval (NN-4).

1. After `sql/zella_business_request_category.sql` (it refuses otherwise), apply `sql/zella_business_request_viewer.sql` at
   read committed. It replaces one function; no row is changed.
2. Check: `select md5(pg_get_functiondef('public.zella_business_request(uuid,text,text,text,jsonb)'::regprocedure));` is
   `d0d536e074398c1f061244ceb38c4ac5` (before: `ce376822f4c6e37db38e0df02f3f62de`).

Rollback: `sql/rollback/zella_business_request_viewer_rollback.sql` (exact), before `zella_business_request_category`'s.
