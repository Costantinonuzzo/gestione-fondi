-- Da eseguire una volta nel SQL Editor di Supabase (progetti gia' installati).
-- =============================================================================
-- Scontrini: foto e PDF nel bucket privato "scontrini" di Supabase Storage.
-- Ogni file sta in {space_id}/{transaction_id}/{attachment_id}.jpg: lo leggono
-- i membri dello spazio, lo caricano e lo cancellano owner e member.
-- La riga in public.attachments collega il file al movimento e si sincronizza.
-- =============================================================================

-- Spazio di un file, dalla prima cartella del percorso (null se non e' un uuid).
create or replace function private.spazio_del_file(p_nome text) returns uuid
language plpgsql immutable set search_path = '' as $$
begin
  return split_part(p_nome, '/', 1)::uuid;
exception when invalid_text_representation then
  return null;
end $$;

grant execute on function private.spazio_del_file(text) to authenticated;

-- il percorso dell'allegato deve stare nella cartella del suo spazio
do $$ begin
  if not exists (select 1 from pg_constraint where conname = 'allegato_nel_suo_spazio') then
    alter table public.attachments add constraint allegato_nel_suo_spazio
      check (private.spazio_del_file(percorso) is not distinct from space_id);
  end if;
end $$;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('scontrini', 'scontrini', false, 10485760,
        array['image/jpeg', 'image/png', 'image/webp', 'application/pdf'])
on conflict (id) do update
  set public = false,
      file_size_limit = excluded.file_size_limit,
      allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists scontrini_lettura on storage.objects;
drop policy if exists scontrini_caricamento on storage.objects;
drop policy if exists scontrini_modifica on storage.objects;
drop policy if exists scontrini_eliminazione on storage.objects;

create policy scontrini_lettura on storage.objects for select to authenticated
  using (bucket_id = 'scontrini' and private.is_member(private.spazio_del_file(name)));
create policy scontrini_caricamento on storage.objects for insert to authenticated
  with check (bucket_id = 'scontrini' and private.can_write(private.spazio_del_file(name)));
-- per riprovare un invio interrotto (upsert)
create policy scontrini_modifica on storage.objects for update to authenticated
  using (bucket_id = 'scontrini' and private.can_write(private.spazio_del_file(name)))
  with check (bucket_id = 'scontrini' and private.can_write(private.spazio_del_file(name)));
create policy scontrini_eliminazione on storage.objects for delete to authenticated
  using (bucket_id = 'scontrini' and private.can_write(private.spazio_del_file(name)));
