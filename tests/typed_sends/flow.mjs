// The whole way of a typed message (run by run.sh): the app's functions as a signed in person, the real workflow, pretend providers.
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { isDeepStrictEqual } from 'node:util';
import { runWorkflow } from '../lib/n8n_run.mjs';

const FILE = fileURLToPath(new URL('../../n8n/workflows/zella-message-sender.json', import.meta.url));
const sql = (text) => execFileSync('psql', ['-X', '-h', process.env.ZPG_HOST, '-p', process.env.ZPG_PORT, '-U', 'postgres', '-qtAX', '-v', 'ON_ERROR_STOP=1', '-d', process.env.ZDB], { input: 'set client_min_messages = error;\n' + text, encoding: 'utf8', stdio: ['pipe', 'pipe', 'pipe'] }).trim();
let bad = 0; const is = (what, got, want) => { const ok = isDeepStrictEqual(got, want); if (!ok) bad++; console.log(ok ? `PASS ${what}` : `FAIL ${what}: got ${JSON.stringify(got)?.slice(0, 300)}, expected ${JSON.stringify(want)}`); };
const A = '5da00000-0000-4000-8000-0000000000a1', B = '5da00000-0000-4000-8000-0000000000b1', U = (n) => '5da00000-0000-4000-8000-0000000001' + n, C = (n) => '5da00000-0000-4000-8000-0000000002' + String(n).padStart(2, '0');
const lit = (v) => (v === null || v === undefined ? 'null' : typeof v === 'object' ? `'${JSON.stringify(v).replace(/'/g, "''")}'::jsonb` : `'${String(v).replace(/'/g, "''")}'`);
const err = (e) => /ERROR:\s+([A-Z_]+|permission denied)/.exec(String(e.stderr))?.[1] ?? String(e.stderr ?? e);
const as = (who, text) => { try { return sql(`begin; select set_config('request.jwt.claims', '{"sub":"${U(who)}","role":"authenticated","aal":"aal2"}', true) \\gset x\nset local role authenticated; ${text}; commit;`); } catch (e) { return err(e); } };
const send = (n, body, channel = 'sms', who = '04') => { const o = as(who, `select public.zella_message_send('${A}', gen_random_uuid(), ${lit(body)}, null, '${C(n)}', '${channel}', 'Your quote')`); try { return JSON.parse(o); } catch { return o; } };
const setting = (k, v) => sql(`set session_replication_role = replica; insert into public.platform_settings (key, value) values ('${k}', '${JSON.stringify(v)}') on conflict (key) do update set value = excluded.value`);
const row = (n, channel = 'sms') => JSON.parse(sql(`select coalesce((select jsonb_build_object('status', status, 'error', metadata ->> 'error', 'unknown', metadata ? 'send_unknown', 'ext', external_message_id, 'from', ${channel === 'sms' ? 'from_number' : 'from_email'}, 'tries', metadata #>> '{typed,tries}', 'again', metadata #>> '{typed,retry_at}' is not null) from public.${channel}_messages where customer_id = '${C(n)}' and direction = 'outbound' order by created_at desc, id desc limit 1), 'null')`));
const due = () => sql("update public.sms_messages set metadata = jsonb_set(metadata, '{typed,retry_at}', to_jsonb(now())) where metadata #>> '{typed,retry_at}' is not null; update public.email_messages set metadata = jsonb_set(metadata, '{typed,retry_at}', to_jsonb(now())) where metadata #>> '{typed,retry_at}' is not null");
const lapse = () => sql("update public.sms_messages set metadata = jsonb_set(metadata, '{typed,until}', to_jsonb(now() - interval '1 second')) where metadata #>> '{typed,until}' is not null; update public.email_messages set metadata = jsonb_set(metadata, '{typed,until}', to_jsonb(now() - interval '1 second')) where metadata #>> '{typed,until}' is not null");

// ---------- The pretend world ----------
const world = { texts: [], mails: [], keys: new Map(), gmail: [], n: 0, telnyx: null, resend: null, gmailSays: null, db: null };
const rpc = (fn, a) => {
  if (world.db?.(fn, a) === null) return null;
  try { return { statusCode: 200, body: JSON.parse(sql(`set role service_role; select to_jsonb(public.${fn}(${Object.entries(a).map(([k, v]) => `${k} => ${lit(v)}`).join(', ')}))`)) }; }
  catch (e) { return { statusCode: 400, body: { message: err(e) } }; }
};
const ask = async ({ url, body, headers }) => {
  if (url.includes('/rest/v1/rpc/')) return rpc(url.split('/rpc/')[1], body);
  if (url === 'https://api.telnyx.com/v2/messages') { const a = world.telnyx?.(body); if (a !== undefined) { if (a?.took) world.texts.push(body); return a?.answer ?? null; } world.texts.push(body); return { statusCode: 200, body: { data: { id: 'tx-' + ++world.n } } }; }
  if (url === 'https://api.resend.com/emails') {   // the same key is the same email: answered again, never sent again
    const k = headers['Idempotency-Key'], had = world.keys.get(k); if (!had && !world.resend?.(body)?.refuse) { world.mails.push(body); world.keys.set(k, 're-' + ++world.n); }
    const a = world.resend?.(body); if (a !== undefined) return a.answer ?? null; return { statusCode: 200, body: { id: world.keys.get(k) } };
  }
  if (url === 'https://oauth2.googleapis.com/token') return { statusCode: 200, body: { access_token: 'at' } };
  if (url.startsWith('https://gmail.googleapis.com/')) { const a = world.gmailSays?.(); if (a !== undefined) return a; world.gmail.push(Buffer.from(body.raw, 'base64url').toString()); return { statusCode: 200, body: { id: 'gm' + ++world.n } }; }
  throw new Error('nothing else is ever asked: ' + url);
};
const work = async () => { const trail = await runWorkflow(FILE, ask); return trail; };
const quiet = () => { world.telnyx = world.resend = world.gmailSays = world.db = null; };

// ---------- Made up businesses and people ----------
sql(`set session_replication_role = replica;
 insert into auth.users (id, email, email_confirmed_at) select ('5da00000-0000-4000-8000-0000000001' || lpad(n::text, 2, '0'))::uuid, 'p' || n || '@typed.test', now() from generate_series(1, 9) n;
 insert into public.profiles (id) select id from auth.users where email like '%@typed.test' on conflict do nothing;
 insert into public.businesses (id, name, timezone, is_active, onboarding_status, email) values ('${A}', 'Maple Test Salon', 'UTC', true, 'active', 'owner@maple.test'), ('${B}', 'Birch Test Salon', 'UTC', true, 'active', null);
 insert into public.business_members (business_id, user_id, role, status) values ('${A}','${U('01')}','owner','active'), ('${A}','${U('03')}','manager','active'), ('${A}','${U('04')}','staff','active'), ('${B}','${U('09')}','owner','active');
 insert into public.customers (id, business_id, first_name, phone, email) select ('5da00000-0000-4000-8000-0000000002' || lpad(n::text, 2, '0'))::uuid, '${A}', 'Person ' || n, '+1555555' || lpad((1000 + n)::text, 4, '0'), 'c' || n || '@typed.test' from generate_series(1, 41) n;
 insert into public.business_phone_numbers (business_id, e164, status) values ('${A}', '+15555550100', 'active');
 insert into public.texting_registrations (business_id, status, approved_at) values ('${A}', 'approved', now())`);
setting('usage_enforcement', { calls: false, messages: false }); setting('email_from_address', 'hello@zella.test'); setting('sms_range_burst_limit', 10000);
// a clock that is never at night: the business's zone is set so it is noon there
const clock = (h) => sql(`update public.businesses set timezone = (select 'Etc/GMT' || case when d >= 0 then '+' else '' end || d from (select ((extract(hour from now() at time zone 'UTC')::int - ${h} + 36) % 24) - 12 d) z) where id = '${A}'`);
clock(12);
const off = () => { setting('sms_live', false); setting('email_live', false); }, on = () => { setting('sms_live', true); setting('email_live', true); };

if (process.env.BEFORE === '1') {
  on(); send(1, 'Hello'); let said = ''; try { await work(); } catch (e) { said = e.message; }
  is('before: a typed text waits for ever, nothing takes it', [row(1).status, world.texts.length, /zella_typed_claim/.test(said) || said !== ''], ['queued', 0, true]);
  process.exit(bad ? 1 : 0);
}

// ---------- 1. Switched off: nothing goes, and nothing old goes later ----------
off(); send(1, 'While it is off'); sql('select public.zella_typed_settle()');
is('written while texting is off: a dry run, said as such', row(1).status, 'dry_run');
on(); await work(); is('and switching it on never sends it', [row(1).status, world.texts.length], ['dry_run', 0]);

// ---------- 2. A text, all the way ----------
const sent = send(2, 'See you at 3'); is('a person writes, and it waits', [sent.result, row(2).status], ['queued', 'queued']);
await work();
is('it goes once, from the business\'s own number, to that person, with how to stop', [world.texts.length, world.texts[0].from, world.texts[0].to, /^See you at 3\n?.*STOP/s.test(world.texts[0].text)], [1, '+15555550100', '+15555551002', true]);
is('it is sent, with the provider\'s id, and nothing of the claim is left', row(2), { status: 'sent', error: null, unknown: false, ext: 'tx-1', from: '+15555550100', tries: null, again: false });
await work(); is('the worker again: nothing goes twice', world.texts.length, 1);
sql(`select public.zella_record_sms_receipt('${A}', 'tx-1', 'delivered')`);
is('the provider says it arrived, and the app reads delivered', as('04', `select status from public.sms_message_log where customer_id = '${C(2)}'`), 'delivered');

// ---------- 3. The AI's own text ----------
sql(`insert into public.conversations (id, business_id, customer_id, channel, status, ai_handled) values ('5da00000-0000-4000-8000-000000000303', '${A}', '${C(3)}', 'sms', 'open', true); select public.zella_sms_queue_reply('${A}', '${C(3)}', '5da00000-0000-4000-8000-000000000303', 'We open at 9')`);
await work(); is('the AI\'s text goes the same way', [/^We open at 9/.test(world.texts.at(-1).text), row(3).status], [true, 'sent']);

// ---------- 4. Order, and many at once ----------
for (const t of ['one', 'two', 'three']) send(4, t);
let k = world.texts.length; await work(); is('three to one person arrive in the order they were written', world.texts.slice(k).map((x) => x.text.split(/\s/)[0]), ['one', 'two', 'three']);
send(5, 'first'); send(5, 'second'); world.telnyx = (b) => (/^first/.test(b.text) ? { answer: { statusCode: 429, body: {} } } : undefined);
k = world.texts.length; await work(); await work();
is('a later one never overtakes one that has to wait', world.texts.length - k, 0);
quiet(); due(); await work(); is('and both have gone once the wait is over', [row(5).status, world.texts.slice(k).filter((x) => /^(first|second)/.test(x.text)).length], ['sent', 2]);
for (let n = 6; n <= 17; n++) send(n, 'Hello ' + n);
k = world.texts.length; await Promise.all([work(), work(), work()]); await work();
is('twelve people, three workers at the same time: each exactly one', [world.texts.length - k, new Set(world.texts.slice(k).map((x) => x.to)).size], [12, 12]);

// ---------- 5. Stop always wins ----------
send(18, 'Before the stop'); as('01', `update public.customers set do_not_sms = true where id = '${C(18)}'`);
k = world.texts.length; await work(); is('someone who said stop while it waited: never sent, and it says so', [world.texts.length - k, row(18).status], [0, 'blocked']);
send(19, 'Handed out already'); world.db = (fn) => { if (fn === 'zella_typed_begin') sql(`update public.customers set do_not_sms = true where id = '${C(19)}'`); };
await work(); is('stop said after the worker took it, before the send: never sent', [world.texts.length - k, row(19).status, row(19).error], [0, 'blocked', 'opted_out']); quiet();
send(41, 'Only the last check knows'); world.db = (fn) => { if (fn === 'zella_typed_begin') sql(`set session_replication_role = replica; insert into public.contact_consents (business_id, customer_id, phone_digits, channel, purpose, status, source) select '${A}', id, public.zella_digits(phone), 'sms', 'transactional', 'opted_out', 'verbal_call' from public.customers where id = '${C(41)}'`); };
await work(); is('an opt out only the consent record holds: the last check itself stops it', [world.texts.length - k, row(41).status, row(41).error], [0, 'blocked', 'opted_out']); quiet();
send(20, 'The carrier knows'); world.telnyx = () => ({ answer: { statusCode: 403, body: { errors: [{ code: '40300' }] } } }); await work(); quiet();
is('the phone company has a STOP: blocked, and it is an opt out here too', [row(20).status, send(20, 'Again')], ['blocked', 'OPTED_OUT']);
send(21, 'Out already'); world.telnyx = () => { sql(`update public.sms_messages set status = 'blocked', metadata = metadata || '{"error": "opted_out"}' where customer_id = '${C(21)}' and direction = 'outbound'`); return { took: true, answer: { statusCode: 200, body: { data: { id: 'tx-late' } } } }; };
await work(); quiet(); is('stop said while the provider had it: it went, so it says sent', [row(21).status, row(21).ext, row(21).error], ['sent', 'tx-late', null]);

// ---------- 6. No clear answer: never twice ----------
send(22, 'Did it go?'); world.telnyx = () => ({ took: true, answer: null }); k = world.texts.length; await work(); quiet(); due(); lapse(); await work(); await work();
is('no answer from the phone company: unknown, and never sent again by itself', [world.texts.length - k, row(22).status, row(22).unknown], [1, 'queued', true]);
is('Zella Voice is told once', sql("select count(*) from public.platform_alerts where kind = 'typed_message_unknown'"), '1');
const failed = (who = '03') => { const o = as(who, `select public.zella_messages_failed('${A}')`); try { return JSON.parse(o).filter((x) => x.type === 'message'); } catch { return o; } };
is('the business finds it first in Failed, with whose it was', [failed()[0].unknown, failed()[0].customer_id], [true, C(22)]);
const id = (n, ch = 'sms') => sql(`select id from public.${ch}_messages where customer_id = '${C(n)}' and direction = 'outbound' order by created_at desc, id desc limit 1`);
const decide = (who, n, went, ch = 'sms') => as(who, `select public.zella_typed_decide('${A}', '${id(n, ch)}', ${went})`);
is('staff can\'t decide, nor another business', [decide('04', 22, true), decide('09', 22, true)], ['NOT_ALLOWED', 'NOT_ALLOWED']);
is('a manager says it went: sent, and it isn\'t sent again', [decide('03', 22, true), row(22).status, decide('03', 22, false), (await work(), world.texts.length - k)], ['sent', 'sent', 'NOT_RETRYABLE', 1]);
send(23, 'Worker stops'); k = world.texts.length; world.db = (fn) => (fn === 'zella_typed_finish' ? null : undefined); await work().catch(() => {}); quiet(); lapse(); await work();
is('sent, but the worker stopped before saying so: unknown, never twice', [world.texts.length - k, row(23).unknown], [1, true]);
send(24, 'Taken, not begun'); world.db = (fn) => (fn === 'zella_typed_begin' ? null : undefined); await work(); quiet(); is('no answer from our own last check: nothing went, tried again', [row(24).status, row(24).again], ['queued', true]);
due(); await work(); is('and then it goes', row(24).status, 'sent');
send(25, 'Taken by a worker that died'); rpc('zella_typed_claim', { p_limit: 10 }); await work(); is('another worker leaves it alone while it is out', row(25).status, 'queued');
lapse(); k = world.texts.length; await work(); is('its time is over and nothing was begun: it goes once', [row(25).status, world.texts.length - k], ['sent', 1]);

// ---------- 7. Refused, limited, too late ----------
send(26, 'Bad number'); world.telnyx = () => ({ answer: { statusCode: 422, body: { errors: [{ code: '40310', detail: 'PRIVATE' }] } } }); await work(); quiet();
is('refused: failed, with the reason in code and none of the provider\'s words', [row(26).status, row(26).error], ['failed', 'Telnyx returned 422 (code 40310).']);
is('a manager sends it again: one new try, and it goes', [decide('03', 26, false), (await work(), row(26).status)], ['queued', 'sent']);
send(27, 'Limited'); world.telnyx = () => ({ answer: { statusCode: 429, body: {} } }); for (let i = 0; i < 7; i++) { await work(); due(); } quiet();
is('a rate limit is tried five times, then it fails and says why', [row(27).status, row(27).error], ['failed', 'Rate limited (429).']);
send(28, 'Late'); sql(`update public.sms_messages set created_at = now() - interval '7 hours' where customer_id = '${C(28)}'`); k = world.texts.length; await work();
is('hours too late: not sent, a person decides', [world.texts.length - k, row(28).status, row(28).error], [0, 'failed', 'not_sent_in_time']);
is('and sending it again starts afresh', [decide('01', 28, false), (await work(), row(28).status)], ['queued', 'sent']);

// ---------- 8. What the business may send ----------
const why = async (n, set, back) => { sql(set); send(n, 'Hi'); await work(); sql(back); return [row(n).status, row(n).error]; };
k = world.texts.length;
is('no approved texting registration', await why(29, `update public.texting_registrations set status = 'not_started', approved_at = null where business_id = '${A}'`, `update public.texting_registrations set status = 'approved', approved_at = now() where business_id = '${A}'`), ['failed', 'texting_registration_not_approved']);
is('no number of its own', await why(30, `update public.business_phone_numbers set status = 'paused' where business_id = '${A}'`, `update public.business_phone_numbers set status = 'active' where business_id = '${A}'`), ['failed', 'no_own_number']);
send(31, 'Hi'); sql(`set session_replication_role = replica; insert into public.business_message_only (business_id, reason, set_by) values ('${A}', 'test', '${U('01')}')`); await work(); sql(`delete from public.business_message_only where business_id = '${A}'`);
is('put in message only by Zella Voice', [row(31).status, row(31).error], ['failed', 'message_only']);
send(32, 'Hi'); sql(`set session_replication_role = replica; update public.businesses set suspended_at = now() where id = '${A}'`); await work(); sql(`set session_replication_role = replica; update public.businesses set suspended_at = null where id = '${A}'`); is('a suspended business', row(32).error, 'business_not_available');
is('none of them reached the phone company', world.texts.length - k, 0);

// ---------- 9. The morning (D-373) ----------
clock(2); is('a new text at 2 AM says when it goes', Boolean(send(33, 'Good morning').send_after), true); await work(); is('and doesn\'t go at 2 AM', [row(33).status, world.texts.length - k], ['queued', 0]);
sql(`update public.sms_messages set metadata = metadata || jsonb_build_object('send_after', now() - interval '1 minute') where customer_id = '${C(33)}'`); await work();
is('its time said now but it is still night: it waits again, not failed', [row(33).status, row(33).error, world.texts.length - k], ['queued', null, 0]);
clock(10); sql(`update public.sms_messages set metadata = (metadata - 'typed') || jsonb_build_object('send_after', now() - interval '1 minute', 'due_at', now() - interval '1 minute') where customer_id = '${C(33)}'`); await work(); is('in the morning it goes', row(33).status, 'sent'); clock(12);

// ---------- 10. Emails ----------
send(34, 'Line one\n\n<b>Bold</b> & more', 'email'); await work(); const m = world.mails.at(-1);
is('an email goes from the business by name, to that person, its words never read as code', [m.from, m.to, m.subject, m.reply_to, m.html], ['Maple Test Salon <hello@zella.test>', ['c34@typed.test'], 'Your quote', 'owner@maple.test', '<p>Line one</p><p>&lt;b&gt;Bold&lt;/b&gt; &amp; more</p>']);
is('it is sent, with its address kept', [row(34, 'email').status, row(34, 'email').from], ['sent', 'hello@zella.test']);
send(35, 'Lost answer', 'email'); world.resend = () => ({ answer: null }); k = world.mails.length; await work(); is('no answer: the same email is asked for again', [row(35, 'email').status, row(35, 'email').again], ['queued', true]);
quiet(); due(); await work(); is('under the same key, so it arrives once', [world.mails.length - k, row(35, 'email').status], [1, 'sent']);
send(36, 'Never answered', 'email'); world.resend = () => ({ answer: { statusCode: 500, body: {} } }); for (let i = 0; i < 7; i++) { await work(); due(); } quiet(); k = world.mails.length; await work();
is('never answered after five tries: a person decides', [row(36, 'email').status, row(36, 'email').unknown, world.mails.length - k], ['queued', true, 0]);
is('sending it again is a new email with a new key', [decide('03', 36, false, 'email'), (await work(), row(36, 'email').status), world.mails.length - k], ['queued', 'sent', 1]);
send(37, 'Stop by email', 'email'); as('01', `update public.customers set do_not_email = true where id = '${C(37)}'`); k = world.mails.length; await work(); is('no email after an opt out', [world.mails.length - k, row(37, 'email').status], [0, 'blocked']);
sql(`insert into vault.secrets (id, name, secret) select gen_random_uuid(), 'zella_mail_gmail_typed', 'refresh' where to_regclass('vault.secrets') is not null`.replace(/^/, 'do $d$ begin execute $x$').replace(/$/, '$x$; exception when others then insert into vault.decrypted_secrets (id, name, decrypted_secret) values (gen_random_uuid(), \'zella_mail_gmail_typed\', \'refresh\'); end $d$'));
sql(`set session_replication_role = replica; insert into public.business_email_senders (business_id, route, mailbox_status, mailbox_provider, mailbox_account, mailbox_secret_name) values ('${A}', 'mailbox', 'connected', 'gmail', 'maple@typed.test', 'zella_mail_gmail_typed')`);
setting('business_email_routes', { mailbox: true });
send(38, 'From my own mailbox', 'email'); k = world.mails.length; await work();
is('a connected mailbox sends it itself', [world.gmail.length, /From: "Maple Test Salon" <maple@typed\.test>/.test(world.gmail[0] ?? ''), world.mails.length - k, row(38, 'email').status, row(38, 'email').from], [1, true, 0, 'sent', 'maple@typed.test']);
send(39, 'Over the limit', 'email'); world.gmailSays = () => ({ statusCode: 429, body: { error: { status: 'RESOURCE_EXHAUSTED' } } }); await work(); quiet(); due(); await work();
is('over its daily limit: the same message goes the other way, once', [world.mails.length - k, world.mails.at(-1).to[0], row(39, 'email').status], [1, 'c39@typed.test', 'sent']);

// ---------- 11. Only our own server ----------
for (const f of ['zella_typed_claim(10)', 'zella_typed_settle()', `zella_typed_begin('sms', gen_random_uuid(), '${A}', 'x')`, `zella_typed_finish('sms', gen_random_uuid(), '${A}', 'x', 'sent')`, 'zella_dispatch_typed_messages()']) is(`a signed in person can't run ${f.split('(')[0]}`, as('01', `select public.${f}`), 'permission denied');
is('nor read the queue', as('01', 'select count(*) from public.zella_typed_waiting'), 'permission denied');
send(40, 'Tokens'); const [cl] = rpc('zella_typed_claim', { p_limit: 10 }).body; const claim = { p_channel: 'sms', p_message_id: cl.message_id, p_business_id: A, p_claim_token: cl.claim_token };
is('a wrong token, or another business, gets nothing and changes nothing', [rpc('zella_typed_begin', { ...claim, p_claim_token: 'x' }).body.reason, rpc('zella_typed_begin', { ...claim, p_business_id: B }).body.reason, rpc('zella_typed_finish', { ...claim, p_business_id: B, p_result: 'sent' }).body, row(40).status], ['claim_lost', 'claim_lost', 'CLAIM_LOST', 'queued']);
is('its last check is given once', [rpc('zella_typed_begin', claim).body.state, rpc('zella_typed_begin', claim).body.state], ['send', 'done']);
is('and its result is taken once', [rpc('zella_typed_finish', { ...claim, p_result: 'sent', p_external_id: 'tx-z' }).body, rpc('zella_typed_finish', { ...claim, p_result: 'refused' }).body, row(40).status], ['sent', 'CLAIM_LOST', 'sent']);
is('nobody\'s text ever went to a number that isn\'t theirs', world.texts.every((t) => /^\+155555510(0[1-9]|[1-3]\d|4[01])$/.test(t.to)), true);
process.exit(bad ? 1 : 0);
