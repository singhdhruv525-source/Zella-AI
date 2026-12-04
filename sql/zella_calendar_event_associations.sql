-- Clients may book and edit appointments, but the provider association and marker identity
-- belong to the server. Install with the rebuilt Calendar Sync workflow. Owner approval required.
begin;
lock table public.appointments in access exclusive mode;

do $guard$
declare write_acl text;
begin
  if (select md5(string_agg(attname::text, ',' order by attnum))
        from pg_attribute
       where attrelid = 'public.appointments'::regclass and attnum > 0 and not attisdropped)
     is distinct from '5b61ecb90a5586cfd9d8212b0bcb9b83' then
    raise exception 'VERSION_MISMATCH: appointments columns differ';
  end if;
  select md5(string_agg(column_name || ':' || privilege_type || ':' || is_grantable::text, ','
                       order by column_name collate "C", privilege_type collate "C"))
    into write_acl
    from (
      select '' as column_name, g.* from pg_class c cross join lateral aclexplode(c.relacl) g
       where c.oid = 'public.appointments'::regclass
      union all
      select a.attname::text, g.* from pg_attribute a cross join lateral aclexplode(a.attacl) g
       where a.attrelid = 'public.appointments'::regclass and a.attnum > 0 and not a.attisdropped
    ) grants
   where grantee = 'authenticated'::regrole and privilege_type in ('INSERT', 'UPDATE');
  if write_acl is null or write_acl not in ('2ee703578c81cd56718aab9a9949bef0', 'da84c34cdb1518568a138d417a352024') then
    raise exception 'VERSION_MISMATCH: appointments write grants differ';
  end if;
end $guard$;

revoke insert, update on public.appointments from authenticated;
grant insert (
  business_id, customer_id, assigned_to, title, description, appointment_type, status,
  start_time, end_time, timezone, location, meeting_url, reminder_sent, metadata,
  created_at, updated_at, checked_in_at, internal_notes, party_size, staff_id,
  booking_state, hold_expires_at, original_start_time, rescheduled_at, reschedule_count,
  reschedule_requested_by, cancelled_at, cancel_reason, conflict_note, arrived_at,
  in_service_at, attendance_source, attendance_by, attendance_note, record_id,
  record_suggested_id, table_ids, resource_ids, crew_staff_ids
), update (
  customer_id, assigned_to, title, description, appointment_type, status, start_time,
  end_time, timezone, location, meeting_url, reminder_sent, metadata, created_at,
  updated_at, checked_in_at, internal_notes, party_size, staff_id, booking_state,
  hold_expires_at, original_start_time, rescheduled_at, reschedule_count,
  reschedule_requested_by, cancelled_at, cancel_reason, conflict_note, arrived_at,
  in_service_at, attendance_source, attendance_by, attendance_note, record_id,
  record_suggested_id, table_ids, resource_ids, crew_staff_ids
) on public.appointments to authenticated;

do $check$
begin
  if has_column_privilege('authenticated', 'public.appointments', 'external_event_id', 'INSERT, UPDATE')
     or has_column_privilege('authenticated', 'public.appointments', 'id', 'INSERT, UPDATE')
     or has_column_privilege('authenticated', 'public.appointments', 'business_id', 'UPDATE') then
    raise exception 'VERSION_MISMATCH: authenticated still has a protected appointment write grant';
  end if;
end $check$;
commit;
