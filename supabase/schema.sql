-- منصة تقييم الوكلاء - وثيقة الأداء | مدارس الأندلس
-- شغّل هذا الملف كاملًا في Supabase SQL Editor مرة واحدة.
create extension if not exists pgcrypto;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  email text not null,
  full_name text not null default '',
  requested_role text not null default 'wakil' check (requested_role in ('manager','wakil')),
  role text not null default 'wakil' check (role in ('admin','manager','wakil')),
  status text not null default 'pending' check (status in ('pending','active','frozen')),
  stage text not null default '',
  section text not null default '',
  created_at timestamptz not null default now()
);

create table if not exists public.evaluations (
  id uuid primary key default gen_random_uuid(),
  wakil_id uuid not null references public.profiles(id) on delete cascade,
  evaluator_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null check (kind in ('self','manager')),
  term int not null check (term in (1,2)),
  year text not null default '2026/2027',
  scores int[] not null default '{}',
  notes text not null default '',
  status text not null default 'draft' check (status in ('draft','submitted','approved')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (wakil_id, evaluator_id, kind, term, year),
  check (coalesce(array_length(scores,1),0) <= 36)
);

create table if not exists public.kpis (
  id uuid primary key default gen_random_uuid(),
  wakil_id uuid not null references public.profiles(id) on delete cascade,
  year text not null default '2026/2027',
  name text not null,
  target numeric,
  achieved_term1 numeric,
  achieved_term2 numeric,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);

-- دوال مساعدة (security definer لتجنب تكرار RLS)
create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as
$$ select role from public.profiles where id = auth.uid() and status = 'active' $$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as
$$ select coalesce(public.my_role() = 'admin', false) $$;

create or replace function public.in_my_scope(p_stage text, p_section text) returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from public.profiles m
   where m.id = auth.uid() and m.status='active' and m.role='manager'
     and m.stage = p_stage and m.section = p_section) $$;

create or replace function public.wakil_in_my_scope(p_wakil uuid) returns boolean
language sql stable security definer set search_path = public as
$$ select exists (select 1 from public.profiles w
   where w.id = p_wakil and public.in_my_scope(w.stage, w.section)) $$;

alter table public.profiles enable row level security;
alter table public.evaluations enable row level security;
alter table public.kpis enable row level security;

-- profiles
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles for select to authenticated using (
  id = auth.uid() or public.is_admin()
  or (role='wakil' and public.in_my_scope(stage, section))
);
drop policy if exists profiles_insert on public.profiles;
-- التسجيل الذاتي: حساب جديد بانتظار التفعيل فقط، لا يفعّل نفسه ولا يختار دوره الفعلي
create policy profiles_insert on public.profiles for insert to authenticated with check (
  id = auth.uid() and status = 'pending' and role = 'wakil'
);
drop policy if exists profiles_update on public.profiles;
create policy profiles_update on public.profiles for update to authenticated
  using (public.is_admin()) with check (public.is_admin());
drop policy if exists profiles_delete on public.profiles;
create policy profiles_delete on public.profiles for delete to authenticated using (public.is_admin());

-- evaluations: الوكيل لا يرى درجات المدير الخام أبدًا
drop policy if exists eval_select on public.evaluations;
create policy eval_select on public.evaluations for select to authenticated using (
  public.is_admin()
  or evaluator_id = auth.uid()
  or (kind='self' and wakil_id = auth.uid())
  or (kind='self' and public.wakil_in_my_scope(wakil_id))
);
drop policy if exists eval_insert on public.evaluations;
create policy eval_insert on public.evaluations for insert to authenticated with check (
  public.is_admin()
  or (kind='self' and wakil_id = auth.uid() and evaluator_id = auth.uid() and public.my_role()='wakil')
  or (kind='manager' and evaluator_id = auth.uid() and public.my_role()='manager' and public.wakil_in_my_scope(wakil_id))
);
drop policy if exists eval_update on public.evaluations;
create policy eval_update on public.evaluations for update to authenticated using (
  public.is_admin()
  or (kind='self' and wakil_id = auth.uid() and public.my_role()='wakil')
  or (kind='manager' and evaluator_id = auth.uid() and public.my_role()='manager' and public.wakil_in_my_scope(wakil_id))
) with check (
  public.is_admin()
  or (kind='self' and wakil_id = auth.uid() and evaluator_id = auth.uid())
  or (kind='manager' and evaluator_id = auth.uid() and public.wakil_in_my_scope(wakil_id))
);
drop policy if exists eval_delete on public.evaluations;
create policy eval_delete on public.evaluations for delete to authenticated using (public.is_admin());

-- kpis
drop policy if exists kpis_select on public.kpis;
create policy kpis_select on public.kpis for select to authenticated using (
  public.is_admin() or wakil_id = auth.uid() or public.wakil_in_my_scope(wakil_id)
);
drop policy if exists kpis_write on public.kpis;
create policy kpis_write on public.kpis for all to authenticated using (
  public.is_admin() or (public.my_role()='manager' and public.wakil_in_my_scope(wakil_id))
) with check (
  public.is_admin() or (public.my_role()='manager' and public.wakil_in_my_scope(wakil_id))
);

-- نتيجة الوكيل النهائية فقط (بدون درجات المدير الخام) بعد الاعتماد
create or replace function public.my_final_result(p_term int, p_year text)
returns table(self_avg numeric, manager_done boolean, final_percent numeric, approved boolean)
language sql stable security definer set search_path = public as $$
  with s as (
    select avg(x)::numeric a from public.evaluations e, unnest(e.scores) x
    where e.wakil_id=auth.uid() and e.kind='self' and e.term=p_term and e.year=p_year
  ), m as (
    select avg(x)::numeric a, bool_or(e.status='approved') ap
    from public.evaluations e, unnest(e.scores) x
    where e.wakil_id=auth.uid() and e.kind='manager' and e.term=p_term and e.year=p_year
  )
  select s.a,
         m.a is not null,
         case when coalesce(m.ap,false) then
           ((coalesce(s.a,0)*0.05 + coalesce(m.a,0)*0.95)
            / ((case when s.a is null then 0 else 0.05 end)+(case when m.a is null then 0 else 0.95 end)) / 5 * 100)
         end,
         coalesce(m.ap,false)
  from s, m;
$$;
revoke all on function public.my_final_result(int,text) from public;
grant execute on function public.my_final_result(int,text) to authenticated;

grant select, insert, update, delete on public.profiles, public.evaluations, public.kpis to authenticated;

-- تفعيل الأدمن: بعد تسجيل أحمد بحسابه ajahin@as.edu.sa مرة واحدة، شغّل:
-- update public.profiles set role='admin', status='active' where email='ajahin@as.edu.sa';
