-- Read only, counts only (no names, numbers or ids): run on production BEFORE applying sql/zella_calendar_link_guard.sql.
-- The guard stops future member writes; it doesn't review event ids already stored. An appointment's event id counts as
-- matched when a finished calendar sync of that appointment, for the same business, recorded that exact id
-- (zella_finish_calendar_sync writes both). Finished sync rows are never deleted (only pending ones, on disconnect).
-- A count above 0 means a person looks at those appointments; it is not proof of misuse (for example, an event id set
-- before the sync queue existed counts too).
select count(*) as appointments_with_event_id,
       count(*) filter (where not s.matched) as event_ids_not_from_calendar_sync,
       count(distinct a.business_id) filter (where not s.matched) as businesses_with_such_appointments
  from public.appointments a
  cross join lateral (select exists (select 1 from public.calendar_sync_queue q
                        where q.appointment_id = a.id and q.business_id = a.business_id and q.status = 'done'
                          and q.event_id = a.external_event_id) as matched) s
 where a.external_event_id is not null;
