-- Zella Voice: erasing a customer also ends other customers' links to them (D-139 follow up 4, PRV-5), without changing
-- the other customer's own data: an approval they gave loses its approver, another customer's appointment, charge or
-- plan loses its link to the erased customer's record, and a relationship naming them as the related person is revoked
-- (related_customer_id is NOT NULL, so it can't be emptied; it points at the erased, empty customer row). A consent
-- they gave for someone else stays valid and keeps its pointer to the emptied row (owner decision, 5 Dec 2026).
-- Isolated test database only (QA-1); fake values.
begin;
do $$
declare
  owner_id constant uuid := gen_random_uuid(); staff_id constant uuid := gen_random_uuid();
  biz uuid; other_biz uuid; target uuid; child uuid; neighbour uuid; elsewhere uuid; elsewhere_child uuid;
  t_rec uuid; c_rec uuid; o_rec uuid; rel uuid; ended_rel uuid; n_rel uuid; n_rel_before jsonb; cons uuid; appr uuid; rel_appr uuid; appt uuid; appt_sugg uuid; chg uuid; plan uuid; o_rel uuid; o_appr uuid;
  child_before jsonb; other_rows jsonb; cons_before jsonb;
  who uuid; conv uuid; sms uuid; ai_target uuid; ai_done uuid; ai_child uuid; ai_child_before jsonb;
begin
  insert into public.businesses (name, industry_id, is_active) select 'Other refs test', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
  insert into public.businesses (name, industry_id, is_active) select 'Other refs other', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into other_biz;
  insert into public.crm_record_types (business_id, key, singular, plural, statuses, appointment_link)
    select b, 'vehicle', 'Vehicle', 'Vehicles', '["open", "closed"]'::jsonb, true from unnest(array[biz, other_biz]) b;
  insert into auth.users (id, email, email_confirmed_at) values (owner_id, 'owner@example.com', now()), (staff_id, 'staff@example.com', now());
  insert into public.business_members (business_id, user_id, role, status) values (biz, owner_id, 'owner', 'active'), (biz, staff_id, 'staff', 'active');
  insert into public.customers (business_id, first_name, phone) values (biz, 'TARGETSECRET', '+15555550100') returning id into target;
  insert into public.customers (business_id, first_name, phone, notes) values (biz, 'Child', '+15555550103', 'Child notes') returning id into child;
  insert into public.customers (business_id, first_name, phone) values (biz, 'NEIGHBOURSECRET', '+15555550101') returning id into neighbour;
  insert into public.customers (business_id, first_name, phone) values (other_biz, 'OTHERSECRET', '+15555550102') returning id into elsewhere;
  insert into public.customers (business_id, first_name) values (other_biz, 'Other child') returning id into elsewhere_child;
  insert into public.crm_records (business_id, customer_id, type_key, title, status) values (biz, target, 'vehicle', 'Target car', 'open') returning id into t_rec;
  insert into public.crm_records (business_id, customer_id, type_key, title, status) values (biz, child, 'vehicle', 'Child car', 'open') returning id into c_rec;
  insert into public.crm_records (business_id, customer_id, type_key, title, status) values (other_biz, elsewhere_child, 'vehicle', 'Other car', 'open') returning id into o_rec;
  -- the child's rows that point to the target
  insert into public.customer_relationships (business_id, customer_id, related_customer_id, kind, permissions, note)
    values (biz, child, target, 'parent', '{pickup}', 'Parent, call first') returning id into rel;
  -- one ended by staff long before the erasure, with words about the target: it keeps who ended it and when, loses the
  -- words, and never says the erasure ended it (CodeAnt nitpick on #698)
  insert into public.customer_relationships (business_id, customer_id, related_customer_id, kind, permissions, note, revoked_at, revoked_by, revoke_reason)
    values (biz, child, target, 'parent', '{pickup}', 'Old note', '2026-01-02 03:04:05+00', staff_id, 'TARGETSECRET moved away') returning id into ended_rel;
  -- an unrelated relationship in the same business: the child and the neighbour, not naming the target. It stays as it
  -- is, so a revoke of every relationship in the business fails this flow (CodeAnt nitpick on #698, flow.sql:23)
  insert into public.customer_relationships (business_id, customer_id, related_customer_id, kind, permissions, note)
    values (biz, child, neighbour, 'parent', '{pickup}', 'Neighbour, call first') returning id into n_rel;
  insert into public.customer_consents (business_id, customer_id, kind, status, given_by_customer_id, given_at, evidence)
    values (biz, child, 'treatment', 'granted', target, now(), 'Signed form') returning id into cons;
  insert into public.record_approvals (business_id, record_id, kind, title, status, approver_customer_id, method, decided_at)
    values (biz, c_rec, 'estimate', 'Brake work', 'approved', target, 'phone', now()) returning id into appr;
  -- an approval the target gave through that relationship (both references set)
  insert into public.record_approvals (business_id, record_id, kind, title, status, approver_customer_id, approver_relationship_id, method, decided_at)
    values (biz, c_rec, 'estimate', 'Tyre work', 'approved', target, rel, 'phone', now()) returning id into rel_appr;
  set local session_replication_role = replica;   -- an older link: the child's appointment, charge and plan on the target's car
  insert into public.appointments (business_id, customer_id, title, start_time, end_time, record_id, record_suggested_id)
    values (biz, child, 'Child visit', now() + interval '2 days', now() + interval '2 days' + interval '1 hour', t_rec, t_rec) returning id into appt;
  -- a suggestion only: no linked record, the target's car suggested (CodeAnt on #698)
  insert into public.appointments (business_id, customer_id, title, start_time, end_time, record_id, record_suggested_id)
    values (biz, child, 'Child second visit', now() + interval '3 days', now() + interval '3 days' + interval '1 hour', null, t_rec) returning id into appt_sugg;
  insert into public.customer_charges (business_id, customer_id, kind, amount_minor, currency, status, record_id)
    values (biz, child, 'invoice', 5000, 'USD', 'open', t_rec) returning id into chg;
  insert into public.recurring_plans (business_id, customer_id, record_id, title, frequency, weekday, start_at, starts_on)
    values (biz, child, t_rec, 'Weekly wash', 'weekly', 2, '10:00', current_date) returning id into plan;
  set local session_replication_role = origin;
  -- the same shapes in the other business, pointing at its own customer
  insert into public.customer_relationships (business_id, customer_id, related_customer_id, kind, permissions, note)
    values (other_biz, elsewhere_child, elsewhere, 'parent', '{pickup}', 'Other parent') returning id into o_rel;
  insert into public.record_approvals (business_id, record_id, kind, title, status, approver_customer_id, method, decided_at)
    values (other_biz, o_rec, 'estimate', 'Other work', 'approved', elsewhere, 'phone', now()) returning id into o_appr;
  select to_jsonb(c) into child_before from public.customers c where id = child;
  -- AI text replies: the target's one being written now (claimed) and one already handed over, and the child's waiting one
  set local session_replication_role = replica;
  foreach who in array array[target, child] loop
    insert into public.conversations (business_id, customer_id, channel) values (biz, who, 'sms') returning id into conv;
    insert into public.sms_messages (business_id, customer_id, conversation_id, direction, message_body, from_number, to_number, status)
      values (biz, who, conv, 'inbound', 'AITEXTSECRET question', '+15555550100', '+15555550199', 'received') returning id into sms;
    if who = child then
      insert into public.ai_text_replies (business_id, conversation_id, inbound_sms_id, customer_id, tool_log)
        values (biz, conv, sms, who, '[{"tool": "booking"}]') returning id into ai_child;
    else
      insert into public.ai_text_replies (business_id, conversation_id, inbound_sms_id, customer_id, status, claim_token, claimed_at, claim_expires_at, tool_log)
        values (biz, conv, sms, who, 'claimed', gen_random_uuid(), now(), now() + interval '4 minutes', '[{"args": "AITEXTSECRET"}]') returning id into ai_target;
      insert into public.sms_messages (business_id, customer_id, conversation_id, direction, message_body, from_number, to_number, status)
        values (biz, who, conv, 'inbound', 'AITEXTSECRET again', '+15555550100', '+15555550199', 'received') returning id into sms;
      insert into public.ai_text_replies (business_id, conversation_id, inbound_sms_id, customer_id, status, reason, handover_note, finished_at)
        values (biz, conv, sms, who, 'handed_over', 'angry', 'AITEXTSECRET wants a person', now()) returning id into ai_done;
    end if;
  end loop;
  set local session_replication_role = origin;
  select to_jsonb(x) into ai_child_before from public.ai_text_replies x where id = ai_child;
  select to_jsonb(x) into n_rel_before from public.customer_relationships x where id = n_rel;
  select to_jsonb(c) into cons_before from public.customer_consents c where id = cons;
  select jsonb_build_array((select to_jsonb(x) from public.customer_relationships x where id = o_rel), (select to_jsonb(x) from public.record_approvals x where id = o_appr),
                           (select to_jsonb(x) from public.customers x where id = elsewhere)) into other_rows;

  perform set_config('request.jwt.claims', json_build_object('sub', staff_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  begin
    perform public.zella_erase_customer(biz, target);
    raise exception 'TEST_FAIL: staff erased a customer';
  exception when others then if sqlerrm <> 'NOT_ALLOWED' then raise; end if;
  end;
  perform set_config('request.jwt.claims', json_build_object('sub', owner_id, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  begin
    perform public.zella_erase_customer(biz, elsewhere);
    raise exception 'TEST_FAIL: an owner erased another business''s customer';
  exception when others then if sqlerrm <> 'NOT_FOUND' then raise; end if;
  end;
  if public.zella_erase_customer(biz, target) is distinct from 'erased' then raise exception 'TEST_FAIL: erasure'; end if;

  if exists (select 1 from public.ai_text_replies x where x.id in (ai_target, ai_done) and to_jsonb(x)::text like '%AITEXTSECRET%')
     or not exists (select 1 from public.ai_text_replies where id = ai_target and status = 'cancelled' and claim_token is null and finished_at is not null)
     or not exists (select 1 from public.ai_text_replies where id = ai_done and status = 'handed_over' and reason = 'angry') then
    raise exception 'TEST_FAIL: the erased customer''s AI text replies keep their words or are still waiting';
  end if;
  if (select to_jsonb(x) from public.ai_text_replies x where id = ai_child) is distinct from ai_child_before then
    raise exception 'TEST_FAIL: another customer''s AI text reply changed';
  end if;
  if (select approver_customer_id from public.record_approvals where id = appr) is not null then raise exception 'TEST_FAIL: the approval still names the erased customer'; end if;
  if exists (select 1 from public.record_approvals where id = rel_appr and (approver_customer_id is not null or approver_relationship_id is not null)) then
    raise exception 'TEST_FAIL: the approval given through a relationship still points to the erased customer';
  end if;
  if not exists (select 1 from public.record_approvals where id = rel_appr and status = 'approved' and title = 'Tyre work' and method = 'phone') then
    raise exception 'TEST_FAIL: the approval given through a relationship changed';
  end if;
  if not exists (select 1 from public.record_approvals where id = appr and status = 'approved' and title = 'Brake work' and method = 'phone') then
    raise exception 'TEST_FAIL: the child''s approval itself changed';
  end if;
  if exists (select 1 from public.appointments where id = appt_sugg and record_suggested_id is not null) then
    raise exception 'TEST_FAIL: an appointment that only suggests the erased customer''s record still suggests it';
  end if;
  -- the appointment itself stays, unchanged but for the suggestion: a deleted one would also pass the check above
  -- (CodeAnt on #698)
  if not exists (select 1 from public.appointments where id = appt_sugg and customer_id = child and title = 'Child second visit'
                   and record_id is null and record_suggested_id is null) then
    raise exception 'TEST_FAIL: the appointment that only suggested the erased customer''s record was removed or changed';
  end if;
  if exists (select 1 from public.appointments where id = appt and (record_id is not null or record_suggested_id is not null))
     or exists (select 1 from public.customer_charges where id = chg and record_id is not null)
     or exists (select 1 from public.recurring_plans where id = plan and record_id is not null) then
    raise exception 'TEST_FAIL: another customer''s appointment, charge or plan still links to the erased customer''s record';
  end if;
  if not exists (select 1 from public.appointments where id = appt and customer_id = child and title = 'Child visit')
     or not exists (select 1 from public.customer_charges where id = chg and customer_id = child and amount_minor = 5000)
     or not exists (select 1 from public.recurring_plans where id = plan and customer_id = child and title = 'Weekly wash') then
    raise exception 'TEST_FAIL: the other customer''s appointment, charge or plan changed';
  end if;
  if not exists (select 1 from public.customer_relationships where id = rel and revoked_at is not null and note is null
                   and revoke_reason = 'The related person was erased.' and customer_id = child and kind = 'parent') then
    raise exception 'TEST_FAIL: the relationship naming the erased customer is still active';
  end if;
  if not exists (select 1 from public.customer_relationships where id = ended_rel and revoked_at = '2026-01-02 03:04:05+00' and revoked_by = staff_id
                   and revoke_reason = '[removed]' and note is null) then
    raise exception 'TEST_FAIL: a relationship ended before the erasure: %', (select to_jsonb(x) from public.customer_relationships x where id = ended_rel);
  end if;
  -- a save naming the erased customer says first what is wrong with it: the note, the date, then the erasure
  begin
    perform public.zella_relationship_save(biz, null, child, null, target, 'parent', '{pickup}', null, repeat('x', 501));
    raise exception 'TEST_FAIL: a relationship to an erased customer was saved';
  exception when others then if sqlerrm <> 'NOTE_TOO_LONG' then raise exception 'TEST_FAIL: a note that is too long answers %', sqlerrm; end if; end;
  begin
    perform public.zella_relationship_save(biz, null, child, null, target, 'parent', '{pickup}', current_date - 5, null);
    raise exception 'TEST_FAIL: a relationship to an erased customer was saved';
  exception when others then if sqlerrm <> 'BAD_DATE' then raise exception 'TEST_FAIL: a past date answers %', sqlerrm; end if; end;
  begin
    perform public.zella_relationship_save(biz, null, child, null, target, 'parent', '{pickup}', null, null);
    raise exception 'TEST_FAIL: a relationship to an erased customer was saved';
  exception when others then if sqlerrm <> 'CUSTOMER_ERASED' then raise exception 'TEST_FAIL: a valid save naming an erased customer answers %', sqlerrm; end if; end;
  if (select to_jsonb(x) from public.customer_relationships x where id = n_rel) is distinct from n_rel_before then
    raise exception 'TEST_FAIL: a relationship that does not name the erased customer changed';
  end if;
  if (select to_jsonb(c) from public.customer_consents c where id = cons) is distinct from cons_before then
    raise exception 'TEST_FAIL: the consent the erased customer gave changed';
  end if;
  if (select to_jsonb(c) from public.customers c where id = child) is distinct from child_before then raise exception 'TEST_FAIL: the child''s own row changed'; end if;
  if jsonb_build_array((select to_jsonb(x) from public.customer_relationships x where id = o_rel), (select to_jsonb(x) from public.record_approvals x where id = o_appr),
                       (select to_jsonb(x) from public.customers x where id = elsewhere)) is distinct from other_rows then
    raise exception 'TEST_FAIL: another business''s rows changed';
  end if;
end $$;
rollback;
