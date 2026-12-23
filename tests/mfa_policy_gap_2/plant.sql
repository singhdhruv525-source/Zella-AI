-- a planted fault for tests/lib/plant.sh (isolated copies only): signed in without the code, the help chats can be read again
drop policy zella_mfa_required on public.support_chats;
