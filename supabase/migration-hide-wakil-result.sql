-- إخفاء النتيجة النهائية عن الوكيل تمامًا (قرار أحمد 2026-12-27)
-- الوكيل لا يرى تقييم المدير ولا النتيجة/النسبة النهائية بأي شكل.
-- آمن للتكرار (idempotent). لا يمسّ جداول أو سياسات الأدمن/المدير العام/مدير المرحلة:
-- هؤلاء يحسبون النتيجة في الواجهة من صفوف evaluations التي تسمح بها RLS،
-- ولا يستخدمون دالة my_final_result أصلًا.

-- 1) تحييد الدالة: نفس التوقيع (حتى لا ينكسر أي عميل قديم مخزّن مؤقتًا)
--    لكنها لا ترجع أي معلومة عن تقييم المدير أو النتيجة.
create or replace function public.my_final_result(p_term int, p_year text)
returns table(self_avg numeric, manager_done boolean, final_percent numeric, approved boolean)
language sql stable security definer set search_path = public as $$
  select null::numeric, false, null::numeric, false;
$$;

-- 2) سحب صلاحية التنفيذ من الجميع (الواجهة الجديدة لا تستدعيها أصلًا).
revoke all on function public.my_final_result(int, text) from public;
revoke all on function public.my_final_result(int, text) from anon;
revoke all on function public.my_final_result(int, text) from authenticated;

-- 3) النتيجة تظهر فورًا لمدير المرحلة (في نطاقه) والمدير العام والأدمن:
--    إلغاء بوابة الإظهار اليدوي. العمود يبقى موجودًا بلا ضرر،
--    لكن نجعله true دائمًا حتى لا يحجب أي مستهلك آخر النتيجة عن المدير.
alter table public.evaluations
  alter column results_visible set default true;
update public.evaluations set results_visible = true
  where results_visible is distinct from true;

-- ملحوظة: سياسة eval_select الحالية تمنع الوكيل أصلًا من قراءة صفوف
-- تقييم المدير (kind='manager')، فلا يستطيع حساب النتيجة بنفسه من البيانات.

-- تحقق (يُشغَّل بعد التطبيق، النتيجة المتوقعة: can_execute = false):
-- select has_function_privilege('authenticated', 'public.my_final_result(int,text)', 'execute') as can_execute;
