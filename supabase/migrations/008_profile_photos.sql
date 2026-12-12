alter table public.profiles add column if not exists avatar_path text;

create policy "members can update their own profile photo"
on public.profiles for update to authenticated
using (id = auth.uid() and is_active = true)
with check (id = auth.uid() and is_active = true);

grant update (avatar_path) on public.profiles to authenticated;

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('profile-photos', 'profile-photos', false, 3145728, array['image/jpeg','image/png','image/webp'])
on conflict (id) do update set public = false, file_size_limit = 3145728, allowed_mime_types = array['image/jpeg','image/png','image/webp'];

create policy "active members can view profile photos"
on storage.objects for select to authenticated
using (bucket_id = 'profile-photos' and exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_active = true));

create policy "members can upload their own profile photo"
on storage.objects for insert to authenticated
with check (bucket_id = 'profile-photos' and (storage.foldername(name))[1] = auth.uid()::text and exists (select 1 from public.profiles p where p.id = auth.uid() and p.is_active = true));

create policy "members can replace their own profile photo"
on storage.objects for update to authenticated
using (bucket_id = 'profile-photos' and (storage.foldername(name))[1] = auth.uid()::text)
with check (bucket_id = 'profile-photos' and (storage.foldername(name))[1] = auth.uid()::text);

create policy "members can delete their own profile photo"
on storage.objects for delete to authenticated
using (bucket_id = 'profile-photos' and (storage.foldername(name))[1] = auth.uid()::text);
