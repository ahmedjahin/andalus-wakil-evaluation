import { useEffect, useMemo, useState } from 'react';
import { supabase, isConfigured } from './supabaseClient';
import { COMPETENCIES } from './items';

type Role = 'admin' | 'general_manager' | 'manager' | 'wakil';
interface Profile { id: string; email: string; full_name: string; requested_role: string; role: Role; status: string; stage: string; section: string; }
interface EvalRow { id: string; wakil_id: string; evaluator_id: string; kind: string; term: number; year: string; scores: number[]; notes: string; status: string; }
interface Kpi { id: string; wakil_id: string; year: string; name: string; target: number | null; achieved_term1: number | null; achieved_term2: number | null; }
const STAGES = ['رياض أطفال', 'ابتدائي', 'متوسط', 'ثانوي'];
const SECTIONS = ['أهلي بنين', 'أهلي بنات', 'عالمي بنين', 'عالمي بنات'];
const ROLE_AR: Record<string, string> = { admin: 'أدمن', general_manager: 'مدير عام', manager: 'مدير مرحلة', wakil: 'وكيل' };
const avg = (xs: number[]) => (xs.length ? xs.reduce((a, b) => a + b, 0) / xs.length : null);
const pct = (n: number | null) => (n === null ? '—' : n.toFixed(1) + '%');


const Icon = ({ d }: { d: string }) => (<span className="ic"><svg viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.2" strokeLinecap="round" strokeLinejoin="round"><path d={d} /></svg></span>);
const P = {
  chart: 'M4 20V10M10 20V4M16 20v-7M22 20H2',
  users: 'M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8ZM22 21v-2a4 4 0 0 0-3-3.9M16 3.1a4 4 0 0 1 0 7.8',
  target: 'M12 22a10 10 0 1 0 0-20 10 10 0 0 0 0 20ZM12 18a6 6 0 1 0 0-12 6 6 0 0 0 0 12ZM12 14a2 2 0 1 0 0-4 2 2 0 0 0 0 4Z',
  star: 'M12 2l3.1 6.3 6.9 1-5 4.9 1.2 6.8L12 17.8 5.8 21 7 14.2 2 9.3l6.9-1Z',
  award: 'M12 15a6 6 0 1 0 0-12 6 6 0 0 0 0 12ZM8.5 14 7 22l5-3 5 3-1.5-8',
};

export default function App() {
  const [user, setUser] = useState<any>(null);
  const [profile, setProfile] = useState<Profile | null>(null);
  const [profiles, setProfiles] = useState<Profile[]>([]);
  const [evals, setEvals] = useState<EvalRow[]>([]);
  const [kpis, setKpis] = useState<Kpi[]>([]);
  const [msg, setMsg] = useState('');
  const [term, setTerm] = useState(1);
  const [year, setYear] = useState('2026/2027');
  const [form, setForm] = useState({ email: '', password: '', name: '', requested: 'wakil', stage: STAGES[1], section: SECTIONS[0] });
  const [mode, setMode] = useState<'login' | 'signup'>('login');
  const [targetWakil, setTargetWakil] = useState('');
  const [scores, setScores] = useState<number[]>(Array(36).fill(0));
  const [notes, setNotes] = useState('');
  const [myResult, setMyResult] = useState<any>(null);
  const [kpiForm, setKpiForm] = useState({ name: '', target: '', a1: '', a2: '' });

  async function loadAll(uid: string) {
    if (!supabase) return;
    const { data: p } = await supabase.from('profiles').select('*').eq('id', uid).single();
    setProfile(p as Profile);
    const [{ data: ps }, { data: es }, { data: ks }] = await Promise.all([
      supabase.from('profiles').select('*').order('created_at'),
      supabase.from('evaluations').select('*'),
      supabase.from('kpis').select('*'),
    ]);
    setProfiles((ps || []) as Profile[]); setEvals((es || []) as EvalRow[]); setKpis((ks || []) as Kpi[]);
    const { data: r } = await supabase.rpc('my_final_result', { p_term: term, p_year: year });
    setMyResult(Array.isArray(r) ? r[0] : r);
  }
  useEffect(() => {
    if (!supabase) return;
    supabase.auth.getSession().then(({ data }) => { setUser(data.session?.user || null); if (data.session?.user) loadAll(data.session.user.id); });
    const { data: sub } = supabase.auth.onAuthStateChange((_e, s) => { setUser(s?.user || null); if (s?.user) loadAll(s.user.id); });
    return () => sub.subscription.unsubscribe();
  }, []);
  useEffect(() => { if (user) loadAll(user.id); }, [term, year]);

  const wakils = profiles.filter((p) => p.role === 'wakil' && p.status === 'active');
  const myWakils = (profile?.role === 'admin' || profile?.role === 'general_manager') ? wakils : wakils.filter((w) => w.stage === profile?.stage && w.section === profile?.section);
  const evalOf = (wakilId: string, kind: string) => evals.find((e) => e.wakil_id === wakilId && e.kind === kind && e.term === term && e.year === year);
  const finalOf = (wakilId: string) => {
    const s = evalOf(wakilId, 'self'); const m = evalOf(wakilId, 'manager');
    const sa = s ? avg(s.scores.filter(Boolean)) : null; const ma = m ? avg(m.scores.filter(Boolean)) : null;
    if (sa === null && ma === null) return null;
    const w = (sa !== null ? 0.05 : 0) + (ma !== null ? 0.95 : 0);
    return (((sa || 0) * 0.05 + (ma || 0) * 0.95) / w / 5) * 100;
  };

  async function auth(e: React.FormEvent) {
    e.preventDefault(); if (!supabase) return; setMsg('');
    if (mode === 'login') {
      const { error } = await supabase.auth.signInWithPassword({ email: form.email, password: form.password });
      if (error) setMsg('تعذر الدخول: ' + error.message);
    } else {
      const { data, error } = await supabase.auth.signUp({ email: form.email, password: form.password });
      if (error) { setMsg(error.message); return; }
      const uid = data.user?.id;
      if (uid) {
        const { error: pe } = await supabase.from('profiles').insert({
          id: uid, email: form.email, full_name: form.name, requested_role: form.requested,
          role: 'wakil', status: 'pending', stage: form.stage, section: form.section,
        });
        setMsg(pe ? pe.message : 'تم إنشاء الحساب وهو بانتظار تفعيل الأدمن. أكّد بريدك إن وصلتك رسالة تأكيد.');
      } else setMsg('تم التسجيل، أكّد بريدك ثم سجّل الدخول.');
    }
  }

  async function saveEval(kind: 'self' | 'manager', status: string) {
    if (!supabase || !profile) return;
    const wakilId = kind === 'self' ? profile.id : targetWakil;
    if (!wakilId) { setMsg('اختر الوكيل أولًا'); return; }
    if (scores.some((s) => !s)) { setMsg('قيّم البنود الـ36 كلها قبل الحفظ'); return; }
    const { error } = await supabase.from('evaluations').upsert({
      wakil_id: wakilId, evaluator_id: profile.id, kind, term, year, scores, notes, status,
      updated_at: new Date().toISOString(),
    }, { onConflict: 'wakil_id,evaluator_id,kind,term,year' });
    setMsg(error ? error.message : 'تم حفظ التقييم');
    if (!error) loadAll(profile.id);
  }

  async function adminUpdate(p: Profile, patch: Partial<Profile>) {
    if (!supabase || !profile) return;
    const { error } = await supabase.from('profiles').update(patch).eq('id', p.id);
    setMsg(error ? error.message : 'تم التحديث'); loadAll(profile.id);
  }
  async function approveEval(ev: EvalRow) {
    if (!supabase || !profile) return;
    await supabase.from('evaluations').update({ status: 'approved' }).eq('id', ev.id); loadAll(profile.id);
  }
  async function addKpi() {
    if (!supabase || !profile || !targetWakil || !kpiForm.name) return;
    const { error } = await supabase.from('kpis').insert({
      wakil_id: targetWakil, year, name: kpiForm.name,
      target: kpiForm.target ? Number(kpiForm.target) : null,
      achieved_term1: kpiForm.a1 ? Number(kpiForm.a1) : null,
      achieved_term2: kpiForm.a2 ? Number(kpiForm.a2) : null, created_by: profile.id,
    });
    setMsg(error ? error.message : 'أُضيف المؤشر'); loadAll(profile.id);
  }
  function exportCSV() {
    const rows = [['الوكيل', 'المرحلة', 'القسم', 'الفصل', 'العام', 'متوسط الذاتي', 'متوسط المدير', 'النتيجة النهائية %']];
    myWakils.forEach((w) => {
      const s = evalOf(w.id, 'self'); const m = evalOf(w.id, 'manager');
      rows.push([w.full_name || w.email, w.stage, w.section, String(term), year,
        s ? String(avg(s.scores.filter(Boolean))?.toFixed(2)) : '',
        m ? String(avg(m.scores.filter(Boolean))?.toFixed(2)) : '',
        finalOf(w.id)?.toFixed(1) || '']);
    });
    const blob = new Blob(['\ufeff' + rows.map((r) => r.join(',')).join('\n')], { type: 'text/csv;charset=utf-8' });
    const a = document.createElement('a'); a.href = URL.createObjectURL(blob); a.download = 'نتائج-تقييم-الوكلاء.csv'; a.click();
  }

  const counters = useMemo(() => ({
    wakils: wakils.length,
    selfDone: wakils.filter((w) => evalOf(w.id, 'self')).length,
    mgrDone: wakils.filter((w) => evalOf(w.id, 'manager')).length,
    pending: profiles.filter((p) => p.status === 'pending').length,
  }), [profiles, evals, term, year]);

  if (!isConfigured) return <div className="wrap"><h1>منصة تقييم الوكلاء</h1><p>المنصة غير مربوطة بقاعدة البيانات بعد (VITE_SUPABASE_URL / ANON_KEY).</p></div>;

  if (!user) return (
    <div className="wrap center">
      <img src="/logo.png" alt="الأندلس" className="logo" />
      <h1>منصة تقييم الوكلاء - وثيقة الأداء</h1>
      <div className="tabs">
        <button className={mode === 'login' ? 'on' : ''} onClick={() => setMode('login')}>تسجيل الدخول</button>
        <button className={mode === 'signup' ? 'on' : ''} onClick={() => setMode('signup')}>حساب جديد</button>
      </div>
      <form onSubmit={auth} className="card form">
        {mode === 'signup' && <>
          <input placeholder="الاسم الكامل" required value={form.name} onChange={(e) => setForm({ ...form, name: e.target.value })} />
          <select value={form.requested} onChange={(e) => setForm({ ...form, requested: e.target.value })}>
            <option value="wakil">وكيل</option><option value="manager">مدير مرحلة</option>
          </select>
          <select value={form.stage} onChange={(e) => setForm({ ...form, stage: e.target.value })}>{STAGES.map((s) => <option key={s}>{s}</option>)}</select>
          <select value={form.section} onChange={(e) => setForm({ ...form, section: e.target.value })}>{SECTIONS.map((s) => <option key={s}>{s}</option>)}</select>
        </>}
        <input type="email" placeholder="البريد الإلكتروني" required value={form.email} onChange={(e) => setForm({ ...form, email: e.target.value })} />
        <input type="password" placeholder="كلمة المرور" required value={form.password} onChange={(e) => setForm({ ...form, password: e.target.value })} />
        <button className="primary">{mode === 'login' ? 'دخول' : 'إنشاء الحساب'}</button>
        {msg && <p className="msg">{msg}</p>}
      </form>
    </div>
  );

  if (!profile) return <div className="wrap center"><img src="/logo.png" className="logo" alt="" /><p>جارٍ تحميل حسابك… إن طال الانتظار فحسابك لم يُنشأ في المنصة بعد، تواصل مع الأدمن.</p>
    <button onClick={() => supabase?.auth.signOut()}>خروج</button></div>;
  if (profile.status !== 'active') return <div className="wrap center"><img src="/logo.png" className="logo" alt="" />
    <h2>{profile.status === 'frozen' ? 'حسابك مجمّد' : 'حسابك بانتظار التفعيل'}</h2>
    <p>{profile.status === 'frozen' ? 'تواصل مع الأدمن.' : 'سيُفعّل الأدمن حسابك ويحدد دورك ونطاقك، ثم سجّل الدخول من جديد.'}</p>
    <button onClick={() => supabase?.auth.signOut()}>خروج</button></div>;

  let idx = -1;
  const evalForm = (kind: 'self' | 'manager') => (
    <section className="card">
      <h2><Icon d={P.star} />{kind === 'self' ? 'التقييم الذاتي' : 'تقييم المدير المباشر'} — الفصل {term === 1 ? 'الأول' : 'الثاني'} {year}</h2>
      {COMPETENCIES.map((c) => (
        <div key={c.competency}><h3>{c.category} — {c.competency}</h3>
          {c.items.map((item) => { idx++; const i = idx; return (
            <div className="item" key={i}><span>{i + 1}. {item}</span>
              <span className="scale">{[1, 2, 3, 4, 5].map((v) => (
                <button key={v} className={scores[i] === v ? 'on' : ''} onClick={() => { const s = [...scores]; s[i] = v; setScores(s); }}>{v}</button>))}
              </span></div>); })}
        </div>))}
      <textarea placeholder="ملاحظات / شواهد" value={notes} onChange={(e) => setNotes(e.target.value)} />
      <div className="row">
        <button onClick={() => saveEval(kind, 'draft')}>حفظ مسودة</button>
        <button className="primary" onClick={() => saveEval(kind, kind === 'manager' ? 'approved' : 'submitted')}>
          {kind === 'manager' ? 'حفظ واعتماد' : 'إرسال التقييم الذاتي'}</button>
      </div>
    </section>
  );

  return (
    <div className="wrap">
      <header>
        <img src="/logo.png" alt="الأندلس" className="logo-sm" />
        <div><h1>منصة تقييم الوكلاء - وثيقة الأداء</h1>
          <p>{profile.full_name || profile.email} — {ROLE_AR[profile.role]}{profile.stage ? ` | ${profile.stage} | ${profile.section}` : ''}</p></div>
        <button onClick={() => supabase?.auth.signOut()}>خروج</button>
      </header>
      <div className="row">
        <label>الفصل <select value={term} onChange={(e) => setTerm(Number(e.target.value))}><option value={1}>الأول</option><option value={2}>الثاني</option></select></label>
        <label>العام <input value={year} onChange={(e) => setYear(e.target.value)} /></label>
        {msg && <span className="msg">{msg}</span>}
      </div>

      {(profile.role === 'admin' || profile.role === 'general_manager') && <>
        <div className="counters">
          <div><b>{counters.wakils}</b><span>وكيل مفعّل</span></div>
          <div><b>{counters.selfDone}</b><span>أكمل الذاتي</span></div>
          <div><b>{counters.mgrDone}</b><span>أكمل المدير</span></div>
          <div><b>{counters.pending}</b><span>بانتظار التفعيل</span></div>
        </div>
        <section className="card"><h2><Icon d={P.users} />الحسابات والصلاحيات</h2>
          <table><thead><tr><th>الاسم</th><th>البريد</th><th>طلب</th><th>الدور</th><th>الحالة</th><th>المرحلة</th><th>القسم</th><th>إجراءات</th></tr></thead>
          <tbody>{profiles.map((p) => <tr key={p.id}>
            <td>{p.full_name}</td><td>{p.email}</td><td>{ROLE_AR[p.requested_role]}</td>
            <td><select value={p.role} disabled={p.id === profile.id || profile.role !== 'admin'} onChange={(e) => adminUpdate(p, { role: e.target.value as Role })}>
              <option value="wakil">وكيل</option><option value="manager">مدير مرحلة</option><option value="general_manager">مدير عام</option><option value="admin">أدمن</option></select></td>
            <td>{p.status === 'active' ? 'مفعّل' : p.status === 'frozen' ? 'مجمّد' : 'بانتظار التفعيل'}</td>
            <td><select value={p.stage} disabled={profile.role !== 'admin'} onChange={(e) => adminUpdate(p, { stage: e.target.value })}>{STAGES.map((s) => <option key={s}>{s}</option>)}</select></td>
            <td><select value={p.section} disabled={profile.role !== 'admin'} onChange={(e) => adminUpdate(p, { section: e.target.value })}>{SECTIONS.map((s) => <option key={s}>{s}</option>)}</select></td>
            <td className="row">
              {profile.role === 'admin' && p.status !== 'active' && <button onClick={() => adminUpdate(p, { status: 'active' })}>تفعيل</button>}
              {profile.role === 'admin' && p.status === 'active' && p.id !== profile.id && <button onClick={() => adminUpdate(p, { status: 'frozen' })}>تجميد</button>}
              {profile.role === 'admin' && p.id !== profile.id && <button onClick={async () => { if (confirm('حذف الحساب؟')) { await supabase?.from('profiles').delete().eq('id', p.id); loadAll(profile.id); } }}>حذف</button>}
            </td></tr>)}</tbody></table>
        </section>
      </>}

      {(profile.role === 'admin' || profile.role === 'general_manager' || profile.role === 'manager') && <>
        <section className="card"><h2><Icon d={P.chart} />نتائج الوكلاء {profile.role === 'manager' ? 'في نطاقك' : ''}</h2>
          <button onClick={exportCSV}>تصدير Excel/CSV</button>
          <table><thead><tr><th>الوكيل</th><th>المرحلة</th><th>القسم</th><th>الذاتي</th><th>المدير</th><th>النتيجة النهائية</th><th></th></tr></thead>
          <tbody>{myWakils.map((w) => { const s = evalOf(w.id, 'self'); const m = evalOf(w.id, 'manager'); return <tr key={w.id}>
            <td>{w.full_name || w.email}</td><td>{w.stage}</td><td>{w.section}</td>
            <td>{s ? avg(s.scores.filter(Boolean))?.toFixed(2) : '—'}</td>
            <td>{m ? avg(m.scores.filter(Boolean))?.toFixed(2) + (m.status === 'approved' ? ' ✓' : '') : '—'}</td>
            <td><b>{pct(finalOf(w.id))}</b></td>
            <td className="row">{profile.role !== 'general_manager' && <button onClick={() => { setTargetWakil(w.id); const ev = evalOf(w.id, 'manager'); setScores(ev ? [...ev.scores] : Array(36).fill(0)); setNotes(ev?.notes || ''); }}>تقييم</button>}
            {profile.role === 'admin' && m && m.status !== 'approved' && <button onClick={() => approveEval(m)}>اعتماد</button>}</td></tr>; })}</tbody></table>
        </section>
        {targetWakil && <>
          {evalForm('manager')}
          <section className="card"><h2><Icon d={P.target} />مؤشرات الأداء KPIs</h2>
            <div className="row">
              <input placeholder="المؤشر" value={kpiForm.name} onChange={(e) => setKpiForm({ ...kpiForm, name: e.target.value })} />
              <input placeholder="المستهدف" type="number" value={kpiForm.target} onChange={(e) => setKpiForm({ ...kpiForm, target: e.target.value })} />
              <input placeholder="محقق فصل أول" type="number" value={kpiForm.a1} onChange={(e) => setKpiForm({ ...kpiForm, a1: e.target.value })} />
              <input placeholder="محقق فصل ثانٍ" type="number" value={kpiForm.a2} onChange={(e) => setKpiForm({ ...kpiForm, a2: e.target.value })} />
              <button className="primary" onClick={addKpi}>إضافة</button>
            </div>
            <table><thead><tr><th>المؤشر</th><th>المستهدف</th><th>فصل أول</th><th>فصل ثانٍ</th><th>النسبة</th></tr></thead>
            <tbody>{kpis.filter((k) => k.wakil_id === targetWakil && k.year === year).map((k) => {
              const got = (k.achieved_term1 || 0) + (k.achieved_term2 || 0);
              return <tr key={k.id}><td>{k.name}</td><td>{k.target ?? '—'}</td><td>{k.achieved_term1 ?? '—'}</td><td>{k.achieved_term2 ?? '—'}</td>
                <td>{k.target ? pct((got / k.target) * 100) : '—'}</td></tr>; })}</tbody></table>
          </section>
        </>}
      </>}

      {profile.role === 'wakil' && <>
        <section className="card"><h2><Icon d={P.award} />نتيجتي</h2>
          <p>متوسط تقييمي الذاتي: {myResult?.self_avg ? Number(myResult.self_avg).toFixed(2) : 'لم يُدخل بعد'}</p>
          <p>تقييم المدير: {myResult?.manager_done ? (myResult.approved ? 'تم واعتُمد' : 'تم وبانتظار الاعتماد') : 'لم يتم بعد'}</p>
          <p className="big">النتيجة النهائية المرجحة: {myResult?.final_percent ? pct(Number(myResult.final_percent)) : 'تظهر بعد اعتماد تقييم المدير'}</p>
          <h3>مؤشرات أدائي</h3>
          <table><thead><tr><th>المؤشر</th><th>المستهدف</th><th>فصل أول</th><th>فصل ثانٍ</th><th>النسبة</th></tr></thead>
          <tbody>{kpis.filter((k) => k.wakil_id === profile.id && k.year === year).map((k) => {
            const got = (k.achieved_term1 || 0) + (k.achieved_term2 || 0);
            return <tr key={k.id}><td>{k.name}</td><td>{k.target ?? '—'}</td><td>{k.achieved_term1 ?? '—'}</td><td>{k.achieved_term2 ?? '—'}</td>
              <td>{k.target ? pct((got / k.target) * 100) : '—'}</td></tr>; })}</tbody></table>
        </section>
        <button onClick={() => { const ev = evalOf(profile.id, 'self'); setScores(ev ? [...ev.scores] : Array(36).fill(0)); setNotes(ev?.notes || ''); }}>تحميل تقييمي الذاتي المحفوظ</button>
        {evalForm('self')}
      </>}
    </div>
  );
}
