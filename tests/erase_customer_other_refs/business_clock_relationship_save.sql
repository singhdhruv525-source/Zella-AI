-- Zella Voice test fixture: zella_relationship_save exactly as sql/zella_business_clock.sql (not applied) leaves it, so
-- tests/erase_customer_other_refs/run.sh can check that the D-232 fence accepts that version too (8cc28909); zella_consent_record likewise (00674587).
CREATE OR REPLACE FUNCTION public.zella_relationship_save(p_business_id uuid, p_id uuid, p_customer_id uuid, p_record_id uuid, p_related_customer_id uuid, p_kind text, p_permissions text[], p_valid_until date DEFAULT NULL::date, p_note text DEFAULT NULL::text, p_expected_updated_at timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare cur public.customer_relationships; v_id uuid; v_perms text[] := coalesce((select array_agg(distinct p order by p) from unnest(p_permissions) p), '{}');
begin
  if not public.zella_people_can_edit(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_people_subject_ok(p_business_id, p_customer_id, p_record_id) then raise exception 'NOT_VALID'; end if;
  if p_related_customer_id is null or not exists (select 1 from public.customers c where c.id = p_related_customer_id and c.business_id = p_business_id) then
    raise exception 'NOT_VALID';
  end if;
  if p_related_customer_id = p_customer_id then raise exception 'SAME_PERSON'; end if;
  if length(coalesce(p_note, '')) > 500 then raise exception 'NOTE_TOO_LONG'; end if;
  if p_valid_until is not null and p_valid_until < public.zella_business_today(p_business_id) /* zella_business_clock */  then raise exception 'BAD_DATE'; end if;
  if p_id is null then
    insert into public.customer_relationships (business_id, customer_id, record_id, related_customer_id, kind, permissions, valid_until, note, created_by)
    values (p_business_id, p_customer_id, p_record_id, p_related_customer_id, p_kind, v_perms, p_valid_until, nullif(trim(coalesce(p_note, '')), ''), auth.uid())
    returning id into v_id;
    perform public.zella_people_audit(p_business_id, 'relationship_added', 'customer_relationship', v_id, null,
      jsonb_build_object('kind', p_kind, 'permissions', v_perms, 'customer_id', p_customer_id, 'record_id', p_record_id, 'related_customer_id', p_related_customer_id));
    return v_id;
  end if;
  select * into cur from public.customer_relationships where id = p_id and business_id = p_business_id for update;
  if not found or cur.revoked_at is not null then raise exception 'NOT_FOUND'; end if;
  if cur.customer_id is distinct from p_customer_id or cur.record_id is distinct from p_record_id then raise exception 'NOT_VALID'; end if;
  if p_expected_updated_at is null or cur.updated_at is distinct from p_expected_updated_at then raise exception 'CHANGED'; end if;
  update public.customer_relationships set related_customer_id = p_related_customer_id, kind = p_kind, permissions = v_perms,
         valid_until = p_valid_until, note = nullif(trim(coalesce(p_note, '')), ''), updated_at = clock_timestamp(),   -- a new version every change, even within one transaction
         -- a different person, kind, wider set of permissions or a later (or removed) end date has to be verified again:
         -- extending a link, an expired one included, never restores authority without a fresh verification
         verified_at = case when cur.related_customer_id = p_related_customer_id and cur.kind = p_kind and v_perms <@ cur.permissions and coalesce(p_valid_until, 'infinity'::date) <= coalesce(cur.valid_until, 'infinity'::date) then cur.verified_at end,
         verified_by = case when cur.related_customer_id = p_related_customer_id and cur.kind = p_kind and v_perms <@ cur.permissions and coalesce(p_valid_until, 'infinity'::date) <= coalesce(cur.valid_until, 'infinity'::date) then cur.verified_by end,
         verification_method = case when cur.related_customer_id = p_related_customer_id and cur.kind = p_kind and v_perms <@ cur.permissions and coalesce(p_valid_until, 'infinity'::date) <= coalesce(cur.valid_until, 'infinity'::date) then cur.verification_method end
   where id = p_id;
  perform public.zella_people_audit(p_business_id, 'relationship_updated', 'customer_relationship', p_id,
    jsonb_build_object('kind', cur.kind, 'permissions', cur.permissions, 'related_customer_id', cur.related_customer_id, 'valid_until', cur.valid_until),
    jsonb_build_object('kind', p_kind, 'permissions', v_perms, 'related_customer_id', p_related_customer_id, 'valid_until', p_valid_until));
  return p_id;
end $function$;
CREATE OR REPLACE FUNCTION public.zella_consent_record(p_business_id uuid, p_customer_id uuid, p_record_id uuid, p_kind text, p_status text, p_given_by_customer_id uuid, p_scope text DEFAULT NULL::text, p_expires_at date DEFAULT NULL::date, p_evidence text DEFAULT NULL::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid;
begin
  if not public.zella_people_can_edit(p_business_id) then raise exception 'NOT_ALLOWED'; end if;
  if not public.zella_people_subject_ok(p_business_id, p_customer_id, p_record_id) then raise exception 'NOT_VALID'; end if;
  if p_expires_at is not null and p_expires_at < public.zella_business_today(p_business_id) /* zella_business_clock */  then raise exception 'BAD_DATE'; end if;
  -- only someone who may approve for this subject can give or refuse consent
  if not public.zella_is_authorized(p_business_id, p_customer_id, p_record_id, p_given_by_customer_id, 'approve') then raise exception 'NOT_AUTHORIZED_GIVER'; end if;
  insert into public.customer_consents (business_id, customer_id, record_id, kind, scope, status, given_by_customer_id, expires_at, evidence, recorded_by)
  values (p_business_id, p_customer_id, p_record_id, p_kind, nullif(trim(coalesce(p_scope, '')), ''), p_status, p_given_by_customer_id, p_expires_at,
          nullif(trim(coalesce(p_evidence, '')), ''), auth.uid())
  returning id into v_id;
  perform public.zella_people_audit(p_business_id, 'consent_recorded', 'customer_consent', v_id, null,
    jsonb_build_object('kind', p_kind, 'status', p_status, 'given_by_customer_id', p_given_by_customer_id, 'customer_id', p_customer_id, 'record_id', p_record_id, 'expires_at', p_expires_at));
  return v_id;
end $function$;
