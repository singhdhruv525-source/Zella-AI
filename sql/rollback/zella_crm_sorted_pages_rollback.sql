-- Rollback of sql/zella_crm_sorted_pages.sql: drops the three functions it added. Touches no data and no other function
-- (zella_leads_page from sql/zella_batch3_pagination.sql stays as it is). Safe to run twice.
-- Run only after the web app no longer calls zella_leads_page_sorted or zella_clients_page (roll the web app back first).
drop function if exists public.zella_clients_page(uuid, text, text, text, text, integer, jsonb);
drop function if exists public.zella_leads_page_sorted(uuid, text, text, text, text, text, text, text, integer, jsonb);
drop function if exists public.zella_sort_cursor(jsonb);
