-- Zella Voice: a business sees "Zella Voice" on every audit entry a Zella Voice person made, never their name, email or id
-- (owner decision D-363, 23 Dec 2026, "Approve and hide email"; the words of D-184; TEN-6, SUP-1, PRV-1, DB-13).
-- WHY: Settings, Audit history (zella_security_log) hid the person only for platform.business_data_viewed. Support access and every
--   other admin action showed the staff member's own email to the owner and admins, and any member could read audit_logs
--   directly, staff ids, network addresses and details included.
-- THE RULE, once (ARC-7): zella_audit_person says who the person is to the business, zella_audit_by_zella whose entry it is.
--   Never on the business's team: Zella Voice's (as the export's rule, D-185: unknown means Zella Voice).
--   On its team, now or once, and never Zella Voice staff: theirs, shown as before.
--   BOTH on its team and Zella Voice staff, each now or once: HIDDEN unless the entry is clearly a team member's: an action on the
--   list in zella_audit_by_zella, which only a signed-in member can cause, with no mark of ours on it. An admin action added
--   tomorrow, and any action both sides can take, is hidden without anyone remembering it (the test reads every function).
--   So "Zella Voice" can stand on something such a person did as a team member: the safe side of D-363.
--   Not proof of a member: by = 'member' or 'owner' on a location or a support access. Our admin pages call those same functions, and
--   the mark says which right the server found first, not which page they were on.
--   FORMER STAFF: platform_admins may no longer hold them, but the log of their being added or removed does. If that log is itself
--   deleted (a retention run) and the row is gone, nothing says they were staff: then only what is unmistakably an
--   admin's entry is still hidden.
-- WHAT IT CHANGES
--   zella_security_log           who: "Zella Voice" by the rule above
--   zella_location_history       a member of the business gets "Zella Voice" and no user id; Zella Voice admins read it as before
--   zella_automation_history     new: the Automations page's audit trail, by the rule, for any active member (who read it before)
--   audit_logs, support_access_grants   no direct read for signed-in people any more, and no other right (MAINTAIN). The three functions above, the timeline and
--                                zella_support_access_list are how a business reads them. The policies stay
--   zella_export_row_filter      the export leaves out Zella Voice's entries by the same rule (it kept those of someone who is both)
--   zella_export_platform_only   the export leaves out who opened and who ended a support access
-- NO STORED ROW CHANGES: the full identity stays in audit_logs, and Zella Voice admins see it as before (server key).
-- ORDER: the web app first: its Automations page asks zella_automation_history and falls back to the table until this is applied.
--   The page live before it would say its history couldn't load.
-- VERSION GUARD (DB-3): production's versions or this file's; originals in zella_function_archive; the grants exactly as expected.
--   Read committed, the zella_schema_change lock, at most 2 seconds for each table (AI-12). Safe to run twice (DB-2).
-- WHO CAN DO WHAT AFTER: owners and admins read the audit history; active members the automation history; nobody calls the rule.
-- TESTS: tests/support_identity_hidden/run.sh. ROLLBACK: sql/rollback/zella_support_identity_hidden_rollback.sql (exact).
-- Needs the owner's approval before it is applied to production (NN-4).
begin;
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
set local lock_timeout = '2s';
do $$
declare e record; t text; v_applied boolean := to_regprocedure('public.zella_audit_by_zella(text,text,jsonb,text)') is not null; g text;
begin
  if to_regclass('public.zella_function_archive') is null then raise exception 'VERSION_MISMATCH: zella_function_archive is missing'; end if;
  for e in select * from (values
      ('public.zella_audit_by_zella(text,text,jsonb,text)', '9de1a2421fc633594b8413aee37f70e7'),
      ('public.zella_audit_person(uuid,uuid)', '9bf5ae9d996c8f2e23c5a788acd2937f'),
      ('public.zella_automation_history(uuid)', '3c85c6853f9037ecfb679a4643825af2')) v(sig, want) loop
    if to_regprocedure(e.sig) is not null and md5(pg_get_functiondef(to_regprocedure(e.sig))) <> e.want then
      raise exception 'VERSION_MISMATCH: % exists and is not this file''s version', e.sig;
    end if;
  end loop;
  -- the grants: signed-in people read each table as a whole (before this file), or hold nothing on it (after it). Production,
  -- on version 17, also gives them MAINTAIN on audit_logs (vacuum, analyze, reindex, lock), which version 16 doesn't have
  foreach t in array array['public.audit_logs', 'public.support_access_grants'] loop
    if to_regclass(t) is null then raise exception 'VERSION_MISMATCH: % is missing', t; end if;
    select string_agg(coalesce(r.rolname, 'public') || ':' || a.privilege_type || ':' || a.is_grantable, ',' order by a.privilege_type, r.rolname) into g
      from pg_class c, aclexplode(c.relacl) a left join pg_roles r on r.oid = a.grantee
     where c.oid = t::regclass and coalesce(r.rolname, 'public') in ('public', 'anon', 'authenticated');
    if g is distinct from (case when v_applied then null
         when t = 'public.audit_logs' and current_setting('server_version_num')::int >= 170000 then 'authenticated:MAINTAIN:false,authenticated:SELECT:false'
         else 'authenticated:SELECT:false' end)
       or exists (select 1 from pg_attribute x where x.attrelid = t::regclass and x.attacl is not null) then
      raise exception 'VERSION_MISMATCH: the grants on % are not the ones this file was written for (%)', t, g;
    end if;
  end loop;
end $$;

-- who a person is to this business: 'team' (on its team now, or once: the log of their joining outlives a removed row), 'both'
-- (that, and Zella Voice staff now or once: a platform_admins row, or the log of one, which its two audit triggers write), or
-- 'zella' (anyone else: only Zella Voice people act on a business from outside it, as the export's rule says, D-185). NULL for no
-- person: the system
create or replace function public.zella_audit_person(p_business uuid, p_user uuid) returns text
language sql stable security definer set search_path = '' as $f$
  select case when p_user is null then null
    when not (exists (select 1 from public.business_members m where m.business_id = p_business and m.user_id = p_user)
              or exists (select 1 from public.audit_logs j where j.business_id = p_business and j.entity_type = 'business_members'
                           and p_user::text in (j.new_data ->> 'user_id', j.old_data ->> 'user_id'))) then 'zella'
    when exists (select 1 from public.platform_admins z where z.user_id = p_user)
      or exists (select 1 from public.audit_logs j where j.entity_type = 'platform_admin' and j.entity_id = p_user)
      or exists (select 1 from public.audit_logs j where j.entity_type = 'platform_admins'
                   and p_user::text in (j.new_data ->> 'user_id', j.old_data ->> 'user_id')) then 'both'
    else 'team' end
$f$;
revoke all on function public.zella_audit_person(uuid, uuid) from public, anon, authenticated, service_role;
-- the one rule (the head of this file). p_person: zella_audit_person for the entry's business and person. An entry with no person is
-- the system's: false here, shown as Zella Voice's anyway
create or replace function public.zella_audit_by_zella(p_person text, p_action text, p_new jsonb, p_user_agent text) returns boolean
language sql immutable set search_path = '' as $f$
  select case when coalesce(p_person, '') not in ('zella', 'both', 'team') then false when p_person = 'zella' then true
    -- a mark of ours: the entry says the platform or support made it, or it holds a browser (only the admin server function
    -- records one with a person)
    when p_user_agent is not null or coalesce(p_new ->> 'by', '') in ('platform', 'support') then true
    -- both: ours, unless only a signed-in member of the business can have made it. ADD AN ACTION ONLY when no admin function, admin page
    -- or server function writes it (tests/support_identity_hidden/run.sh decides); one left out is hidden, never shown
    when p_person = 'both' then coalesce(p_action, '') <> all (array[
      'assignment_rules.updated',
      'billing.auto_reload_updated', 'billing.autopay_consent', 'billing.extra_line_confirmed', 'billing.extra_line_refreshed',
      'billing.extra_line_retried', 'billing.invoice_pay_started', 'billing.plan_upgrade_confirmed', 'billing.renewal_checkout_started',
      'billing.spend_cap_set', 'billing.usage_preferences_updated', 'booking.book_anyway_off', 'booking.book_anyway_on',
      'business.hours_updated', 'business.logo_updated', 'business.ownership_transfer_accepted', 'business.ownership_transfer_code_sent',
      'business.ownership_transfer_code_wrong', 'business.ownership_transfer_confirmed', 'business.ownership_transfer_requested',
      'business.profile_updated', 'business.terminology_updated',
      'calendar_disconnected', 'call.escalated', 'call.escalation_resolved', 'call.followed_up', 'call.updated',
      'call_insight.accept', 'call_insight.dismiss', 'comms.texting_registration_send_again',
      'consent_recorded', 'consent_revoked', 'customer.added', 'customer.contact_change_approved', 'customer.contact_change_rejected',
      'customer.merged', 'customer_data_exported', 'data_rights_done', 'data_rights_logged', 'data_rights_rejected',
      'draft_dismissed', 'draft_sent', 'google_lead_key_created', 'google_lead_key_revoked',
      'inbox.handover', 'inbox.returned_to_ai', 'inbox.updated', 'integration.off', 'integration.on', 'integration.remove', 'invitation_revoked',
      'job_assigned', 'job_return_booked', 'lead.plan_changed', 'legal.accepted', 'live_notice_cleared', 'live_notice_set',
      'member_offboarded', 'message_policy_changed', 'onboarding.finish_later', 'onboarding.legal_accepted',
      'onboarding.plan_accepted', 'onboarding.resumed', 'onboarding.step_completed',
      'receptionist.fallback_number_set', 'record_workflow_saved', 'recurring_generated', 'recurring_plan_added', 'recurring_plan_updated',
      'relationship_added', 'relationship_revoked', 'relationship_updated',
      'resource_added', 'resource_needs_saved', 'resource_updated', 'review_link_changed', 'spam.list_added', 'spam.list_removed',
      'staff_invited', 'store_disconnected', 'table_combinations_changed', 'tables_changed', 'telephony.number_move_stopped',
      'template.saved', 'website_form.updated'])
    -- team: theirs, except what only an admin can have done (former staff whose own log is gone)
    else coalesce(p_action, '') ~ '^(platform|admin|admins|alert_rule|scheduled_job)[.]'
      or coalesce(p_action, '') ~ '^business[.](viewed|note_|legal_hold_|documents_requested|message_only_|purge|industry_pilot_set|deletion_confirmed|suspended|reactivated)'
      or coalesce(p_action, '') in ('support.access_opened', 'support.access_viewed', 'support.billing_viewed', 'support.contacts_revealed') end
$f$;
revoke all on function public.zella_audit_by_zella(text, text, jsonb, text) from public, anon, authenticated, service_role;

do $do$
declare e record; d text; v_new text;
begin
  for e in select * from (values
    ('public.zella_security_log(uuid,integer,timestamp with time zone)', 'e4fcfaf76e290c84668320badd06680c', '1284c4e9d288558bee8cc674353e84fe',
     $o$'who', case when a.action = 'platform.business_data_viewed' then 'Zella Voice'   /* zella_admin_reads_audited: the team, never a staff member's own email */
               else$o$,
     $n$'who', case when public.zella_audit_by_zella(w.person, a.action, a.new_data, a.user_agent) then 'Zella Voice'   /* zella_support_identity_hidden: D-363, never a staff member's own email */
               else$n$,
     $o$order by created_at desc limit least(greatest(p_limit,1),200)) a), '[]'::jsonb);$o$,
     $n$order by created_at desc limit least(greatest(p_limit,1),200)) a
          cross join lateral (select public.zella_audit_person(p_business_id, a.user_id) as person) w), '[]'::jsonb);$n$),
    ('public.zella_location_history(uuid,integer,timestamp with time zone,uuid)', 'f96704ac8a0364218001aad49b5ef736', 'e57541612776f86fca3d2cbe195a276e',
     $o$declare l public.locations; v_items jsonb; v_last_at timestamptz; v_last_id uuid;$o$,
     $n$declare l public.locations; v_items jsonb; v_last_at timestamptz; v_last_id uuid; v_member boolean;$n$,
     $o$  perform public.zella_location_actor(l.business_id, array['owner', 'admin'], 'businesses.view', null);$o$,
     $n$  -- zella_support_identity_hidden (D-363): a member of the business never gets who at Zella Voice it was; our admins do
  v_member := public.zella_location_actor(l.business_id, array['owner', 'admin'], 'businesses.view', null) ->> 'kind' = 'member';$n$),
    ('public.zella_location_history(uuid,integer,timestamp with time zone,uuid)', null, 'e57541612776f86fca3d2cbe195a276e',
     $o$'action', x.action, 'by_user', x.user_id,$o$,
     $n$'action', x.action, 'by_user', case when not z.hide then x.user_id end,$n$,
     $o$'by_name', nullif(btrim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), ''),
           'by', coalesce(x.new_data ->> 'by', case when x.user_id is null then 'system' end),$o$,
     $n$'by_name', case when z.hide then 'Zella Voice' else nullif(btrim(coalesce(p.first_name, '') || ' ' || coalesce(p.last_name, '')), '') end,
           'by', case when not z.hide then coalesce(x.new_data ->> 'by', case when x.user_id is null then 'system' end) end,$n$),
    ('public.zella_location_history(uuid,integer,timestamp with time zone,uuid)', null, 'e57541612776f86fca3d2cbe195a276e',
     $o$    left join public.profiles p on p.id = x.user_id;$o$,
     $n$    cross join lateral (select v_member and public.zella_audit_by_zella(public.zella_audit_person(l.business_id, x.user_id), x.action, x.new_data, x.user_agent) as hide) z
    left join public.profiles p on p.id = x.user_id;$n$, null, null),
    ('public.zella_export_row_filter(text)', '3dde0fa2f00702645fe80e5a9c0efb9f', 'f036a92b9eb581fa5e28425e43c97694',
     $o$  -- who is, or was, on its team (their joining is itself in the log). Everyone else's are Zella Voice staff's (D-185)
  select case p_table when 'audit_logs' then $q$t.action !~ '^(platform|admin)[._]' and (t.user_id is null
      or exists (select 1 from public.business_members m where m.user_id = t.user_id and m.business_id = t.business_id)
      or exists (select 1 from public.audit_logs j where j.business_id = t.business_id and j.entity_type = 'business_members'
                   and t.user_id::text in (j.new_data ->> 'user_id', j.old_data ->> 'user_id')))$q$ else 'true' end$o$,
     $n$  -- who is, or was, on its team (their joining is itself in the log). Everyone else's are Zella Voice staff's (D-185), and so is
  -- what someone who is both did as Zella Voice (zella_support_identity_hidden: the one rule, D-363)
  select case p_table when 'audit_logs' then $q$t.action !~ '^(platform|admin)[._]' and not public.zella_audit_by_zella(public.zella_audit_person(t.business_id, t.user_id), t.action, t.new_data, t.user_agent)$q$ else 'true' end$n$, null, null),
    ('public.zella_export_platform_only(text)', 'f8098ce2eb4847bec454aa314fce6f31', '18876902050e8b0ea8e5e2747ec8653d',
     $o$            ('billing_plan_changes', 'release_error'))$o$,
     $n$            ('billing_plan_changes', 'release_error'),
            -- zella_support_identity_hidden (D-363): who at Zella Voice opened or ended a support access
            ('support_access_grants', 'opened_by'), ('support_access_grants', 'closed_by'))$n$, null, null)
  ) v(sig, base, want, o1, n1, o2, n2) loop
    if to_regprocedure(e.sig) is null then raise exception 'VERSION_MISMATCH: % is missing', e.sig; end if;
    d := pg_get_functiondef(e.sig::regprocedure);
    if md5(d) = e.want then
      if e.base is not null and not exists (select 1 from public.zella_function_archive a where a.migration = 'zella_support_identity_hidden'
             and a.signature = e.sig and a.definition_md5 = e.base and md5(a.definition) = e.base) then
        raise exception 'VERSION_MISMATCH: % is this file''s version but its original is not archived', e.sig;
      end if;
      continue;
    end if;
    if e.base is not null then
      if md5(d) <> e.base then raise exception 'VERSION_MISMATCH: % is not a version this file was written for (%)', e.sig, md5(d); end if;
      insert into public.zella_function_archive (migration, signature, definition, definition_md5)
      values ('zella_support_identity_hidden', e.sig, d, md5(d)) on conflict (migration, signature) do nothing;
    end if;
    if (length(d) - length(replace(d, e.o1, ''))) / length(e.o1) <> 1
       or (e.o2 is not null and (length(d) - length(replace(d, e.o2, ''))) / length(e.o2) <> 1) then
      raise exception 'VERSION_MISMATCH: % does not hold the text this file edits exactly once', e.sig;
    end if;
    v_new := replace(d, e.o1, e.n1);
    if e.o2 is not null then v_new := replace(v_new, e.o2, e.n2); end if;
    execute v_new;
  end loop;
  for e in select * from (values
      ('public.zella_security_log(uuid,integer,timestamp with time zone)', '1284c4e9d288558bee8cc674353e84fe'), ('public.zella_location_history(uuid,integer,timestamp with time zone,uuid)', 'e57541612776f86fca3d2cbe195a276e'),
      ('public.zella_export_row_filter(text)', 'f036a92b9eb581fa5e28425e43c97694'), ('public.zella_export_platform_only(text)', '18876902050e8b0ea8e5e2747ec8653d')) v(sig, want) loop
    if md5(pg_get_functiondef(e.sig::regprocedure)) <> e.want then raise exception 'VERSION_MISMATCH: % did not edit to this file''s version (%)', e.sig, md5(pg_get_functiondef(e.sig::regprocedure)); end if;
  end loop;
end $do$;

-- the Automations page's audit trail (it read audit_logs directly): the newest 200 changes to the business's automations, for any
-- active member, as before. Only what the page shows: a status before and after, and the member, never a Zella Voice person's id
create or replace function public.zella_automation_history(p_business_id uuid) returns jsonb
language plpgsql stable security definer set search_path = '' as $f$
begin
  if auth.uid() is null or not public.is_business_member(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_mfa_satisfied() then raise exception 'MFA_REQUIRED'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', a.id, 'automation_id', a.entity_id, 'action', a.action, 'at', a.created_at,
      'user_id', case when not z.hide then a.user_id end, 'by_zella', a.user_id is null or z.hide,
      'from', a.old_data ->> 'status', 'to', a.new_data ->> 'status') order by a.created_at desc, a.id)
    from (select * from public.audit_logs l where l.business_id = p_business_id and l.entity_type = 'automation'
           order by l.created_at desc, l.id limit 200) a
    cross join lateral (select public.zella_audit_by_zella(public.zella_audit_person(p_business_id, a.user_id), a.action, a.new_data, a.user_agent) as hide) z), '[]'::jsonb);
end $f$;
revoke all on function public.zella_automation_history(uuid) from public, anon, service_role;
grant execute on function public.zella_automation_history(uuid) to authenticated;

-- all: the read, and on version 17 the MAINTAIN on audit_logs, which a signed-in person has no use for
revoke all on public.audit_logs from authenticated;
revoke all on public.support_access_grants from authenticated;
commit;
