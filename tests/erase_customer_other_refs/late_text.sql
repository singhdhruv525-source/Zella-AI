-- Zella Voice: the other writers of the charge, relationship and consent families throw an erased customer's free text
-- away (owner decision D-232; found by review on #698, tenant probe C). After the erasure: a payment on the customer's
-- charge (zella_charge_payment_write, the server's money path) is still recorded without its note; the charge's status
-- still changes without its reason (zella_set_charge_status); the customer's relationship and consent can still be
-- revoked (they end a permission; NN-8) without their reason (zella_relationship_revoke, zella_consent_revoke). The
-- neighbour's keep theirs. A consent the erased person GAVE for the neighbour stays (owner, 5 Dec 2026) and still names them as
-- the giver, so a reason typed when it is revoked later could name them: it is thrown away too (CodeAnt on #698, 25 Dec 2026).
-- Isolated test database only (QA-1); fake values; rolled back. Raises TEST_FAIL.
begin;
do $$
declare o uuid := gen_random_uuid(); biz uuid; t uuid; nb uuid; ch uuid; ch2 uuid; est uuid; cs uuid; rel uuid; ncs uuid; gcs uuid; n bigint;
begin
  insert into auth.users (id, email, email_confirmed_at) values (o, 'late-text-' || o || '@example.com', now());
  insert into public.businesses (name, industry_id, is_active) select 'Late text test', id, true from public.industries i order by (to_jsonb(i) ->> 'launch_state' = 'launched') desc nulls last, slug limit 1 returning id into biz;
  insert into public.business_members (business_id, user_id, role, status) values (biz, o, 'owner', 'active');
  insert into public.customers (business_id, first_name, phone) values (biz, 'LATETEXT', '+15555550184') returning id into t;
  insert into public.customers (business_id, first_name, phone) values (biz, 'Neighbour', '+15555550185') returning id into nb;
  insert into public.customer_charges (business_id, kind, amount_minor, currency, status, customer_id) values (biz, 'invoice', 5000, 'USD', 'open', t) returning id into ch;
  insert into public.customer_charges (business_id, kind, amount_minor, currency, status, customer_id) values (biz, 'estimate', 7000, 'USD', 'proposed', t) returning id into est;
  insert into public.customer_charges (business_id, kind, amount_minor, currency, status, customer_id) values (biz, 'invoice', 5000, 'USD', 'open', nb) returning id into ch2;
  insert into public.customer_consents (business_id, customer_id, kind, status, given_by_customer_id) values (biz, t, 'photo_media', 'granted', t) returning id into cs;
  insert into public.customer_consents (business_id, customer_id, kind, status, given_by_customer_id) values (biz, nb, 'photo_media', 'granted', nb) returning id into ncs;
  insert into public.customer_consents (business_id, customer_id, kind, status, given_by_customer_id) values (biz, nb, 'treatment', 'granted', t) returning id into gcs;
  insert into public.customer_relationships (business_id, customer_id, related_customer_id, kind) values (biz, t, nb, 'guardian') returning id into rel;
  perform set_config('request.jwt.claims', json_build_object('sub', o, 'role', 'authenticated', 'aal', 'aal1')::text, true);
  perform public.zella_erase_customer(biz, t);

  perform public.zella_charge_payment_write(null, 'manual', ch, 'payment', 1000, 'cash', 'LATETEXT paid by the erased person', null, null);
  perform public.zella_charge_payment_write(null, 'manual', ch2, 'payment', 1000, 'cash', 'neighbour paid', null, null);
  select count(*) into n from public.customer_charge_payments where charge_id = ch and amount_minor = 1000;
  if n <> 1 then raise exception 'TEST_FAIL the payment on the erased customer''s charge was not recorded (%)', n; end if;
  if exists (select 1 from public.customer_charge_payments where note like 'LATETEXT%') then raise exception 'TEST_FAIL a payment note was written for the erased customer'; end if;
  if not exists (select 1 from public.customer_charge_payments where charge_id = ch2 and note = 'neighbour paid') then raise exception 'TEST_FAIL the neighbour''s payment lost its note'; end if;

  perform public.zella_set_charge_status(est, 'declined', 'LATETEXT declined on the phone');
  if (select status from public.customer_charges where id = est) <> 'declined' then raise exception 'TEST_FAIL the erased customer''s estimate status did not change'; end if;
  if exists (select 1 from public.audit_logs where entity_id = est and new_data::text like '%LATETEXT%') then raise exception 'TEST_FAIL a charge status reason was written for the erased customer'; end if;

  perform public.zella_consent_revoke(cs, 'LATETEXT the erased person called');
  perform public.zella_consent_revoke(ncs, 'neighbour asked');
  if (select revoked_at is null or revoke_reason is not null from public.customer_consents where id = cs) then raise exception 'TEST_FAIL the erased customer''s consent: not revoked, or a reason was written'; end if;
  if (select revoke_reason from public.customer_consents where id = ncs) is distinct from 'neighbour asked' then raise exception 'TEST_FAIL the neighbour''s consent lost its reason'; end if;
  -- the neighbour's consent that the erased person gave: kept by the erasure, still revocable, and no reason kept with it
  if (select revoked_at is not null or given_by_customer_id is distinct from t from public.customer_consents where id = gcs) then raise exception 'TEST_FAIL the consent the erased person gave for the neighbour did not stay as it was'; end if;
  perform public.zella_consent_revoke(gcs, 'LATETEXT the erased giver withdrew it');
  if (select revoked_at is null or revoke_reason is not null from public.customer_consents where id = gcs) then raise exception 'TEST_FAIL the consent the erased person gave: not revoked, or a reason was written'; end if;

  perform public.zella_relationship_revoke(rel, 'LATETEXT no longer allowed');
  if (select revoked_at is null or revoke_reason is not null from public.customer_relationships where id = rel) then raise exception 'TEST_FAIL the erased customer''s relationship: not revoked, or a reason was written'; end if;
end $$;
rollback;
