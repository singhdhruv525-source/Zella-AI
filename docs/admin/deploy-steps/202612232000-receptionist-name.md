# The receptionist's starting name is Siva (23 Dec 2026, D-365)

Each step needs the owner's approval (NN-3, NN-4). Independent of the other pending files.

1. Apply `sql/zella_receptionist_name.sql` at read committed. It changes words only: 7 functions, the Help articles nobody
   has edited and the Help chat's suggested questions. Its last answer lists the texts a person has changed that still have
   the old name; change those in the admin dashboard, Help assistant.
2. Deploy the edge functions `support-assistant` and `voice-sample`. The first preview of "Answering calls" in each voice is
   then made again, because its line changed.
3. Listen to one preview in an English and one in a Spanish voice (Settings, Voice): the name has no fixed pronunciation, so
   check that both say it the way you want before sign-up opens.
4. Deploy the web app.
5. Check: `select count(*) from pg_proc where pronamespace = 'public'::regnamespace and prokind = 'f' and prosrc ~ '\mAva\M';`
   answers 0.

In any order nothing breaks; until all are done, some texts say one name and some the other.

Rollback: `sql/rollback/zella_receptionist_name_rollback.sql` (exact; an article edited meanwhile is kept), then the
earlier functions and web app.
