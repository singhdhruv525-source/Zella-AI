-- Exact rollback of sql/zella_business_number_moves.sql: drops the business's list and stop functions and the note
-- helper, puts zella_number_move_prepare back to the version of sql/zella_number_moves.sql, and removes stopped_at,
-- stopped_by and their check, and puts M8's trigger function (zella_email_number_move_trg) back as archived. Refuses (ROLLBACK_BLOCKED) once any move was stopped by its business: those columns are
-- the business's record; roll forward instead. Refuses (ROLLBACK_DRIFT) a function neither file made, and an archived
-- M8 function that is not the paired original, whole (its stored md5 and the md5 of its definition both b44d9626);
-- ROLLBACK_ARCHIVE_MISSING when M8's function is this file's but its archived original is gone. A dropped function is
-- never made again. Safe to run twice.
begin;
-- one schema change at a time (docs/admin/DEPLOY_ORDER.md, "One schema change at a time"): read committed, then the
-- project's schema change lock, before the version check, so the check reads what any earlier change committed
do $$ begin
  if current_setting('transaction_isolation') <> 'read committed' then
    raise exception 'ISOLATION_REQUIRED: run this file at read committed, not %', current_setting('transaction_isolation');
  end if;
end $$;
select pg_advisory_xact_lock(hashtextextended('zella_schema_change', 0));
do $$
declare f record; v text; stopped boolean := false;
begin
  if to_regclass('public.number_moves') is null then raise exception 'ROLLBACK_DRIFT: number_moves is missing'; end if;
  -- no stop can be recorded between this check and the column drop: writers wait until this transaction ends
  lock table public.number_moves in access exclusive mode;
  if exists (select 1 from information_schema.columns where table_schema = 'public' and table_name = 'number_moves' and column_name = 'stopped_at') then
    execute 'select exists (select 1 from public.number_moves where stopped_at is not null)' into stopped;
  end if;
  if stopped then raise exception 'ROLLBACK_BLOCKED: a business has stopped a number move; roll forward instead'; end if;
  v := md5(pg_get_functiondef('public.zella_number_move_prepare(uuid,uuid,uuid,text,timestamp with time zone,text)'::regprocedure));
  if v not in ('de7d699899131b925a2e059fb3d79085', '4d7f021fdbd1f47066300e8941098dfb') then
    raise exception 'ROLLBACK_DRIFT: public.zella_number_move_prepare is not a version this rollback knows (%)', v;
  end if;
  for f in select * from (values
      ('public.zella_number_move_note_names_receiver(text,uuid)', '30123cb3387850102ea049224412fb17'),
      ('public.zella_business_number_moves(uuid)', '91dc7c28da10467d8925f7785054c317'),
      ('public.zella_business_number_move_stop(uuid,text)', 'f8b6547f36145bd37373088e20e4941c')) x(sig, want) loop
    if to_regprocedure(f.sig) is not null and md5(pg_get_functiondef(f.sig::regprocedure)) <> f.want then
      raise exception 'ROLLBACK_DRIFT: % is not the version zella_business_number_moves.sql made', f.sig;
    end if;
  end loop;
end $$;

-- M8's trigger function back to the version this file archived (sql/zella_email_number_moves.sql's), before the helper
-- it calls is dropped; a version neither file made is refused (CodeAnt on #275)
do $do$
declare sig constant text := 'public.zella_email_number_move_trg()'; def text; def_md5 text; cur text;
  orig constant text := 'b44d9626b5121b205e43232d6f5b4a0a'; mine constant text := '15bad7b4802312397485e53d1ae23b36';
begin
  -- a dropped function is never made again (it would come back executable by PUBLIC)
  if to_regprocedure(sig) is null then return; end if;
  cur := md5(pg_get_functiondef(sig::regprocedure));
  if to_regclass('public.zella_function_archive') is not null then
    select definition, definition_md5 into def, def_md5 from public.zella_function_archive where migration = 'zella_business_number_moves' and signature = sig;
  end if;
  if def is null then
    if cur = orig then return; end if;   -- this file never changed it (M8's file was not applied first)
    if cur = mine then raise exception 'ROLLBACK_ARCHIVE_MISSING: % has no archived version to put back', sig; end if;
    raise exception 'ROLLBACK_DRIFT: % is not a version zella_business_number_moves.sql made or kept (%)', sig, cur;
  end if;
  -- only the paired original, whole, is executed: its stored md5 and the md5 of its definition both b44d9626, and the
  -- function now this file's version (or that original already)
  if def_md5 is distinct from orig or md5(def) <> orig or cur not in (mine, orig) then
    raise exception 'ROLLBACK_DRIFT: % or its archived version is not the pair zella_business_number_moves.sql made', sig;
  end if;
  execute def;
  delete from public.zella_function_archive where migration = 'zella_business_number_moves' and signature = sig;
end $do$;

drop function if exists public.zella_business_number_move_stop(uuid, text);
drop function if exists public.zella_business_number_moves(uuid);
drop function if exists public.zella_number_move_note_names_receiver(text, uuid);
alter table public.number_moves drop constraint if exists number_moves_stopped;
alter table public.number_moves drop column if exists stopped_by;
alter table public.number_moves drop column if exists stopped_at;

create or replace function public.zella_number_move_prepare(p_actor uuid, p_number uuid, p_to uuid, p_consent_note text, p_consent_at timestamptz, p_reason text)
returns jsonb language plpgsql security definer set search_path = public as $$
declare n public.business_phone_numbers; t public.businesses; v_reason text; v_consent text := left(btrim(coalesce(p_consent_note, '')), 300); m public.number_moves;
begin
  if not public.zella_actor_can(p_actor, 'telephony.manage') then raise exception 'NOT_ALLOWED'; end if;
  v_reason := public.zella_admin_reason(p_reason);
  if length(v_consent) < 3 or p_consent_at is null then raise exception 'CONSENT_REQUIRED'; end if;
  if p_consent_at > now() + interval '5 minutes' then raise exception 'CONSENT_IN_FUTURE'; end if;
  select * into n from public.business_phone_numbers where id = p_number for update;
  if n.id is null then raise exception 'NUMBER_NOT_FOUND'; end if;
  select * into t from public.businesses where id = p_to;
  if t.id is null then raise exception 'BUSINESS_NOT_FOUND'; end if;
  if t.id = n.business_id then raise exception 'SAME_BUSINESS'; end if;
  if t.cancelled_at is not null then raise exception 'BUSINESS_CLOSED'; end if;
  if exists (select 1 from public.number_moves where phone_number_id = n.id and status in ('prepared', 'approved')) then raise exception 'MOVE_OPEN'; end if;
  if exists (select 1 from public.number_orders where e164 = n.e164 and status in ('requested', 'approved', 'placing', 'needs_check')) then raise exception 'ORDER_OPEN'; end if;
  insert into public.number_moves (phone_number_id, e164, from_business, to_business, reason, consent_note, consent_at, prepared_by)
  values (n.id, n.e164, n.business_id, t.id, v_reason, v_consent, p_consent_at, p_actor) returning * into m;
  perform public.zella_actor_audit(p_actor, 'telephony.number_move_prepared', 'number_move', m.id, m.from_business, null,
    jsonb_build_object('number', '…' || right(m.e164, 4), 'to_business', m.to_business, 'consent', v_consent, 'consent_at', p_consent_at, 'reason', v_reason));
  perform public.zella_actor_audit(p_actor, 'telephony.number_move_prepared', 'number_move', m.id, m.to_business, null,
    jsonb_build_object('number', '…' || right(m.e164, 4), 'from_business', m.from_business, 'reason', v_reason));
  return jsonb_build_object('id', m.id, 'status', m.status);
end $$;
commit;
