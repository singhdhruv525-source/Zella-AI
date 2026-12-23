# Card 727-0a (OWNER-ONLY, D-249, D-258): create the vault secret zella_contact_hash_key

Done by the owner, in the Supabase dashboard SQL Editor. Not by me: a secret is entered only by the owner (SEC-1, NN-2).
Read-only today (18:37 UTC): the secret does not exist (count 0; no value read). vault.create_secret and
extensions.gen_random_bytes exist.
What changes: one vault secret, a random 64-character key the database makes itself. Nobody sees it. It is shared with
#726's held lead key later, so it is never replaced once made.
Risk: none to live traffic. Without it nothing breaks (every typed inbox reply carries the stop line).

Owner steps (SQL Editor, project "Zella Ai- Your ai receptionist"):
1. Check it doesn't exist yet. Paste and run:
     select count(*) from vault.secrets where name = 'zella_contact_hash_key';
   Expect 0. If 1: stop, skip step 2 (never replace it), go to step 3.
2. Create it. Paste and run exactly:
     select vault.create_secret(encode(extensions.gen_random_bytes(32), 'hex'), 'zella_contact_hash_key', 'Zella Voice contact hash key (D-249)');
   It returns only the new secret's id (a uuid), never the key.
3. Verify without printing the key. Paste and run:
     select count(*) = 1 and min(length(decrypted_secret)) >= 32 as ok from vault.decrypted_secrets where name = 'zella_contact_hash_key';
   Expect ok = true. Never run a select that lists decrypted_secret itself.
4. Tell the coordinator "727-0a done, ok = true". I then re-check read only: select count(*) from vault.secrets
   where name = 'zella_contact_hash_key'; (= 1), and nothing else about it.
Rollback: only once 727-1 and 727-0b are rolled back, the owner deletes the secret in the dashboard (Vault).
