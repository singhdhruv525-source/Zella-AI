-- Read only, on production, before sql/zella_google_profile_sign_in.sql is applied (docs/admin/DEPLOY_ORDER.md).
-- Counts only, never names, numbers or review text. It changes nothing.
--   typed_links            old typed-in Google links; each becomes unverified and inert, and its owners get one alert
--   businesses_sharing     businesses whose typed-in location another business also typed in (the #212 risk)
--   approved_waiting       approved Google replies not yet posted; they wait, and are marked "not posted" after 7 days
--                          unless the owner links the same profile by signing in to Google
--   reviews_live           whether reviews_live is on (it should be off)
select
  (select count(*) from public.review_sources) as typed_links,
  (select count(*) from public.review_sources s where exists (select 1 from public.review_sources o
     where o.location_id = s.location_id and o.business_id <> s.business_id)) as businesses_sharing,
  (select count(*) from public.reviews where provider = 'google' and status in ('approved', 'posting')) as approved_waiting,
  coalesce(public.zella_setting('reviews_live', 'false'::jsonb) = 'true'::jsonb, false) as reviews_live;
