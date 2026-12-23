-- Test copies only, never production: fixtures insert businesses that are already live, as businesses that were live before
-- sql/zella_fallback_number_required.sql are (that file never checks a row that exists). Its guard refuses a live business
-- written by an INSERT, so in this copy the businesses trigger answers updates only. Every other check of that file stays
-- on: going live, restoring, invitations, numbers, receptionists and their settings. The insert check itself is tested by
-- tests/fallback_number_required/run.sh, which never runs this. Does nothing before that file is applied.
do $$ begin
  if exists (select 1 from pg_trigger where tgrelid = 'public.businesses'::regclass and tgname = 'zella_fallback_number_guard') then
    create or replace trigger zella_fallback_number_guard before update of onboarding_status, setup_data, suspended_at, cancelled_at on public.businesses
      for each row execute function public.zella_fallback_number_guard();
  end if;
end $$;
