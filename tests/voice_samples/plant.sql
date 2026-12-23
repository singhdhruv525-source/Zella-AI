-- a planted fault for tests/lib/plant.sh (isolated copies only): the samples' files are open to signed in people
create policy zz_voice_open on storage.objects for all to authenticated using (bucket_id = 'voice-samples') with check (bucket_id = 'voice-samples');
