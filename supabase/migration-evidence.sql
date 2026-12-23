-- شواهد لكل بند: نص أو ملف مرفوع
alter table public.evaluations add column if not exists evidences jsonb not null default '[]'::jsonb;
insert into storage.buckets (id, name, public) values ('evidence','evidence',false)
on conflict (id) do nothing;
drop policy if exists evidence_insert_own on storage.objects;
create policy evidence_insert_own on storage.objects for insert to authenticated
with check (bucket_id='evidence' and (storage.foldername(name))[1] = auth.uid()::text);
drop policy if exists evidence_select on storage.objects;
create policy evidence_select on storage.objects for select to authenticated
using (bucket_id='evidence' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin() or public.is_viewer() or public.my_role()='manager'));
drop policy if exists evidence_delete_own on storage.objects;
create policy evidence_delete_own on storage.objects for delete to authenticated
using (bucket_id='evidence' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));
