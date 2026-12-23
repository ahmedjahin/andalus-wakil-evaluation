# منصة تقييم الوكلاء - وثيقة الأداء | مدارس الأندلس
React + Vite + Supabase (Auth + Postgres RLS) — نشر على Vercel.
الأدوار: أدمن / مدير مرحلة / وكيل. تسجيل ذاتي بانتظار التفعيل، أوزان ذاتي 5% + مدير 95%، 36 بندًا، فصلان، KPIs.
## النشر
1. Supabase: مشروع جديد في منظمة مدارس الأندلس، شغّل supabase/schema.sql في SQL Editor.
2. GitHub: repo جديد وارفع الملفات (بدون node_modules وdist).
3. Vercel: استورد الـrepo، أضف VITE_SUPABASE_URL وVITE_SUPABASE_ANON_KEY، انشر.
4. Supabase Auth > URL Configuration: Site URL وRedirect URLs = رابط Vercel.
5. سجّل بحساب الأدمن ajahin@as.edu.sa من صفحة المنصة، ثم في SQL Editor:
   update public.profiles set role='admin', status='active' where email='ajahin@as.edu.sa';
6. تحقق: ادخل كأدمن، فعّل حساب تجريبي وكيل ومدير، جرّب التقييمين والنتيجة، وتأكد أن الوكيل لا يرى درجات المدير.
