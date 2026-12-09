-- applies: sql/zella_dedicated_receptionist.sql
-- D-276 spec §4.1, §4.2, §8.1: the saved receptionist records are server only. No member of A (any role), and not B's
-- owner, reads A's or B's business_assistants or business_assistant_events rows or calls the admin, scope or switch
-- functions; A's row can't take B's Vapi id; a pilot of A puts only A in scope.
insert into public.business_assistants (business_id, lifecycle, sync, vapi_assistant_id)
select ('7e000000-0000-4000-8000-00000000000' || b)::uuid, 'active', 'in_sync', 'zti-asst-' || b from unnest(array['a', 'b', 'c']) b;
insert into public.business_assistant_events (business_id, assistant_row, kind, generation)
select business_id, id, 'created', 1 from public.business_assistants;
update public.platform_settings set value = '{"mode": "pilot", "business_ids": ["7e000000-0000-4000-8000-00000000000a"]}' where key = 'dedicated_receptionist_scope';
do $$ begin
  begin
    update public.business_assistants set vapi_assistant_id = 'zti-asst-b' where business_id = '7e000000-0000-4000-8000-00000000000a';
    raise exception 'A took B''s Vapi id';
  exception when unique_violation then null; end;
  assert public.zella_assistant_in_scope('7e000000-0000-4000-8000-00000000000a') and not public.zella_assistant_in_scope('7e000000-0000-4000-8000-00000000000b')
     and not public.zella_assistant_in_scope('7e000000-0000-4000-8000-00000000000c'), 'a pilot of A puts only A in scope';
end $$;
set local role authenticated;
do $$
declare who text; t text; f text; n int;
begin
  foreach who in array array['a1', 'a2', 'a3', 'a4', 'a5', 'b1'] loop
    perform pg_temp.zti_as(('7e000000-0000-4000-8000-0000000000' || who)::uuid);
    foreach t in array array['business_assistants', 'business_assistant_events'] loop
      begin
        execute format('select count(*) from public.%I', t) into n;
        raise exception '% read % (% rows)', who, t, n;
      exception when insufficient_privilege then null; end;
    end loop;
    foreach f in array array['zella_admin_business_assistant(''7e000000-0000-4000-8000-00000000000a'')',
                             'zella_admin_business_assistant_events(''7e000000-0000-4000-8000-00000000000b'', null)',
                             'zella_admin_dedicated_receptionist_scope(''{"mode": "all"}'', ''take everything'')'] loop
      begin
        execute 'select public.' || f;
        raise exception '% called %', who, f;
      exception when others then if sqlerrm not like 'NOT_ALLOWED%' then raise; end if; end;
    end loop;
    foreach f in array array['zella_assistant_in_scope(''7e000000-0000-4000-8000-00000000000a'')', 'zella_dedicated_receptionist_live()'] loop
      begin
        execute 'select public.' || f;
        raise exception '% called %', who, f;
      exception when insufficient_privilege then null; end;
    end loop;
  end loop;
end $$;
reset role;
select 'PASS D-276 saved receptionist records: no member of A (any role) or B reads either table or calls the admin, scope or switch functions; A can''t take B''s Vapi id; a pilot of A holds only A';
