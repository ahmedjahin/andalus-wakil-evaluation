-- ============================================================
-- دمج القدرات والتحصيلي + المراكز التنافسية في مشروع Supabase
-- المشترك andalus-wakil-evaluation، بجداول مسبوقة البادئة ودون
-- أي مساس بجداول منصة التقييم (profiles/evaluations/kpis).
-- يُشغّل كاملًا في SQL Editor. آمن لإعادة التشغيل.
-- ============================================================
create extension if not exists pgcrypto;

-- ================= القدرات والتحصيلي: qudrat_ =================
create table if not exists public.qudrat_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null, full_name text,
  role text not null default 'reader' check (role in ('admin','supervisor','reader')),
  status text not null default 'pending' check (status in ('active','pending','disabled')),
  last_login_at timestamptz, created_at timestamptz not null default now()
);
create table if not exists public.qudrat_students (
  id uuid primary key default gen_random_uuid(), full_name text not null,
  grade text not null check (grade in ('ثاني ثانوي','ثالث ثانوي')), class_name text,
  target_score numeric check (target_score is null or (target_score>=0 and target_score<=100)),
  notes text, created_by uuid references auth.users(id),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.qudrat_exams (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.qudrat_students(id) on delete cascade,
  kind text not null check (kind in ('central','internal_qudrat','internal_tahsili')),
  seq int not null check (seq between 1 and 5), label text,
  exam_type text check (exam_type in ('ورقي','محوسب')),
  verbal numeric check (verbal is null or (verbal>=0 and verbal<=100)),
  quantitative numeric check (quantitative is null or (quantitative>=0 and quantitative<=100)),
  total numeric generated always as (case when verbal is null and quantitative is null then null
    when verbal is null then quantitative when quantitative is null then verbal
    else (verbal+quantitative)/2 end) stored,
  registered boolean not null default false, exam_date date, notes text,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now(),
  unique (student_id, kind, seq)
);
create table if not exists public.qudrat_followups (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null unique references public.qudrat_students(id) on delete cascade,
  booking_status text not null default 'لم يحجز' check (booking_status in ('لم يحجز','حجز موعد','اختبر')),
  first_meeting boolean not null default false, first_meeting_date date,
  second_meeting boolean not null default false, second_meeting_date date, notes text,
  created_by uuid references auth.users(id),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.qudrat_plans (
  id uuid primary key default gen_random_uuid(),
  plan_type text not null check (plan_type in ('work','visits','central_followup')),
  title text not null, details text, owner text, target_group text,
  start_date date, end_date date,
  status text not null default 'قيد التنفيذ' check (status in ('لم يبدأ','قيد التنفيذ','مكتمل','متعثر')),
  evidence_url text, notes text, created_by uuid references auth.users(id),
  created_at timestamptz not null default now(), updated_at timestamptz not null default now()
);
create table if not exists public.qudrat_rankings (
  id uuid primary key default gen_random_uuid(), year_label text not null,
  exam_type text not null check (exam_type in ('قدرات','تحصيلي')),
  school_avg numeric check (school_avg is null or (school_avg>=0 and school_avg<=100)),
  rank_abha int, rank_city int, rank_kingdom int, notes text,
  created_by uuid references auth.users(id), created_at timestamptz not null default now(),
  unique (year_label, exam_type)
);
create table if not exists public.qudrat_graduates (
  id uuid primary key default gen_random_uuid(), graduation_year text not null, full_name text not null,
  qudrat_score numeric check (qudrat_score is null or (qudrat_score>=0 and qudrat_score<=100)),
  tahsili_score numeric check (tahsili_score is null or (tahsili_score>=0 and tahsili_score<=100)),
  university text, major text, notes text, created_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);
create table if not exists public.qudrat_activity_log (
  id uuid primary key default gen_random_uuid(), actor_id uuid, actor_email text,
  action text not null, entity text not null, entity_id text, details jsonb,
  created_at timestamptz not null default now()
);

create or replace function public.qudrat_role() returns text
language sql stable security definer set search_path=public as
$$ select role from public.qudrat_profiles where id=auth.uid() and status='active' $$;
create or replace function public.qudrat_is_admin() returns boolean
language sql stable as $$ select coalesce(public.qudrat_role()='admin',false) $$;
create or replace function public.qudrat_can_read() returns boolean
language sql stable as $$ select coalesce(public.qudrat_role() in ('admin','supervisor','reader'),false) $$;
create or replace function public.qudrat_can_write() returns boolean
language sql stable as $$ select coalesce(public.qudrat_role() in ('admin','supervisor'),false) $$;

-- حارس: لا تغيير ذاتي للدور/الحالة، وإدارة الحسابات للأدمن فقط
create or replace function public.qudrat_guard_profile() returns trigger
language plpgsql security definer set search_path=public as $$
begin
  if auth.uid() is not null and auth.uid()=old.id then
    if new.role is distinct from old.role or new.status is distinct from old.status
       or new.email is distinct from old.email then
      raise exception 'لا يمكنك تغيير دورك أو حالة حسابك بنفسك'; end if;
  elsif auth.uid() is not null and not public.qudrat_is_admin() then
    raise exception 'إدارة الحسابات والصلاحيات للأدمن فقط'; end if;
  return new;
end $$;
drop trigger if exists qudrat_guard_profiles on public.qudrat_profiles;
create trigger qudrat_guard_profiles before update on public.qudrat_profiles
  for each row execute function public.qudrat_guard_profile();

create or replace function public.qudrat_audit() returns trigger
language plpgsql security definer set search_path=public as $$
declare v_email text;
begin
  select email into v_email from public.qudrat_profiles where id=auth.uid();
  insert into public.qudrat_activity_log(actor_id,actor_email,action,entity,entity_id)
  values(auth.uid(),v_email,case tg_op when 'INSERT' then 'إضافة' when 'UPDATE' then 'تعديل' else 'حذف' end,
         tg_table_name,coalesce((case when tg_op='DELETE' then old.id else new.id end)::text,''));
  return coalesce(new,old);
end $$;
do $$ declare t text; begin
  foreach t in array array['qudrat_students','qudrat_exams','qudrat_followups','qudrat_plans','qudrat_rankings','qudrat_graduates','qudrat_profiles'] loop
    execute format('drop trigger if exists audit_%s on public.%I',t,t);
    execute format('create trigger audit_%s after insert or update or delete on public.%I for each row execute function public.qudrat_audit()',t,t);
  end loop; end $$;

alter table public.qudrat_profiles enable row level security;
alter table public.qudrat_students enable row level security;
alter table public.qudrat_exams enable row level security;
alter table public.qudrat_followups enable row level security;
alter table public.qudrat_plans enable row level security;
alter table public.qudrat_rankings enable row level security;
alter table public.qudrat_graduates enable row level security;
alter table public.qudrat_activity_log enable row level security;

drop policy if exists qudrat_profiles_select on public.qudrat_profiles;
create policy qudrat_profiles_select on public.qudrat_profiles for select to authenticated
  using (id=auth.uid() or public.qudrat_is_admin());
-- التسجيل الذاتي: ملف بانتظار التفعيل فقط، لا أدمن ولا تفعيل ذاتي
drop policy if exists qudrat_profiles_insert on public.qudrat_profiles;
create policy qudrat_profiles_insert on public.qudrat_profiles for insert to authenticated
  with check (id=auth.uid() and role='reader' and status='pending');
drop policy if exists qudrat_profiles_update on public.qudrat_profiles;
create policy qudrat_profiles_update on public.qudrat_profiles for update to authenticated
  using (id=auth.uid() or public.qudrat_is_admin()) with check (id=auth.uid() or public.qudrat_is_admin());
drop policy if exists qudrat_profiles_delete on public.qudrat_profiles;
create policy qudrat_profiles_delete on public.qudrat_profiles for delete to authenticated
  using (public.qudrat_is_admin());

do $$ declare t text; begin
  foreach t in array array['qudrat_students','qudrat_exams','qudrat_followups','qudrat_plans','qudrat_rankings','qudrat_graduates'] loop
    execute format('drop policy if exists %s_select on public.%I',t,t);
    execute format('create policy %s_select on public.%I for select to authenticated using (public.qudrat_can_read())',t,t);
    execute format('drop policy if exists %s_insert on public.%I',t,t);
    execute format('create policy %s_insert on public.%I for insert to authenticated with check (public.qudrat_can_write())',t,t);
    execute format('drop policy if exists %s_update on public.%I',t,t);
    execute format('create policy %s_update on public.%I for update to authenticated using (public.qudrat_can_write()) with check (public.qudrat_can_write())',t,t);
    execute format('drop policy if exists %s_delete on public.%I',t,t);
    execute format('create policy %s_delete on public.%I for delete to authenticated using (public.qudrat_can_write())',t,t);
  end loop; end $$;

drop policy if exists qudrat_activity_select on public.qudrat_activity_log;
create policy qudrat_activity_select on public.qudrat_activity_log for select to authenticated
  using (public.qudrat_is_admin());

grant select,insert,update,delete on public.qudrat_profiles,public.qudrat_students,public.qudrat_exams,
  public.qudrat_followups,public.qudrat_plans,public.qudrat_rankings,public.qudrat_graduates to authenticated;
grant select on public.qudrat_activity_log to authenticated;

-- أدمن القدرات: نفس حساب أحمد المفعّل في المشروع المشترك
insert into public.qudrat_profiles(id,email,full_name,role,status)
select id,email,'أحمد جاهين','admin','active' from auth.users where email='ajahin@as.edu.sa'
on conflict (id) do update set role='admin',status='active';

-- ================= المراكز التنافسية: comp_ =================
create table if not exists public.comp_teachers (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null unique, name text,
  role text not null default 'teacher' check (role in ('teacher','admin')),
  active boolean not null default true,
  created_at timestamptz not null default now()
);
create table if not exists public.comp_records (
  id text primary key, prog text, sect text, stage text, name text, cls text, comp text,
  lvl text, date text, qual text, rank text, medal text, tch text, note text,
  ts bigint, created_by uuid references auth.users(id),
  created_at timestamptz not null default now()
);
create or replace function public.comp_is_admin() returns boolean
language sql stable security definer set search_path=public as
$$ select coalesce(exists(select 1 from public.comp_teachers
   where id=auth.uid() and role='admin' and active),false) $$;
create or replace function public.comp_is_teacher() returns boolean
language sql stable security definer set search_path=public as
$$ select coalesce(exists(select 1 from public.comp_teachers
   where id=auth.uid() and active),false) $$;

alter table public.comp_teachers enable row level security;
alter table public.comp_records enable row level security;

-- السجلات: قراءة عامة (مقصودة)، إضافة للمعلم المفعّل، تعديل/حذف للأدمن فقط
drop policy if exists comp_records_select on public.comp_records;
create policy comp_records_select on public.comp_records for select to anon,authenticated using (true);
drop policy if exists comp_records_insert on public.comp_records;
create policy comp_records_insert on public.comp_records for insert to authenticated
  with check (public.comp_is_teacher());
drop policy if exists comp_records_update on public.comp_records;
create policy comp_records_update on public.comp_records for update to authenticated
  using (public.comp_is_admin()) with check (public.comp_is_admin());
drop policy if exists comp_records_delete on public.comp_records;
create policy comp_records_delete on public.comp_records for delete to authenticated
  using (public.comp_is_admin());

-- المعلمون: يرى نفسه، والأدمن يرى الكل؛ تسجيل ذاتي كمعلم مفعّل فقط
-- (لا أدمن ذاتي، والمجمّد صفّه موجود فلا يُنشأ من جديد عند الدخول)
drop policy if exists comp_teachers_select on public.comp_teachers;
create policy comp_teachers_select on public.comp_teachers for select to authenticated
  using (id=auth.uid() or public.comp_is_admin());
drop policy if exists comp_teachers_insert on public.comp_teachers;
create policy comp_teachers_insert on public.comp_teachers for insert to authenticated
  with check (id=auth.uid() and role='teacher' and active=true);
drop policy if exists comp_teachers_update on public.comp_teachers;
create policy comp_teachers_update on public.comp_teachers for update to authenticated
  using (public.comp_is_admin()) with check (public.comp_is_admin());
drop policy if exists comp_teachers_delete on public.comp_teachers;
create policy comp_teachers_delete on public.comp_teachers for delete to authenticated
  using (public.comp_is_admin());

grant select on public.comp_records to anon,authenticated;
grant insert,update,delete on public.comp_records to authenticated;
grant select,insert,update,delete on public.comp_teachers to authenticated;
