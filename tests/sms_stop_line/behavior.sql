-- Every text says how to stop (owner decisions D-245, 6 Dec 2026, and D-250, 7 Dec 2026; COM-7, AI-22): only our exact
-- standard line counts ("Reply STOP to opt out.", or "Responda STOP para cancelar." in Spanish), word for word; a text
-- template is saved without it, and a text without it gets it added where it is read for sending and previewed. Run on an
-- ISOLATED database only, through tests/sms_stop_line/run.sh. Made up data; everything is rolled back.
\set ON_ERROR_STOP on
begin;
create function pg_temp.check(p_ok boolean, p_name text) returns text language plpgsql as $$
begin
  if p_ok is not true then raise exception 'FAILED: %', p_name; end if;
  return 'PASS ' || p_name;
end $$;
-- runs p_sql as p_user (signed in, two step); returns 'ok' or the error
create function pg_temp.as_user(p_user uuid, p_sql text) returns text language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p_user, 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  execute p_sql;
  execute 'reset role';
  return 'ok';
exception when others then
  execute 'reset role';
  return sqlerrm;
end $$;
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('05700000-0000-0000-0000-0000000000a1', 'Stop Line A', 'UTC', true, 'active'),
  ('05700000-0000-0000-0000-0000000000a2', 'Stop Line B', 'UTC', true, 'active');
insert into auth.users (id, email, email_confirmed_at) values
  ('05700000-0000-0000-0000-0000000000e1', 'owner@stopline.test', now()),
  ('05700000-0000-0000-0000-0000000000e9', 'admin@stopline.test', now());
insert into public.profiles (id) values ('05700000-0000-0000-0000-0000000000e1'), ('05700000-0000-0000-0000-0000000000e9') on conflict do nothing;
insert into public.business_members (business_id, user_id, role, status) values
  ('05700000-0000-0000-0000-0000000000a1', '05700000-0000-0000-0000-0000000000e1', 'owner', 'active');
insert into auth.identities (user_id, provider, email, identity_data) values
  ('05700000-0000-0000-0000-0000000000e9', 'email', 'admin@stopline.test', '{"email": "admin@stopline.test", "email_verified": true}');
insert into public.platform_admins (user_id, role, is_active) values ('05700000-0000-0000-0000-0000000000e9', 'zella_owner', true);
-- the inbox day key's secret (owner D-249): an obviously fake value (SEC-4), only inside this rolled back transaction
insert into vault.secrets (name, secret) values ('zella_contact_hash_key', 'test-secret-contact-key');

-- 1. the one rule (owner decision D-250, 7 Dec 2026, replacing detection): only our exact standard line counts, per
--    language, word for word: "Reply STOP to opt out." in English, "Responda STOP para cancelar." in Spanish
select pg_temp.check(public.zella_sms_has_stop_line('See you at 3. Reply STOP to opt out.', 'en-US')
                     and public.zella_sms_has_stop_line('Reply STOP to opt out.', 'en-US')
                     and public.zella_sms_has_stop_line('See you.' || E'\n' || 'Reply STOP to opt out.' || E'\n' || 'Stop Line A', 'en-US')
                     and public.zella_sms_has_stop_line('Hasta pronto. Responda STOP para cancelar.', 'es-US')
                     and public.zella_sms_has_stop_line('Hasta pronto. Reply STOP to opt out.', 'es-US')
                     and public.zella_sms_has_stop_line('Responda STOP para cancelar.', 'en-US'),
                     'the exact standard line is recognized, English or Spanish, whatever the template''s locale (D-250, D-251)');
select pg_temp.check(not public.zella_sms_has_stop_line('You must not text STOP.', 'en-US')
                     and not public.zella_sms_has_stop_line('Don''t reply STOP; contact us', 'en-US')
                     and not public.zella_sms_has_stop_line('Reply STOP to stop.', 'en-US')
                     and not public.zella_sms_has_stop_line('Text STOP to stop these', 'en-US')
                     and not public.zella_sms_has_stop_line('see you. reply stop to opt out.', 'en-US')
                     and not public.zella_sms_has_stop_line('Usted no debe enviar STOP.', 'es-US')
                     and not public.zella_sms_has_stop_line('No responda STOP, llámenos.', 'es-US')
                     and not public.zella_sms_has_stop_line('Responda STOP para parar.', 'es-US')
                     and not public.zella_sms_has_stop_line('Stop by our shop any time!', 'en-US')
                     and not public.zella_sms_has_stop_line('STOP', 'en-US')
                     and not public.zella_sms_has_stop_line(null, 'en-US'),
                     'any other wording is not the line: negated, a business''s own, other case (D-250)');
-- the line counts only as its own sentence (coordinator's ruling on #727, closing the "contains" gap): after the start
-- of the text, a line end, or ". ! ?" and a space; before the end of the text or whitespace. English and Spanish
select pg_temp.check(public.zella_sms_has_stop_line('Thanks! Reply STOP to opt out.', 'en-US')
                     and public.zella_sms_has_stop_line('See you at 3?  Reply STOP to opt out.', 'en-US')
                     and public.zella_sms_has_stop_line('See you at 3' || E'\n' || 'Reply STOP to opt out.', 'en-US')
                     and public.zella_sms_has_stop_line('Reply STOP to opt out.' || E'\n' || 'Bella Salon', 'en-US')
                     and public.zella_sms_has_stop_line('¡Gracias! Responda STOP para cancelar.', 'es-US')
                     and public.zella_sms_has_stop_line('Hasta pronto' || E'\n' || 'Responda STOP para cancelar.', 'es-US'),
                     'the exact line as its own sentence counts: after "!", "?", a line end or the start, English and Spanish');
select pg_temp.check(not public.zella_sms_has_stop_line('Don''t Reply STOP to opt out.', 'en-US')
                     and not public.zella_sms_has_stop_line('Thanks Reply STOP to opt out.', 'en-US')
                     and not public.zella_sms_has_stop_line('Thanks, Reply STOP to opt out.', 'en-US')
                     and not public.zella_sms_has_stop_line('Thanks. Reply STOP to opt out.Bye', 'en-US')
                     and not public.zella_sms_has_stop_line(' Reply STOP to opt out.', 'en-US')
                     and not public.zella_sms_has_stop_line('No Responda STOP para cancelar.', 'es-US')
                     and not public.zella_sms_has_stop_line('Gracias, Responda STOP para cancelar.', 'es-US'),
                     'the exact words inside another sentence don''t count: "Don''t Reply STOP to opt out.", no sentence end before or no space after');
select pg_temp.check(to_regprocedure('public.zella_sms_stop_at(text,boolean)') is null,
                     'the phrase detection and its negation logic are gone (D-250)');

-- 2. a business saving a text template: never refused for a missing line (D-250); the line is added when it is sent
select pg_temp.check(pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       $q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a1', 'zz_must_not', 'sms', 'See you soon. You must not text STOP.')$q$) = 'ok'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       $q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a1', 'zz_dont_reply', 'sms', 'See you soon. Don''t reply STOP; call us.')$q$) = 'ok'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       $q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a1', 'zz_own_line', 'sms', 'See you soon. Reply STOP to stop.')$q$) = 'ok'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       $q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a1', 'zz_no_debe', 'sms', 'Hasta pronto. Usted no debe enviar STOP.', null, 'es-US')$q$) = 'ok'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       $q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a1', 'zz_no_responda', 'sms', 'Hasta pronto. No responda STOP.', null, 'es-US')$q$) = 'ok'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       $q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a1', 'win_back', 'sms', 'We miss you! Stop by soon.')$q$) = 'ok',
                     'a business saves a text without the line (D-250: saves are never refused for it)');
select pg_temp.check((select body from public.message_templates where business_id = '05700000-0000-0000-0000-0000000000a1' and key = 'zz_must_not' and status = 'active')
                       = 'See you soon. You must not text STOP.',
                     'the text is stored as typed, never rewritten');
select pg_temp.check(pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       $q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a1', 'zz_dont_line', 'sms', 'Don''t Reply STOP to opt out.')$q$) = 'ok'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       $q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a1', 'zz_no_line_es', 'sms', 'No Responda STOP para cancelar.', null, 'es-US')$q$) = 'ok'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       $q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a1', 'zz_no_end', 'sms', 'See you at 3')$q$) = 'ok'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       $q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a1', 'zz_own_sentence', 'sms', 'Thanks! Reply STOP to opt out.')$q$) = 'ok',
                     'the ruling''s cases save as typed');
select pg_temp.check((select bool_and(r.body = x.want and public.zella_sms_has_stop_line(r.body, x.loc))
                        from (values ('zz_dont_line', 'en-US', 'Don''t Reply STOP to opt out. Reply STOP to opt out.'),
                                     ('zz_no_line_es', 'es-US', 'No Responda STOP para cancelar. Responda STOP para cancelar.'),
                                     ('zz_no_end', 'en-US', 'See you at 3' || E'\n' || 'Reply STOP to opt out.'),
                                     ('zz_own_sentence', 'en-US', 'Thanks! Reply STOP to opt out.')) x(k, loc, want),
                             lateral public.zella_resolve_template('05700000-0000-0000-0000-0000000000a1', x.k, 'sms', x.loc) r),
                     '"Don''t Reply STOP to opt out." (and the Spanish one) gets the line added; a text with no sentence end gets it on its own line; "Thanks! Reply STOP to opt out." gets no second');
-- each of them is sent and previewed with the exact line added, in its language (D-250)
select pg_temp.check((select bool_and(r.body = x.want)
                        from (values ('zz_must_not', 'en-US', 'See you soon. You must not text STOP. Reply STOP to opt out.'),
                                     ('zz_dont_reply', 'en-US', 'See you soon. Don''t reply STOP; call us. Reply STOP to opt out.'),
                                     ('zz_own_line', 'en-US', 'See you soon. Reply STOP to stop. Reply STOP to opt out.'),
                                     ('zz_no_debe', 'es-US', 'Hasta pronto. Usted no debe enviar STOP. Responda STOP para cancelar.'),
                                     ('zz_no_responda', 'es-US', 'Hasta pronto. No responda STOP. Responda STOP para cancelar.')) x(k, loc, want),
                             lateral public.zella_resolve_template('05700000-0000-0000-0000-0000000000a1', x.k, 'sms', x.loc) r),
                     '"You must not text STOP", "Don''t reply STOP", the Spanish ones and "Reply STOP to stop" are sent with the exact line added');
create function pg_temp.preview_of(p_key text) returns text language plpgsql as $$
declare v text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '05700000-0000-0000-0000-0000000000e1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  v := public.zella_preview_template('05700000-0000-0000-0000-0000000000a1', p_key, 'sms', '{}'::jsonb) ->> 'body';
  execute 'reset role';
  return v;
end $$;
select pg_temp.check(pg_temp.preview_of('zz_must_not') = 'See you soon. You must not text STOP. Reply STOP to opt out.'
                     and pg_temp.preview_of('zz_own_line') = 'See you soon. Reply STOP to stop. Reply STOP to opt out.',
                     'the preview shows the exact line added too');
select pg_temp.check(pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       $q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a1', 'appointment_reminder', 'sms', 'See you soon, {{first_name}}. Reply STOP to opt out.')$q$) = 'ok'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       $q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a1', 'appointment_reminder', 'sms', 'Hasta pronto, {{first_name}}. Responda STOP para cancelar.', null, 'es-US')$q$) = 'ok'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       $q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a1', 'appointment_reminder', 'email', 'See you soon.', 'Your visit')$q$) = 'ok',
                     'with the line it saves (English and Spanish); an email is unaffected');
-- a body that already has the exact line never gets a second one (D-250)
select pg_temp.check((select r.body = 'See you soon, {{first_name}}. Reply STOP to opt out.'
                        from public.zella_resolve_template('05700000-0000-0000-0000-0000000000a1', 'appointment_reminder', 'sms', 'en-US') r)
                     and (select r.body = 'Hasta pronto, {{first_name}}. Responda STOP para cancelar.'
                        from public.zella_resolve_template('05700000-0000-0000-0000-0000000000a1', 'appointment_reminder', 'sms', 'es-US') r),
                     'a text that already has the exact line is sent with it once (English and Spanish)');
-- a manager of business A can't save a template for business B
select pg_temp.check(pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       $q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a2', 'appointment_reminder', 'sms', 'Hi. Reply STOP to opt out.')$q$) = 'NOT_ALLOWED'
                     and not exists (select 1 from public.message_templates where business_id = '05700000-0000-0000-0000-0000000000a2'),
                     'a manager of one business can''t save a template for another');

-- 3. a Zella Voice admin: the save and the create are never refused for a missing line either (D-250), whatever the
--    purpose (the earlier marketing-only refusal is gone too); the line is added when sent
insert into public.message_templates (id, key, channel, purpose, locale, body) values
  ('05700000-0000-0000-0000-0000000000f1', 'zz_stop_service', 'sms', 'transactional', 'en-US', 'Your visit is booked. Reply STOP to opt out.'),
  ('05700000-0000-0000-0000-0000000000f3', 'zz_stop_promo', 'sms', 'marketing', 'en-US', 'Ten percent off this week. Reply STOP to opt out.'),
  ('05700000-0000-0000-0000-0000000000f4', 'zz_stop_other', 'sms', 'transactional', 'en-US', 'Your order is ready. Reply STOP to opt out.');
select pg_temp.check(pg_temp.as_user('05700000-0000-0000-0000-0000000000e9',
                       $q$select public.zella_admin_template_save('05700000-0000-0000-0000-0000000000f4', null, 'Your order is ready, see you soon.', 'test')$q$) = 'ok'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e9',
                       $q$select public.zella_admin_template_save('05700000-0000-0000-0000-0000000000f3', null, 'Ten percent off this week.', 'test')$q$) = 'ok'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e9',
                       $q$select public.zella_admin_template_create('zz_stop_promo', 'sms', null, 'es-US', null, 'Diez por ciento menos esta semana.', 'test')$q$) = 'ok',
                     'an admin saves or creates a text without the line, service or marketing (D-250)');
select pg_temp.check(pg_temp.as_user('05700000-0000-0000-0000-0000000000e9',
                       $q$select public.zella_admin_template_save('05700000-0000-0000-0000-0000000000f1', null, 'Your visit is booked, see you soon. Reply STOP to opt out.', 'test')$q$) = 'ok'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e9',
                       $q$select public.zella_admin_template_create('zz_stop_service', 'sms', null, 'es-US', null, 'Su visita está reservada. Responda STOP para cancelar.', 'test')$q$) = 'ok',
                     'with the line the admin save and create work (English and Spanish)');

-- 4. at sending: a text template on file without the line gets it, in its language, once
insert into public.message_templates (key, channel, purpose, locale, body) values
  ('zz_old_text', 'sms', 'transactional', 'en-US', 'Hi {{first_name}}, we got your message.'),
  ('zz_old_text', 'sms', 'transactional', 'es-US', 'Hola {{first_name}}, recibimos su mensaje.'),
  ('zz_good_text', 'sms', 'transactional', 'en-US', 'Hi {{first_name}}. Reply STOP to opt out.'),
  ('zz_old_text', 'email', 'transactional', 'en-US', 'Hi, we got your message.');
select pg_temp.check((select body = 'Hi {{first_name}}, we got your message. Reply STOP to opt out.' from public.zella_resolve_template('05700000-0000-0000-0000-0000000000a1', 'zz_old_text', 'sms', 'en-US'))
                     and (select body = 'Hola {{first_name}}, recibimos su mensaje. Responda STOP para cancelar.' from public.zella_resolve_template('05700000-0000-0000-0000-0000000000a1', 'zz_old_text', 'sms', 'es-US')),
                     'a text template on file without the line is sent with it, in its language');
select pg_temp.check((select body = 'Hi {{first_name}}. Reply STOP to opt out.' from public.zella_resolve_template('05700000-0000-0000-0000-0000000000a1', 'zz_good_text', 'sms', 'en-US'))
                     and (select body = 'Hi, we got your message.' from public.zella_resolve_template('05700000-0000-0000-0000-0000000000a1', 'zz_old_text', 'email', 'en-US'))
                     and (select body = 'Hi {{first_name}}, we got your message.' from public.message_templates where key = 'zz_old_text' and channel = 'sms' and locale = 'en-US'),
                     'never doubled when present; an email is unchanged; the stored template is not rewritten');
create function pg_temp.preview() returns text language plpgsql as $$
declare v text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '05700000-0000-0000-0000-0000000000e1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  v := public.zella_preview_template('05700000-0000-0000-0000-0000000000a1', 'zz_old_text', 'sms', '{}'::jsonb)::text;
  execute 'reset role';
  return v;
end $$;
select pg_temp.check(pg_temp.preview() like '%Reply STOP to opt out.%',
                     'the preview shows the text as it will be sent');
-- one business's template never changes what another gets
select pg_temp.check((select body = 'See you soon, {{first_name}}. Reply STOP to opt out.' from public.zella_resolve_template('05700000-0000-0000-0000-0000000000a1', 'appointment_reminder', 'sms', 'en-US'))
                     and (select business_id is null from public.zella_resolve_template('05700000-0000-0000-0000-0000000000a2', 'appointment_reminder', 'sms', 'en-US')),
                     'business B never gets business A''s template');
-- 5. a typed inbox reply (owner, D-245 (b)): the line at most once per conversation's number per business per local day,
--    in the business's language, never doubled; member alert texts are untouched
insert into public.customers (id, business_id, first_name, phone) values
  ('05700000-0000-0000-0000-0000000000c1', '05700000-0000-0000-0000-0000000000a1', 'Ana', '+15555550791');
insert into public.conversations (id, business_id, channel, customer_id) values
  ('05700000-0000-0000-0000-0000000000d1', '05700000-0000-0000-0000-0000000000a1', 'sms', '05700000-0000-0000-0000-0000000000c1');
create function pg_temp.reply(p_text text) returns text language sql as $$
  select pg_temp.as_user('05700000-0000-0000-0000-0000000000e1', format('select public.zella_inbox_reply(%L, %L)', '05700000-0000-0000-0000-0000000000d1', p_text));
$$;
create function pg_temp.sent() returns text[] language sql as $$
  select array_agg(message_body order by created_at, message_body) from public.sms_messages
   where conversation_id = '05700000-0000-0000-0000-0000000000d1' and direction = 'outbound';
$$;
-- a day counts as "line given" only once the reply with the line was sent (the coordinator's ruling on #727)
select pg_temp.reply('Thanks, see you at 3.');
select public.zella_update_outbound_sms((select id from public.sms_messages where conversation_id = '05700000-0000-0000-0000-0000000000d1'
                                           and message_body = 'Thanks, see you at 3. Reply STOP to opt out.'), 'sent', 'zz-ext-0', null);
select pg_temp.reply('Also bring your card.');
select pg_temp.check((select pg_temp.sent()) @> array['Thanks, see you at 3. Reply STOP to opt out.', 'Also bring your card.']
                     and cardinality(pg_temp.sent()) = 2,
                     'two inbox replies the same day, the first sent: the line is added to the first only');
select pg_temp.reply('Here is the address. Reply STOP to opt out.');
select pg_temp.check((select pg_temp.sent()) @> array['Here is the address. Reply STOP to opt out.'] and cardinality(pg_temp.sent()) = 3,
                     'a reply that already has the line is never doubled');
-- the business's next local day (the day the first line went out moved back one day)
update public.zella_sms_stop_line_days set local_day = local_day - 1 where business_id = '05700000-0000-0000-0000-0000000000a1';
select pg_temp.reply('Good morning!');
select pg_temp.check((select pg_temp.sent()) @> array['Good morning! Reply STOP to opt out.'],
                     'the next day the line is added again');
-- a typed reply whose own wording isn't the exact line gets the exact line as the day's first reply (D-250)
update public.zella_sms_stop_line_days set local_day = local_day - 1 where business_id = '05700000-0000-0000-0000-0000000000a1';
select pg_temp.reply('Don''t reply STOP, call us.');
select pg_temp.check((select pg_temp.sent()) @> array['Don''t reply STOP, call us. Reply STOP to opt out.'],
                     'a typed "Don''t reply STOP" reply gets the exact line (D-250)');
update public.zella_sms_stop_line_days set local_day = local_day - 1 where business_id = '05700000-0000-0000-0000-0000000000a1';
select pg_temp.reply('See you at 3');
select pg_temp.check((select pg_temp.sent()) @> array['See you at 3' || E'\n' || 'Reply STOP to opt out.'],
                     'a typed reply with no sentence end gets the line on its own line, so it counts');
-- a Spanish-speaking business gets the Spanish line
insert into public.business_languages (business_id, primary_language) values ('05700000-0000-0000-0000-0000000000a1', 'es-US')
  on conflict (business_id) do update set primary_language = 'es-US';
update public.zella_sms_stop_line_days set local_day = local_day - 1 where business_id = '05700000-0000-0000-0000-0000000000a1';
select pg_temp.reply('Hola.');
select pg_temp.check((select pg_temp.sent()) @> array['Hola. Responda STOP para cancelar.'],
                     'in the business''s language');
-- a reply that already carries the line counts for the day too (CodeAnt P2 on #727): a later reply that day doesn't get
-- it again
update public.zella_sms_stop_line_days set local_day = local_day - 1 where business_id = '05700000-0000-0000-0000-0000000000a1';
select pg_temp.reply('Hola de nuevo. Responda STOP para cancelar.');
select public.zella_update_outbound_sms((select id from public.sms_messages where conversation_id = '05700000-0000-0000-0000-0000000000d1'
                                           and message_body = 'Hola de nuevo. Responda STOP para cancelar.'), 'sent', 'zz-ext-00', null);
select pg_temp.reply('Hasta luego.');
select pg_temp.check((select pg_temp.sent()) @> array['Hola de nuevo. Responda STOP para cancelar.', 'Hasta luego.']
                     and not ((select pg_temp.sent()) @> array['Hasta luego. Responda STOP para cancelar.']),
                     'a reply that already has the line, once sent, counts for the day: the next reply that day is sent as typed');
-- a text that carried the line and then failed (or was blocked) never reached the customer, so it doesn't count for the
-- day (CodeAnt P2 on #727): the next reply that day carries the line
update public.zella_sms_stop_line_days set local_day = local_day - 1 where business_id = '05700000-0000-0000-0000-0000000000a1';
select pg_temp.reply('Primero.');
select public.zella_update_outbound_sms((select id from public.sms_messages where conversation_id = '05700000-0000-0000-0000-0000000000d1'
                                           and message_body = 'Primero. Responda STOP para cancelar.'), 'failed', null, 'test: carrier refused');
select pg_temp.reply('Segundo.');
select pg_temp.check((select pg_temp.sent()) @> array['Segundo. Responda STOP para cancelar.'],
                     'the day''s first reply carried the line and failed: the next reply that day carries the line');
-- one that went out still counts: the reply after a sent one is as typed
select public.zella_update_outbound_sms((select id from public.sms_messages where conversation_id = '05700000-0000-0000-0000-0000000000d1'
                                           and message_body = 'Segundo. Responda STOP para cancelar.'), 'sent', 'zz-ext-1', null);
select pg_temp.reply('Tercero.');
select pg_temp.check((select pg_temp.sent()) @> array['Tercero.'],
                     'after the line went out, the next reply that day is sent as typed');
-- a dry run (texting off) was never sent either (senior review on #727): any status but queued, sent or delivered
-- releases the day, so a status added later fails safe
update public.zella_sms_stop_line_days set local_day = local_day - 1 where business_id = '05700000-0000-0000-0000-0000000000a1';
select pg_temp.reply('Cuarto.');
update public.sms_messages set status = 'dry_run' where conversation_id = '05700000-0000-0000-0000-0000000000d1' and message_body = 'Cuarto. Responda STOP para cancelar.';
select pg_temp.reply('Quinto.');
select pg_temp.check((select pg_temp.sent()) @> array['Quinto. Responda STOP para cancelar.'],
                     'the day''s first reply carried the line as a dry run: the next reply that day carries the line');
-- only the reply that reserved the day releases it (CodeAnt P2 on #727, coordinator's ruling (a)): the day row names
-- that reply's message. Reply 1 carries the line and is sent; reply 2 already carries the line and fails; reply 3 gets
-- no second line that day
update public.zella_sms_stop_line_days set local_day = local_day - 1 where business_id = '05700000-0000-0000-0000-0000000000a1';
select pg_temp.reply('Reserva uno.');
select public.zella_update_outbound_sms((select id from public.sms_messages where conversation_id = '05700000-0000-0000-0000-0000000000d1'
                                           and message_body = 'Reserva uno. Responda STOP para cancelar.'), 'sent', 'zz-ext-2', null);
select pg_temp.reply('Reserva dos. Responda STOP para cancelar.');
select public.zella_update_outbound_sms((select id from public.sms_messages where conversation_id = '05700000-0000-0000-0000-0000000000d1'
                                           and message_body = 'Reserva dos. Responda STOP para cancelar.'), 'failed', null, 'test: carrier refused');
select pg_temp.reply('Reserva tres.');
select pg_temp.check((select pg_temp.sent()) @> array['Reserva uno. Responda STOP para cancelar.', 'Reserva tres.']
                     and not ((select pg_temp.sent()) @> array['Reserva tres. Responda STOP para cancelar.'])
                     and exists (select 1 from public.zella_sms_stop_line_days d join public.sms_messages m on m.id = d.message_id
                                  where d.business_id = '05700000-0000-0000-0000-0000000000a1' and d.local_day = current_date
                                    and m.message_body = 'Reserva uno. Responda STOP para cancelar.'),
                     'a later reply that already carried the line and failed releases nothing: the day stays with the reply that reserved it');
-- the release never depends on the key (COM-7; coordinator's ruling): it matches the day row by business and message
-- only, so a secret changed between the reply that reserved the day and its failure still releases it. Here the secret
-- changes, the reply fails, the secret goes back: the next reply that day still carries the line
update public.zella_sms_stop_line_days set local_day = local_day - 1 where business_id = '05700000-0000-0000-0000-0000000000a1';
select pg_temp.reply('Clave uno.');
update vault.secrets set secret = 'test-secret-contact-key-rotated' where name = 'zella_contact_hash_key';
select public.zella_update_outbound_sms((select id from public.sms_messages where conversation_id = '05700000-0000-0000-0000-0000000000d1'
                                           and message_body = 'Clave uno. Responda STOP para cancelar.'), 'failed', null, 'test: carrier refused');
update vault.secrets set secret = 'test-secret-contact-key' where name = 'zella_contact_hash_key';
select pg_temp.reply('Clave dos.');
select pg_temp.check((select pg_temp.sent()) @> array['Clave dos. Responda STOP para cancelar.']
                     and not exists (select 1 from pg_proc where oid = 'public.zella_sms_stop_line_release_trg()'::regprocedure
                                       and prosrc ~ 'zella_contact_key|decrypted_secrets'),
                     'a reply that reserved the day and failed releases it even when the secret changed in between (released by message, never by key; no direct vault read)');
-- a day row can only name a message of its own business (TEN-5, coordinator's ruling): the foreign key is
-- (business_id, message_id) to sms_messages (business_id, id)
-- to B's own customer with that number (the dispatch destination rule, applied 8 Dec 2026)
insert into public.customers (id, business_id, first_name, phone) values
  ('05700000-0000-0000-0000-0000000000cb', '05700000-0000-0000-0000-0000000000a2', 'Bea', '+15555550798');
insert into public.sms_messages (id, business_id, customer_id, direction, status, to_number, message_body) values
  ('05700000-0000-0000-0000-0000000000f2', '05700000-0000-0000-0000-0000000000a2', '05700000-0000-0000-0000-0000000000cb', 'outbound', 'sent', '+15555550798', 'B''s text. Reply STOP to opt out.');
create function pg_temp.day_err(p_business uuid, p_message uuid) returns text language plpgsql as $$
begin
  insert into public.zella_sms_stop_line_days (business_id, number_hash, local_day, message_id) values (p_business, 'zz-cross', current_date + 10, p_message);
  delete from public.zella_sms_stop_line_days where number_hash = 'zz-cross';
  return 'ok';
exception when others then return sqlstate;
end $$;
revoke execute on function pg_temp.day_err(uuid, uuid) from public;   -- a test helper, never a member's function
select pg_temp.check(pg_temp.day_err('05700000-0000-0000-0000-0000000000a1', '05700000-0000-0000-0000-0000000000f2') = '23503'
                     and pg_temp.day_err('05700000-0000-0000-0000-0000000000a2', '05700000-0000-0000-0000-0000000000f2') = 'ok'
                     and exists (select 1 from pg_constraint where conrelid = 'public.zella_sms_stop_line_days'::regclass and contype = 'f'
                                   and pg_get_constraintdef(oid) like 'FOREIGN KEY (business_id, message_id) REFERENCES %sms_messages(business_id, id)%'),
                     'a day row can''t name another business''s message (foreign key with business_id)');
-- only what's needed is kept (PRV-4, PRV-5, SCL-3): no phone number, only a keyed hash with the business; and days older
-- than two are purged when the business next writes
select pg_temp.check(not exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'zella_sms_stop_line_days'
                                   and column_name ~ 'phone|digits|number' and column_name <> 'number_hash')
                     and not exists (select 1 from public.zella_sms_stop_line_days where number_hash like '%5555550791%')
                     and (select bool_and(length(number_hash) = 64) from public.zella_sms_stop_line_days),
                     'no phone number is stored, only a keyed hash of it and the business');
insert into public.zella_sms_stop_line_days (business_id, number_hash, local_day) values
  ('05700000-0000-0000-0000-0000000000a1', 'zz-old', current_date - 5);
update public.zella_sms_stop_line_days set local_day = local_day - 1 where business_id = '05700000-0000-0000-0000-0000000000a1' and number_hash <> 'zz-old';
select pg_temp.reply('One more.');
select pg_temp.check(not exists (select 1 from public.zella_sms_stop_line_days where business_id = '05700000-0000-0000-0000-0000000000a1' and local_day < current_date - 2),
                     'days older than two are gone after the business''s next reply');
select pg_temp.check(not exists (select 1 from public.zella_sms_stop_line_days where business_id = '05700000-0000-0000-0000-0000000000a2'),
                     'one business''s replies never count for another''s');
-- the day is per full number (CodeAnt P2 on #727): two numbers that share their last ten digits (+1 555 555 0794 and
-- +44 5555 550794) are two customers, and each gets the line on its first reply of the day
insert into public.customers (id, business_id, first_name, phone) values
  ('05700000-0000-0000-0000-0000000000c3', '05700000-0000-0000-0000-0000000000a1', 'Uno', '+15555550794'),
  ('05700000-0000-0000-0000-0000000000c4', '05700000-0000-0000-0000-0000000000a1', 'Dos', '+445555550794');
insert into public.conversations (id, business_id, channel, customer_id) values
  ('05700000-0000-0000-0000-0000000000d3', '05700000-0000-0000-0000-0000000000a1', 'sms', '05700000-0000-0000-0000-0000000000c3'),
  ('05700000-0000-0000-0000-0000000000d4', '05700000-0000-0000-0000-0000000000a1', 'sms', '05700000-0000-0000-0000-0000000000c4');
select pg_temp.as_user('05700000-0000-0000-0000-0000000000e1', format('select public.zella_inbox_reply(%L, %L)', '05700000-0000-0000-0000-0000000000d3', 'Hola uno.')),
       pg_temp.as_user('05700000-0000-0000-0000-0000000000e1', format('select public.zella_inbox_reply(%L, %L)', '05700000-0000-0000-0000-0000000000d4', 'Hola dos.'));
select pg_temp.check((select count(*) from public.sms_messages where conversation_id in ('05700000-0000-0000-0000-0000000000d3', '05700000-0000-0000-0000-0000000000d4')
                        and message_body like '%Responda STOP para cancelar.') = 2,
                     'two numbers that share their last ten digits each get the line on their first reply of the day');
-- 5b. the day key is a keyed hash (owner D-249; CodeAnt on #727; PRV-4, PRV-5): the business id is not secret and
--     numbers are few, so a plain sha256 of the two could be reversed by guessing. The stored key is the HMAC-SHA256 of
--     "<business id>:<all the digits>" keyed with the vault secret, never the plain sha256
select pg_temp.check(exists (select 1 from public.zella_sms_stop_line_days where business_id = '05700000-0000-0000-0000-0000000000a1'
                               and number_hash = encode(extensions.hmac(convert_to('05700000-0000-0000-0000-0000000000a1:15555550791', 'UTF8'),
                                                                        convert_to('test-secret-contact-key', 'UTF8'), 'sha256'), 'hex'))
                     and not exists (select 1 from public.zella_sms_stop_line_days
                                      where number_hash in (encode(sha256(convert_to('05700000-0000-0000-0000-0000000000a1:15555550791', 'UTF8')), 'hex'),
                                                            encode(sha256(convert_to('05700000-0000-0000-0000-0000000000a1:+15555550791', 'UTF8')), 'hex'))),
                     'the stored day key is the HMAC keyed with the vault secret, not the plain sha256 of business and number');
select pg_temp.check(public.zella_sms_stop_line_key('05700000-0000-0000-0000-0000000000a1', '+1 (555) 555-0791')
                       = public.zella_sms_stop_line_key('05700000-0000-0000-0000-0000000000a1', '5555550791')
                     and public.zella_sms_stop_line_key('05700000-0000-0000-0000-0000000000a1', '+15555550791')
                       = public.zella_contact_key('05700000-0000-0000-0000-0000000000a1', '15555550791')
                     and exists (select 1 from public.zella_sms_stop_line_days where business_id = '05700000-0000-0000-0000-0000000000a1'
                                   and number_hash = public.zella_sms_stop_line_key('05700000-0000-0000-0000-0000000000a1', '+15555550791')),
                     'the same number keeps the same key, however it is written');
select pg_temp.check(public.zella_sms_stop_line_key('05700000-0000-0000-0000-0000000000a2', '+15555550791')
                       <> public.zella_sms_stop_line_key('05700000-0000-0000-0000-0000000000a1', '+15555550791')
                     and public.zella_sms_stop_line_key('05700000-0000-0000-0000-0000000000a2', '+15555550791') is not null,
                     'another business gets a different key for the same number');
-- no key configured (missing or empty): every reply carries the line and no day is written (fails safe; COM-7, NN-8)
insert into public.customers (id, business_id, first_name, phone) values
  ('05700000-0000-0000-0000-0000000000c5', '05700000-0000-0000-0000-0000000000a1', 'Cinco', '+15555550795');
insert into public.conversations (id, business_id, channel, customer_id) values
  ('05700000-0000-0000-0000-0000000000d5', '05700000-0000-0000-0000-0000000000a1', 'sms', '05700000-0000-0000-0000-0000000000c5');
create function pg_temp.reply5(p_text text) returns text language sql as $$
  select pg_temp.as_user('05700000-0000-0000-0000-0000000000e1', format('select public.zella_inbox_reply(%L, %L)', '05700000-0000-0000-0000-0000000000d5', p_text));
$$;
create temp table zz_days_before as select * from public.zella_sms_stop_line_days;
delete from vault.secrets where name = 'zella_contact_hash_key';
select pg_temp.reply5('Sin clave uno.'), pg_temp.reply5('Sin clave dos.');
insert into vault.secrets (name, secret) values ('zella_contact_hash_key', '');
select pg_temp.reply5('Clave vacia.');
select pg_temp.check(public.zella_contact_key('05700000-0000-0000-0000-0000000000a1', '15555550795') is null
                     and public.zella_sms_stop_line_key('05700000-0000-0000-0000-0000000000a1', '+15555550795') is null
                     and (select count(*) from public.sms_messages where conversation_id = '05700000-0000-0000-0000-0000000000d5'
                            and message_body like '%Responda STOP para cancelar.') = 3
                     and (select count(*) from public.sms_messages where conversation_id = '05700000-0000-0000-0000-0000000000d5') = 3
                     and not exists (select * from public.zella_sms_stop_line_days except select * from zz_days_before),
                     'no key configured (missing or empty): every reply carries the line and no day is recorded, never an unkeyed hash');
update vault.secrets set secret = 'test-secret-contact-key' where name = 'zella_contact_hash_key';
-- nothing a member can run reveals the key or the hash (SEC-7, PRV-4): the helpers and the day table are refused, no
-- function a member may run reads the secret, and the one that writes the day (zella_inbox_reply) answers only
-- 'queued'
select pg_temp.check(pg_temp.as_user('05700000-0000-0000-0000-0000000000e1', 'select public.zella_contact_key(''05700000-0000-0000-0000-0000000000a1'', ''15555550791'')') like 'permission denied%'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e1', 'select public.zella_sms_stop_line_key(''05700000-0000-0000-0000-0000000000a1'', ''+15555550791'')') like 'permission denied%'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e1', 'select count(*) from public.zella_sms_stop_line_days') like 'permission denied%'
                     and not exists (select 1 from pg_proc p
                                      where (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))
                                        and p.prosrc ~ 'zella_contact_hash_key|decrypted_secrets')
                     and (select array_agg(p.proname::text order by p.proname) from pg_proc p
                           where (has_function_privilege('anon', p.oid, 'execute') or has_function_privilege('authenticated', p.oid, 'execute'))
                             -- zella_ai_texting moved the day's writing into zella_sms_queue_reply (server only), which
                             -- zella_inbox_reply calls: a member reaches it only through zella_inbox_reply, as before
                             and p.prosrc ~ 'zella_sms_stop_line_key|zella_sms_stop_line_days|zella_sms_queue_reply') = array['zella_inbox_reply']
                     and pg_get_function_result('public.zella_inbox_reply(uuid,text,text)'::regprocedure) = 'text'
                     and pg_temp.as_user('05700000-0000-0000-0000-0000000000e1', 'select set_config(''zz.reply'', public.zella_inbox_reply(''05700000-0000-0000-0000-0000000000d1'', ''Answer check.''), true)') = 'ok'
                     and current_setting('zz.reply') = 'queued',
                     'no function a member can run returns the key or the hash');
-- 6. the line always fits (CodeAnt P2 on #727): a text is at most 1600 characters, and the line is never cut off
-- a template on file at 1600 characters without the line: its own text is shortened (with an ellipsis) so text and line
-- fit in 1600, and it still ends with the line
insert into public.message_templates (key, channel, purpose, locale, body) values ('zz_long_text', 'sms', 'transactional', 'en-US', repeat('a', 1600));
-- (the template is read with the line added, zella_resolve_template; it is fitted once rendered, as the preview shows
-- and zella_prepare_sms sends: CodeAnt P2 on #727)
select pg_temp.check((select body = repeat('a', 1600) || E'\n' || 'Reply STOP to opt out.'
                        from public.zella_resolve_template('05700000-0000-0000-0000-0000000000a1', 'zz_long_text', 'sms', 'en-US'))
                     and (select length(v ->> 'body') <= 1600 and (v ->> 'body') like '%...' || ' Reply STOP to opt out.' and (v ->> 'body') like 'aaaa%'
                          and (v ->> 'body') ~ '^[ -~]*$'
                        from (select public.zella_preview_template('05700000-0000-0000-0000-0000000000a1', 'zz_long_text', 'sms', '{}'::jsonb) as v) w),
                     'a 1600 character template is sent at 1600 or less, shortened with three dots, still ends with the line, and gains no character outside the GSM alphabet');
-- the outbound log keeps at most 1600 characters: never by cutting the line off the end
-- to A's own customer with that number (the dispatch destination rule, applied 8 Dec 2026)
insert into public.customers (id, business_id, first_name, phone) values
  ('05700000-0000-0000-0000-0000000000cc', '05700000-0000-0000-0000-0000000000a1', 'Cora', '+15555550792');
select public.zella_log_outbound_sms('05700000-0000-0000-0000-0000000000a1', '05700000-0000-0000-0000-0000000000cc', '+15555550792', '', repeat('b', 1700) || '. Reply STOP to opt out.', 'zz-long-log-1', 'dry_run', '{}');
select pg_temp.check((select length(message_body) <= 1600 and message_body like 'bbbb%...' || ' Reply STOP to opt out.' and message_body ~ '^[ -~]*$' from public.sms_messages where metadata ->> 'dedupe_key' = 'zz-long-log-1'),
                     'the outbound log shortens a long text before its stop line, never cutting the line');
-- the log is the last database step before the provider: a text without the exact line (D-250) is refused there, long
-- or short (CodeAnt P2 on #727; its callers, the three customer text workers, all send zella_prepare_sms's text, which
-- has the line, so the refusal is the backstop for a caller that skips prepare). Nothing is queued
create function pg_temp.log_err(p_body text, p_key text) returns text language plpgsql as $$
begin
  perform public.zella_log_outbound_sms('05700000-0000-0000-0000-0000000000a1', '05700000-0000-0000-0000-0000000000cc', '+15555550792', '', p_body, p_key, 'dry_run', '{}');
  return 'ok';
exception when others then return sqlerrm;
end $$;
select pg_temp.check(pg_temp.log_err('See you at 3.', 'zz-short-no-line') like 'SMS_NEEDS_STOP%'
                     and pg_temp.log_err(repeat('c', 1700), 'zz-long-no-line') like 'SMS_NEEDS_STOP%'
                     and pg_temp.log_err('See you. Don''t reply STOP; contact us.', 'zz-negated') like 'SMS_NEEDS_STOP%'
                     and pg_temp.log_err('See you. You must not text STOP.', 'zz-must-not') like 'SMS_NEEDS_STOP%'
                     and pg_temp.log_err('See you. Reply STOP to stop.', 'zz-own-line') like 'SMS_NEEDS_STOP%'
                     and pg_temp.log_err('Hasta pronto. No responda STOP.', 'zz-no-responda') like 'SMS_NEEDS_STOP%'
                     and pg_temp.log_err('See you. Don''t Reply STOP to opt out.', 'zz-dont-line') like 'SMS_NEEDS_STOP%'
                     and not exists (select 1 from public.sms_messages where metadata ->> 'dedupe_key' in ('zz-short-no-line', 'zz-long-no-line', 'zz-negated', 'zz-must-not', 'zz-own-line', 'zz-no-responda', 'zz-dont-line'))
                     and pg_temp.log_err('See you at 3. Reply STOP to opt out.', 'zz-short-line') = 'ok'
                     and pg_temp.log_err('Hasta pronto. Responda STOP para cancelar.', 'zz-short-line-es') = 'ok',
                     'the outbound log refuses a text without the exact line (short, long, negated, a business''s own wording, Spanish): SMS_NEEDS_STOP, nothing queued (D-250)');
-- the instruction is kept wherever it sits (CodeAnt P2 on #727): followed by a footer on its own line, by more words on
-- its line, or before a footer in Spanish, a long text keeps every accepted stop instruction, at most 1600 characters,
-- with no character outside the GSM alphabet added, and the code sentence before it kept
select pg_temp.check((select bool_and(length(f) <= 1600 and public.zella_sms_has_stop_line(f, x.loc) and f ~ '^[ -~\n]*$' and f like '%...%'
                                      and (x.code is false or f like '%Your confirmation code is ABCDEF. Reply STOP%'))
                        from (values (repeat('h', 1700) || '. Reply STOP to opt out.' || E'\nStop Line A, 1 Main St', 'en-US', false),
                                     (repeat('h', 1700) || '. Reply STOP to opt out. Stop Line A, 1 Main St, see you soon', 'en-US', false),
                                     (repeat('h', 1700) || '. Responda STOP para cancelar.' || E'\nStop Line A', 'es-US', false),
                                     (repeat('h', 1700) || ' Your confirmation code is ABCDEF. Reply STOP to opt out.' || E'\n' || repeat('z', 300), 'en-US', true),
                                     (repeat('h', 1650) || '. Reply STOP to opt out.' || E'\n' || repeat('k', 300), 'en-US', false)) x(b, loc, code),
                             lateral (select public.zella_sms_fit(x.b) as f) y),
                     'a long text keeps its stop instruction (and the code before it) wherever it sits: before a footer line, mid line, in Spanish, or mid text');
-- not hollow (CodeAnt P1 on #727, QA-2): each case's exact ending, and a control that the check itself fails when the
-- instruction is lost (the same check over a plain cut at 1600 must not pass)
select pg_temp.check((select bool_and(right(public.zella_sms_fit(x.b), length(x.ending)) = x.ending)
                        from (values (repeat('h', 1700) || '. Reply STOP to opt out.' || E'\nStop Line A, 1 Main St', '... Reply STOP to opt out.'),
                                     (repeat('h', 1700) || '. Responda STOP para cancelar.' || E'\nStop Line A', '... Responda STOP para cancelar.'),
                                     (repeat('h', 1650) || '. Reply STOP to opt out.' || E'\n' || repeat('k', 300), '... Reply STOP to opt out.'),
                                     (repeat('h', 1700) || ' Your confirmation code is ABCDEF. Reply STOP to opt out.' || E'\n' || repeat('z', 300),
                                      '... Your confirmation code is ABCDEF. Reply STOP to opt out.')) x(b, ending)),
                     'each footer case ends with exactly its instruction (and code) after the three dots');
select pg_temp.check(not public.zella_sms_has_stop_line(left(repeat('h', 1700) || '. Reply STOP to opt out.' || E'\nStop Line A, 1 Main St', 1600), 'en-US'),
                     'control: a plain cut at 1600 of the first footer case loses the instruction, so the checks above can fail');
-- CodeAnt P1 on #727, settled with the output itself: a footer on the instruction's own line, over 1600 characters
select 'fit output (CodeAnt P1): ' || right(public.zella_sms_fit(repeat('x', 1650) || '. Reply STOP to opt out. Thanks, Bella Salon'), 40);
select pg_temp.check((select length(f) <= 1600 and right(f, 26) = '... Reply STOP to opt out.'
                        from (select public.zella_sms_fit(repeat('x', 1650) || '. Reply STOP to opt out. Thanks, Bella Salon') as f) y),
                     'a text over 1600 ending "Reply STOP to opt out. Thanks, Bella Salon" is fitted to end with the instruction');
-- the fit keeps the exact line whole (D-250): a business's own wording after it is not the line and is shortened away
select pg_temp.check((select length(f) <= 1600 and right(f, 26) = '... Reply STOP to opt out.' and f not like '%Text STOP to stop these%'
                        from (select public.zella_sms_fit(repeat('x', 1650) || '. Reply STOP to opt out. Text STOP to stop these.') as f) y)
                     and (select length(f) <= 1600 and right(f, 32) = '... Responda STOP para cancelar.'
                        from (select public.zella_sms_fit(repeat('x', 1650) || '. Responda STOP para cancelar. No responda STOP.') as f) y),
                     'the fit keeps the exact line whole at the end, never another wording after it (English and Spanish)');
-- a negated instruction is never the one kept: the real one is
select pg_temp.check((select right(f, 26) = '... Reply STOP to opt out.' and f not like '%reply STOP; contact us%'
                        from (select public.zella_sms_fit(repeat('x', 1650) || '. Reply STOP to opt out. Don''t reply STOP; contact us.') as f) y),
                     'the fit keeps the real instruction, never a negated one after it');
-- a business can't save a text longer than a text can be (a stable code, not the table's check)
select pg_temp.check(pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       format($q$select public.zella_save_template('05700000-0000-0000-0000-0000000000a1', 'zz_too_long', 'sms', %L)$q$, repeat('d', 1580) || '. Reply STOP to opt out.')) = 'BODY_LENGTH',
                     'a business can''t save a text template over 1600 characters (BODY_LENGTH)');
-- a typed inbox reply that would pass 1600 with the line is refused, so the sender's words are never cut
insert into public.customers (id, business_id, first_name, phone) values
  ('05700000-0000-0000-0000-0000000000c9', '05700000-0000-0000-0000-0000000000a1', 'Long', '+15555550793');
insert into public.conversations (id, business_id, channel, customer_id) values
  ('05700000-0000-0000-0000-0000000000d9', '05700000-0000-0000-0000-0000000000a1', 'sms', '05700000-0000-0000-0000-0000000000c9');
select pg_temp.check(pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       format('select public.zella_inbox_reply(%L, %L)', '05700000-0000-0000-0000-0000000000d9', repeat('e', 1590))) = 'MESSAGE_TOO_LONG'
                     and not exists (select 1 from public.sms_messages where conversation_id = '05700000-0000-0000-0000-0000000000d9'),
                     'a typed reply that would pass 1600 characters with the line is refused (MESSAGE_TOO_LONG), nothing sent');
-- every typed reply is checked against 1600, not only one that gets the line (CodeAnt P2 on #727): a reply that already
-- carries the line but runs over 1600 is refused too, nothing sent
select pg_temp.check(pg_temp.as_user('05700000-0000-0000-0000-0000000000e1',
                       format('select public.zella_inbox_reply(%L, %L)', '05700000-0000-0000-0000-0000000000d9', repeat('e', 1620) || '. Reply STOP to opt out.')) = 'MESSAGE_TOO_LONG'
                     and not exists (select 1 from public.sms_messages where conversation_id = '05700000-0000-0000-0000-0000000000d9'),
                     'a typed reply over 1600 characters that already has the line is refused (MESSAGE_TOO_LONG), nothing sent');
-- the text actually sent (CodeAnt and the coordinator on #727): zella_prepare_sms fills the variables (up to 200
-- characters each) and the confirmation code sentence after the template is read, so the rendered text is fitted there:
-- at most 1600 characters, ending with the line, the code sentence kept. The plan gate and consent are stubbed inside
-- this test's own transaction (rolled back) so the render is reached
create or replace function public.zella_message_gate(p_business_id uuid, p_channel text, p_template_key text) returns jsonb language sql as $s$ select '{"allow": true}'::jsonb $s$;
create or replace function public.zella_can_contact(p_business_id uuid, p_customer_id uuid, p_channel text, p_purpose text default 'transactional') returns boolean language sql as $s$ select true $s$;
-- on sql/zella_texting_sender.sql's zella_prepare_sms (the backend specialist on #727) a text needs the business's own
-- registered number: stubbed the same way, with a fake one (SEC-4), only where that version is in place
do $s$ begin
  if to_regprocedure('public.zella_text_sender(uuid)') is not null then
    execute $f$create or replace function public.zella_text_sender(p_business_id uuid) returns jsonb language sql as $b$ select jsonb_build_object('from', '+15555550100') $b$$f$;
  end if;
end $s$;
insert into public.message_templates (business_id, key, channel, purpose, locale, body) values
  ('05700000-0000-0000-0000-0000000000a1', 'appointment_confirmation', 'sms', 'transactional', 'en-US',
   repeat('f', 700) || ' {{v1}} {{v2}} {{v3}} {{v4}} {{v5}}. Reply STOP to opt out.');
create temp table zt_prep on commit drop as
  select public.zella_prepare_sms('05700000-0000-0000-0000-0000000000a1', '05700000-0000-0000-0000-0000000000c1', 'appointment_confirmation',
           jsonb_build_object('v1', repeat('g', 250), 'v2', repeat('g', 250), 'v3', repeat('g', 250), 'v4', repeat('g', 250), 'v5', repeat('g', 250),
                              'reschedule_line', ' Your confirmation code is ABCDEF.'), 'transactional') as r;
select pg_temp.check((select (r ->> 'allowed')::boolean and length(r ->> 'body') <= 1600 and (r ->> 'body') like 'ffff%...%Your confirmation code is ABCDEF. Reply STOP to opt out.'
                          and (r ->> 'body') ~ '^[ -~]*$' from zt_prep),
                     'the text prepare_sms renders (five variables of 200 characters and the code sentence) is at most 1600 characters, ends with the code sentence and the line, and gains no non-GSM character');
update public.message_templates set status = 'archived'
 where business_id = '05700000-0000-0000-0000-0000000000a1' and key = 'appointment_reminder' and channel = 'sms' and status = 'active';
insert into public.message_templates (business_id, key, channel, purpose, locale, body) values
  ('05700000-0000-0000-0000-0000000000a1', 'appointment_reminder', 'sms', 'transactional', 'en-US',
   repeat('f', 700) || ' {{v1}} {{v2}} {{v3}} {{v4}} {{v5}}. Reply STOP to opt out.' || E'\nStop Line A, 1 Main St');
select pg_temp.check((select length(b) <= 1600 and public.zella_sms_has_stop_line(b, 'en-US') and b like '%Your confirmation code is ABCDEF. Reply STOP to opt out.%'
                             and b ~ '^[ -~\n]*$'
                        from (select public.zella_prepare_sms('05700000-0000-0000-0000-0000000000a1', '05700000-0000-0000-0000-0000000000c1', 'appointment_reminder',
                                jsonb_build_object('v1', repeat('g', 250), 'v2', repeat('g', 250), 'v3', repeat('g', 250), 'v4', repeat('g', 250), 'v5', repeat('g', 250),
                                                   'reschedule_line', ' Your confirmation code is ABCDEF.'), 'transactional') ->> 'body' as b) z),
                     'a template with a footer after the line, filled with long variables: the text sent keeps the line and the code');
-- a "Text STOP" template isn't the line (D-250): the exact line is added, and the code sits right before it
update public.message_templates set status = 'archived'
 where business_id = '05700000-0000-0000-0000-0000000000a1' and key = 'appointment_reminder' and channel = 'sms' and status = 'active';
insert into public.message_templates (business_id, key, channel, purpose, locale, body) values
  ('05700000-0000-0000-0000-0000000000a1', 'appointment_reminder', 'sms', 'transactional', 'en-US',
   repeat('f', 700) || ' {{v1}} {{v2}} {{v3}} {{v4}} {{v5}}. Text STOP to stop these.');
select pg_temp.check((select length(b) <= 1600 and right(b, 60) = '... Your confirmation code is ABCDEF. Reply STOP to opt out.'
                             and (length(b) - length(replace(b, 'Reply STOP to opt out.', ''))) / 22 = 1
                        from (select public.zella_prepare_sms('05700000-0000-0000-0000-0000000000a1', '05700000-0000-0000-0000-0000000000c1', 'appointment_reminder',
                                jsonb_build_object('v1', repeat('g', 250), 'v2', repeat('g', 250), 'v3', repeat('g', 250), 'v4', repeat('g', 250), 'v5', repeat('g', 250),
                                                   'reschedule_line', ' Your confirmation code is ABCDEF.'), 'transactional') ->> 'body' as b) z),
                     'a long booking text with a "Text STOP" template gets the exact line once, the code right before it, both at the end (D-250)');
-- rendered first, then the line, then fitted (CodeAnt P2 on #727): a long template ending in {{first_name}} is never sent,
-- or previewed, with half a placeholder; and a partial "{{" is caught as unfilled
insert into public.message_templates (business_id, key, channel, purpose, locale, body) values
  ('05700000-0000-0000-0000-0000000000a1', 'zz_long_name', 'sms', 'transactional', 'en-US', repeat('n', 1560) || ' Hi {{first_name}}');
select pg_temp.check((select (r ->> 'allowed')::boolean and (r ->> 'body') !~ '\{\{|\}\}' and length(r ->> 'body') <= 1600
                             and public.zella_sms_has_stop_line(r ->> 'body', 'en-US')
                        from (select public.zella_prepare_sms('05700000-0000-0000-0000-0000000000a1', '05700000-0000-0000-0000-0000000000c1', 'zz_long_name', '{}'::jsonb, 'transactional') as r) z)
                     and (select (v ->> 'body') !~ '\{\{|\}\}' and length(v ->> 'body') <= 1600 and public.zella_sms_has_stop_line(v ->> 'body', 'en-US')
                            from (select public.zella_preview_template('05700000-0000-0000-0000-0000000000a1', 'zz_long_name', 'sms', '{}'::jsonb) as v) w),
                     'a long template ending in {{first_name}} is rendered, then given the line and fitted: no broken placeholder, sent or previewed');
insert into public.message_templates (business_id, key, channel, purpose, locale, body) values
  ('05700000-0000-0000-0000-0000000000a1', 'zz_half_token', 'sms', 'transactional', 'en-US', 'See you {{first_na. Reply STOP to opt out.');
select pg_temp.check((select (r ->> 'allowed')::boolean is false and r ->> 'reason' = 'unfilled_placeholder'
                        from (select public.zella_prepare_sms('05700000-0000-0000-0000-0000000000a1', '05700000-0000-0000-0000-0000000000c1', 'zz_half_token', '{}'::jsonb, 'transactional') as r) z),
                     'a partial placeholder ("{{" with no "}}") is caught as unfilled, never sent');
-- the coordinator's follow-up on #727: (2) after a line end, spaces or tabs may come before the line; (1) the code
-- sentence goes right before the line, separated the way the line was: a line end stays a line end, a space a space
select pg_temp.check(public.zella_sms_has_stop_line('See you.' || E'\n' || '  Reply STOP to opt out.', 'en-US')
                     and public.zella_sms_has_stop_line('Hasta pronto' || E'\n\t' || 'Responda STOP para cancelar.', 'es-US')
                     and not public.zella_sms_has_stop_line('  Reply STOP to opt out.', 'en-US'),
                     'after a line end, spaces or tabs may come before the line (English and Spanish); at the very start they may not');
insert into public.message_templates (key, channel, purpose, locale, body) values
  ('zz_indented', 'sms', 'transactional', 'en-US', 'See you at 3' || E'\n' || '   Reply STOP to opt out.');
select pg_temp.check((select r.body = 'See you at 3' || E'\n' || '   Reply STOP to opt out.'
                        from public.zella_resolve_template('05700000-0000-0000-0000-0000000000a1', 'zz_indented', 'sms', 'en-US') r),
                     'a line indented after a line end counts, so no second line is added');
select pg_temp.check(public.zella_sms_code_before_stop('See you at 3pm' || E'\n' || 'Reply STOP to opt out. Your confirmation code is ABCDEF.')
                       = 'See you at 3pm' || E'\n' || 'Your confirmation code is ABCDEF. Reply STOP to opt out.'
                     and public.zella_sms_code_before_stop('See you at 3pm. Reply STOP to opt out. Your confirmation code is ABCDEF.')
                       = 'See you at 3pm. Your confirmation code is ABCDEF. Reply STOP to opt out.',
                     'the code sentence goes right before the line, keeping the line''s separator (a line end or a space)');
update public.message_templates set status = 'archived'
 where business_id = '05700000-0000-0000-0000-0000000000a1' and key = 'appointment_reminder' and channel = 'sms' and status = 'active';
insert into public.message_templates (business_id, key, channel, purpose, locale, body) values
  ('05700000-0000-0000-0000-0000000000a1', 'appointment_reminder', 'sms', 'transactional', 'en-US', 'See you at 3pm');
select pg_temp.check((select r ->> 'body' = 'See you at 3pm' || E'\n' || 'Your confirmation code is ABCDEF. Reply STOP to opt out.'
                        from (select public.zella_prepare_sms('05700000-0000-0000-0000-0000000000a1', '05700000-0000-0000-0000-0000000000c1', 'appointment_reminder',
                                jsonb_build_object('reschedule_line', ' Your confirmation code is ABCDEF.'), 'transactional') as r) z),
                     'prepare_sms: a template with no sentence end gets the line on its own line, and the code stays on that line, before it');
-- any inbox reply with the exact line that reaches sent or delivered confirms the day (CodeAnt P2 on #727; the
-- coordinator's ruling): A reserves the day, B also carries the line; A fails and B is sent (or B is sent first, then A
-- fails): the day is confirmed by B and a later reply C goes without a second line
insert into public.customers (id, business_id, first_name, phone) values
  ('05700000-0000-0000-0000-0000000000c7', '05700000-0000-0000-0000-0000000000a1', 'Siete', '+15555550797');
insert into public.conversations (id, business_id, channel, customer_id) values
  ('05700000-0000-0000-0000-0000000000d7', '05700000-0000-0000-0000-0000000000a1', 'sms', '05700000-0000-0000-0000-0000000000c7');
create function pg_temp.reply7(p_text text) returns text language sql as $$
  select pg_temp.as_user('05700000-0000-0000-0000-0000000000e1', format('select public.zella_inbox_reply(%L, %L)', '05700000-0000-0000-0000-0000000000d7', p_text));
$$;
create function pg_temp.mark7(p_prefix text, p_status text) returns void language sql as $$
  select public.zella_update_outbound_sms((select id from public.sms_messages where conversation_id = '05700000-0000-0000-0000-0000000000d7'
                                             and message_body like p_prefix || '%'), p_status, case when p_status = 'sent' then 'zz-7-' || p_prefix end, null);
$$;
create function pg_temp.body7(p_prefix text) returns text language sql as $$
  select message_body from public.sms_messages where conversation_id = '05700000-0000-0000-0000-0000000000d7' and message_body like p_prefix || '%';
$$;
select pg_temp.reply7('Uno.'), pg_temp.reply7('Dos.');
select pg_temp.mark7('Uno.', 'failed'), pg_temp.mark7('Dos.', 'sent');
select pg_temp.reply7('Tres.');
select pg_temp.check(public.zella_sms_has_stop_line(pg_temp.body7('Uno.'), 'es-US') and public.zella_sms_has_stop_line(pg_temp.body7('Dos.'), 'es-US')
                     and pg_temp.body7('Tres.') = 'Tres.'
                     and exists (select 1 from public.zella_sms_stop_line_days d join public.sms_messages m on m.id = d.message_id
                                  where d.business_id = '05700000-0000-0000-0000-0000000000a1' and d.confirmed_at is not null and m.message_body like 'Dos.%'),
                     'A reserved the day and failed, B carried the line and was sent: B confirms the day, and C goes without a second line');
update public.zella_sms_stop_line_days set local_day = local_day - 1
 where business_id = '05700000-0000-0000-0000-0000000000a1' and number_hash = public.zella_sms_stop_line_key('05700000-0000-0000-0000-0000000000a1', '+15555550797');
select pg_temp.reply7('Cuatro.'), pg_temp.reply7('Cinco.');
select pg_temp.mark7('Cinco.', 'sent');
select pg_temp.mark7('Cuatro.', 'failed');
select pg_temp.reply7('Seis.');
select pg_temp.check(pg_temp.body7('Seis.') = 'Seis.'
                     and exists (select 1 from public.zella_sms_stop_line_days d join public.sms_messages m on m.id = d.message_id
                                  where d.business_id = '05700000-0000-0000-0000-0000000000a1' and d.confirmed_at is not null and m.message_body like 'Cinco.%'),
                     'B sent before A failed: the confirmed day stays (A''s failure never deletes it), and C goes without a second line');
-- line ends of every style (CodeAnt P2 on #727, the coordinator's ruling): CRLF, a lone CR and LF before the line count,
-- English and Spanish, and so does a CRLF right after it; a line added to a CRLF body uses CRLF, to an LF body LF
select pg_temp.check(public.zella_sms_has_stop_line('Thanks.' || E'\r\n' || 'Reply STOP to opt out.', 'en-US')
                     and public.zella_sms_has_stop_line('Thanks.' || E'\r' || 'Reply STOP to opt out.', 'en-US')
                     and public.zella_sms_has_stop_line('Thanks' || E'\n' || 'Reply STOP to opt out.', 'en-US')
                     and public.zella_sms_has_stop_line('Thanks' || E'\r\n' || 'Reply STOP to opt out.' || E'\r\n' || 'Bella Salon', 'en-US')
                     and public.zella_sms_has_stop_line('Gracias' || E'\r\n' || 'Responda STOP para cancelar.', 'es-US')
                     and public.zella_sms_has_stop_line('Gracias' || E'\r' || 'Responda STOP para cancelar.', 'es-US')
                     and public.zella_sms_has_stop_line('Gracias' || E'\n' || 'Responda STOP para cancelar.', 'es-US'),
                     'CRLF, a lone CR and LF before the line (and CRLF after it) are line ends, English and Spanish');
select pg_temp.check(public.zella_sms_add_stop_line('Thanks' || E'\r\n' || 'See you at 3', 'en-US') = 'Thanks' || E'\r\n' || 'See you at 3' || E'\r\n' || 'Reply STOP to opt out.'
                     and public.zella_sms_add_stop_line('Thanks' || E'\n' || 'See you at 3', 'en-US') = 'Thanks' || E'\n' || 'See you at 3' || E'\n' || 'Reply STOP to opt out.'
                     and public.zella_sms_add_stop_line('See you at 3' || E'\r\n', 'es-US') = 'See you at 3' || E'\r\n' || 'Responda STOP para cancelar.'
                     and public.zella_sms_add_stop_line('Thanks.' || E'\r\n' || 'Reply STOP to opt out.', 'en-US') is not null,
                     'a line added on its own line keeps the body''s line ends: CRLF for a CRLF body, LF otherwise');
insert into public.message_templates (key, channel, purpose, locale, body) values
  ('zz_crlf', 'sms', 'transactional', 'en-US', 'Thanks.' || E'\r\n' || 'Reply STOP to opt out.');
select pg_temp.check((select r.body = 'Thanks.' || E'\r\n' || 'Reply STOP to opt out.'
                        from public.zella_resolve_template('05700000-0000-0000-0000-0000000000a1', 'zz_crlf', 'sms', 'en-US') r),
                     '"Thanks.\r\nReply STOP to opt out." gets no second line');
select pg_temp.check(public.zella_sms_code_before_stop('See you at 3pm' || E'\r\n' || 'Reply STOP to opt out. Your confirmation code is ABCDEF.')
                       = 'See you at 3pm' || E'\r\n' || 'Your confirmation code is ABCDEF. Reply STOP to opt out.'
                     and right(public.zella_sms_fit(repeat('w', 1650) || E'\r\n' || 'Reply STOP to opt out.' || E'\r\n' || 'Bella Salon'), 26) = '... Reply STOP to opt out.',
                     'the code sentence keeps a CRLF before the line, and the fit keeps the line whole after a CRLF');
-- a body with only lone CR line ends gets the line after a lone CR; a fitted text never keeps a stray CR or LF just
-- before the three dots (the coordinator's nits on #727)
select pg_temp.check(public.zella_sms_add_stop_line('Thanks' || E'\r' || 'See you at 3', 'en-US') = 'Thanks' || E'\r' || 'See you at 3' || E'\r' || 'Reply STOP to opt out.'
                     and public.zella_sms_add_stop_line('Gracias' || E'\r' || 'Hasta pronto', 'es-US') = 'Gracias' || E'\r' || 'Hasta pronto' || E'\r' || 'Responda STOP para cancelar.'
                     and public.zella_sms_add_stop_line('A' || E'\r\n' || 'B' || E'\r' || 'C', 'en-US') = 'A' || E'\r\n' || 'B' || E'\r' || 'C' || E'\r\n' || 'Reply STOP to opt out.',
                     'the added line uses the body''s own line end: CRLF first, then a lone CR, then LF');
select pg_temp.check((select length(f) <= 1600 and right(f, 26) = '... Reply STOP to opt out.' and f !~ '[\r\n]\.\.\. Reply STOP'
                        from (select public.zella_sms_fit(repeat('w', 1573) || E'\r\n' || repeat('v', 100) || '. Reply STOP to opt out.') as f) y)
                     and (select f !~ '[\r\n]\.\.\. Reply STOP'
                        from (select public.zella_sms_fit(repeat('w', 1573) || E'\n' || repeat('v', 100) || '. Reply STOP to opt out.') as f) y),
                     'a fitted text never keeps a CR or LF right before the three dots');
-- templates resolve the default locale by design (owner D-251: the AI adapts the language to the customer, not the
-- template): prepare_sms and the preview read the default (en-US) template even for a Spanish-speaking business; a
-- default template whose body is Spanish with the exact Spanish line gets no second line; one without a line gets the
-- English line
insert into public.businesses (id, name, timezone, is_active, onboarding_status) values
  ('05700000-0000-0000-0000-0000000000a5', 'Salon Uno', 'UTC', true, 'active');
insert into public.business_languages (business_id, primary_language) values ('05700000-0000-0000-0000-0000000000a5', 'es-US');
insert into public.business_members (business_id, user_id, role, status) values
  ('05700000-0000-0000-0000-0000000000a5', '05700000-0000-0000-0000-0000000000e1', 'owner', 'active');
insert into public.customers (id, business_id, first_name, phone) values
  ('05700000-0000-0000-0000-0000000000c8', '05700000-0000-0000-0000-0000000000a5', 'Ocho', '+15555550798');
insert into public.message_templates (business_id, key, channel, purpose, locale, body) values
  ('05700000-0000-0000-0000-0000000000a5', 'zz_lang', 'sms', 'transactional', 'en-US', 'See you soon.'),
  ('05700000-0000-0000-0000-0000000000a5', 'zz_lang', 'sms', 'transactional', 'es-US', 'Hasta pronto, otra plantilla.'),
  ('05700000-0000-0000-0000-0000000000a5', 'zz_es_body', 'sms', 'transactional', 'en-US', 'Hasta pronto. Responda STOP para cancelar.');
create function pg_temp.preview5(p_key text) returns text language plpgsql as $$
declare v text;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '05700000-0000-0000-0000-0000000000e1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  v := public.zella_preview_template('05700000-0000-0000-0000-0000000000a5', p_key, 'sms', '{}'::jsonb) ->> 'body';
  execute 'reset role';
  return v;
end $$;
create function pg_temp.prep5(p_key text) returns text language sql as $$
  select public.zella_prepare_sms('05700000-0000-0000-0000-0000000000a5', '05700000-0000-0000-0000-0000000000c8', p_key, '{}'::jsonb, 'transactional') ->> 'body';
$$;
select pg_temp.check(pg_temp.prep5('zz_lang') = 'See you soon. Reply STOP to opt out.' and pg_temp.preview5('zz_lang') = 'See you soon. Reply STOP to opt out.',
                     'a Spanish-speaking business: prepare and preview resolve the default template, with the English line added (D-251)');
select pg_temp.check(pg_temp.prep5('zz_es_body') = 'Hasta pronto. Responda STOP para cancelar.' and pg_temp.preview5('zz_es_body') = 'Hasta pronto. Responda STOP para cancelar.',
                     'a default template whose Spanish body has the exact Spanish line gets no second line (D-250, D-251)');
-- one placeholder checker for the send and the preview (CodeAnt P2 on #727; ARC-7): complete unfilled tokens and partial
-- ones ("{{" with no "}}", or a stray "}}") are reported as missing in the preview, and the send refuses the same texts
insert into public.message_templates (business_id, key, channel, purpose, locale, body) values
  ('05700000-0000-0000-0000-0000000000a1', 'zz_ph_open', 'sms', 'transactional', 'en-US', 'Hello {{first_name. Reply STOP to opt out.'),
  ('05700000-0000-0000-0000-0000000000a1', 'zz_ph_close', 'sms', 'transactional', 'en-US', 'Hello first_name}} there. Reply STOP to opt out.'),
  ('05700000-0000-0000-0000-0000000000a1', 'zz_ph_full', 'sms', 'transactional', 'en-US', 'Hello {{zz_unknown}}. Reply STOP to opt out.'),
  ('05700000-0000-0000-0000-0000000000a1', 'zz_ph_none', 'sms', 'transactional', 'en-US', 'Hello {{first_name}}. Reply STOP to opt out.');
create function pg_temp.missing1(p_key text) returns jsonb language plpgsql as $$
declare v jsonb;
begin
  perform set_config('request.jwt.claims', json_build_object('sub', '05700000-0000-0000-0000-0000000000e1', 'role', 'authenticated', 'aal', 'aal2')::text, true);
  execute 'set local role authenticated';
  v := public.zella_preview_template('05700000-0000-0000-0000-0000000000a1', p_key, 'sms', '{}'::jsonb) -> 'missing';
  execute 'reset role';
  return v;
end $$;
select pg_temp.check(pg_temp.missing1('zz_ph_open') = '["{{first_name."]'::jsonb
                     and pg_temp.missing1('zz_ph_close') = '["first_name}}"]'::jsonb
                     and pg_temp.missing1('zz_ph_full') = '["zz_unknown"]'::jsonb
                     and pg_temp.missing1('zz_ph_none') = '[]'::jsonb,
                     'the preview lists complete and partial unfilled placeholders as missing, and nothing for a filled text');
select pg_temp.check((select bool_and((public.zella_prepare_sms('05700000-0000-0000-0000-0000000000a1', '05700000-0000-0000-0000-0000000000c1', k, '{}'::jsonb, 'transactional') ->> 'reason') = 'unfilled_placeholder')
                        from unnest(array['zz_ph_open', 'zz_ph_close', 'zz_ph_full']) k)
                     and (public.zella_prepare_sms('05700000-0000-0000-0000-0000000000a1', '05700000-0000-0000-0000-0000000000c1', 'zz_ph_none', '{}'::jsonb, 'transactional') ->> 'allowed')::boolean,
                     'the send refuses the same texts the preview lists (unfilled_placeholder), and sends the filled one');
select 'ALL PASSED';
rollback;
