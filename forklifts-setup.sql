-- ============================================================
-- نظام إدارة الكلاركات - إعداد قاعدة البيانات (Supabase)
-- شغّله مرة واحدة في SQL Editor.
-- قبل التشغيل: غيّر YOUR_EMAIL@example.com لإيميل الأدمن (سطر members في آخر الملف).
-- الملف آمن لإعادة التشغيل أكتر من مرة.
-- ============================================================

-- ---------- الجداول ----------
create table if not exists public.members(
  email text primary key,
  name  text,
  role  text not null check (role in ('admin','operator','viewer'))
);

create table if not exists public.forklifts(
  id uuid primary key default gen_random_uuid(),
  code text unique not null,
  name text,
  type text not null check (type in ('diesel','electric','scissor')),
  factory text, location text, brand text, model text, serial text,
  capacity_kg numeric, year int,
  hours numeric not null default 0 check (hours >= 0),
  init_service_hours numeric not null default 0,
  status text not null default 'running' check (status in ('running','standby','fault','maintenance')),
  notes text,
  created_at timestamptz default now()
);

create table if not exists public.readings(
  id uuid primary key default gen_random_uuid(),
  forklift_id uuid not null references public.forklifts(id) on delete cascade,
  read_date date not null,
  hours numeric not null check (hours >= 0),
  level_pct numeric check (level_pct between 0 and 100),
  tech text not null,
  notes text,
  checks jsonb,
  by_email text,
  created_at timestamptz default now()
);
-- منع تكرار نفس القراءة
create unique index if not exists readings_nodup on public.readings(forklift_id, read_date, hours);

create table if not exists public.maintenance_logs(
  id uuid primary key default gen_random_uuid(),
  forklift_id uuid not null references public.forklifts(id) on delete cascade,
  level_hours numeric not null,
  done_hours numeric not null check (done_hours >= 0),
  done_date date not null,
  tech text,
  cost numeric,
  notes text,
  by_email text,
  created_at timestamptz default now()
);
create unique index if not exists logs_nodup on public.maintenance_logs(forklift_id, level_hours, done_hours, done_date);

create table if not exists public.faults(
  id uuid primary key default gen_random_uuid(),
  forklift_id uuid not null references public.forklifts(id) on delete cascade,
  title text not null,
  description text,
  opened_at date not null default current_date,
  status text not null default 'open' check (status in ('open','closed')),
  closed_at date,
  tech text,
  by_email text,
  created_at timestamptz default now()
);

create table if not exists public.plans(
  id uuid primary key default gen_random_uuid(),
  type text not null check (type in ('diesel','electric','scissor')),
  level_hours numeric not null check (level_hours > 0),
  title text,
  tasks text,
  unique(type, level_hours)
);

create table if not exists public.settings(key text primary key, value text);

create table if not exists public.view_links(
  token text primary key default replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''),
  name text,
  expires_at timestamptz,
  revoked boolean not null default false,
  last_used timestamptz,
  created_at timestamptz default now()
);

-- ---------- دوال الصلاحيات ----------
create or replace function public.my_role() returns text
language sql stable security definer set search_path = public as $$
  select role from public.members where lower(email) = lower(coalesce(auth.jwt() ->> 'email',''))
$$;

create or replace function public.can_write() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(public.my_role() in ('admin','operator'), false)
$$;

-- ---------- RLS ----------
alter table public.members          enable row level security;
alter table public.forklifts        enable row level security;
alter table public.readings         enable row level security;
alter table public.maintenance_logs enable row level security;
alter table public.faults           enable row level security;
alter table public.plans            enable row level security;
alter table public.settings         enable row level security;
alter table public.view_links       enable row level security;

do $$ declare t text; begin
  foreach t in array array['forklifts','readings','maintenance_logs','faults','plans','settings'] loop
    execute format('drop policy if exists %I on public.%I', t||'_sel', t);
    execute format('create policy %I on public.%I for select to authenticated using (public.my_role() is not null)', t||'_sel', t);
  end loop;
  -- الأدمن فقط: تعديل الكلاركات والخطط والإعدادات
  foreach t in array array['forklifts','plans','settings'] loop
    execute format('drop policy if exists %I on public.%I', t||'_adm', t);
    execute format('create policy %I on public.%I for all to authenticated using (public.my_role()=''admin'') with check (public.my_role()=''admin'')', t||'_adm', t);
  end loop;
  -- الحذف من السجلات للأدمن فقط (الإضافة تتم عن طريق الدوال)
  foreach t in array array['readings','maintenance_logs','faults'] loop
    execute format('drop policy if exists %I on public.%I', t||'_del', t);
    execute format('create policy %I on public.%I for delete to authenticated using (public.my_role()=''admin'')', t||'_del', t);
  end loop;
end $$;

drop policy if exists members_self on public.members;
create policy members_self on public.members for select to authenticated
  using (lower(email) = lower(coalesce(auth.jwt() ->> 'email','')) or public.my_role() = 'admin');
drop policy if exists members_adm on public.members;
create policy members_adm on public.members for all to authenticated
  using (public.my_role() = 'admin') with check (public.my_role() = 'admin');

drop policy if exists view_links_adm on public.view_links;
create policy view_links_adm on public.view_links for all to authenticated
  using (public.my_role() = 'admin') with check (public.my_role() = 'admin');

-- ---------- دوال الحفظ (الفني والأدمن) ----------
create or replace function public.add_reading(
  p_forklift uuid, p_date date, p_hours numeric, p_level numeric,
  p_tech text, p_notes text, p_checks jsonb, p_status text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.can_write() then raise exception 'غير مسموح لك بتسجيل قراءات'; end if;
  if p_hours is null or p_hours < 0 or p_hours > 200000 then raise exception 'ساعات التشغيل غير صحيحة'; end if;
  if coalesce(trim(p_tech),'') = '' then raise exception 'اسم الفني مطلوب'; end if;
  if p_date is null or p_date > current_date + 1 then raise exception 'التاريخ غير صحيح'; end if;
  begin
    insert into readings(forklift_id, read_date, hours, level_pct, tech, notes, checks, by_email)
    values (p_forklift, p_date, p_hours, p_level, trim(p_tech), left(p_notes, 1000), p_checks, lower(auth.jwt() ->> 'email'));
  exception when unique_violation then
    raise exception 'قراءة مكررة (نفس الكلارك والتاريخ والساعات)';
  end;
  update forklifts
     set hours  = greatest(hours, p_hours),
         status = coalesce(nullif(p_status,''), status)
   where id = p_forklift;
end $$;

create or replace function public.add_service(
  p_forklift uuid, p_level numeric, p_hours numeric, p_date date,
  p_tech text, p_cost numeric, p_notes text)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.can_write() then raise exception 'غير مسموح لك بتسجيل صيانة'; end if;
  if p_hours is null or p_hours < 0 or p_hours > 200000 then raise exception 'ساعات غير صحيحة'; end if;
  begin
    insert into maintenance_logs(forklift_id, level_hours, done_hours, done_date, tech, cost, notes, by_email)
    values (p_forklift, p_level, p_hours, p_date, trim(p_tech), p_cost, left(p_notes, 1000), lower(auth.jwt() ->> 'email'));
  exception when unique_violation then
    raise exception 'صيانة مكررة';
  end;
  update forklifts
     set hours  = greatest(hours, p_hours),
         status = case when status = 'maintenance' then 'running' else status end
   where id = p_forklift;
end $$;

create or replace function public.add_fault(
  p_forklift uuid, p_title text, p_desc text, p_tech text, p_date date)
returns void language plpgsql security definer set search_path = public as $$
begin
  if not public.can_write() then raise exception 'غير مسموح لك بالإبلاغ عن أعطال'; end if;
  if coalesce(trim(p_title),'') = '' then raise exception 'عنوان العطل مطلوب'; end if;
  insert into faults(forklift_id, title, description, tech, opened_at, by_email)
  values (p_forklift, left(trim(p_title), 200), left(p_desc, 1000), trim(p_tech), coalesce(p_date, current_date), lower(auth.jwt() ->> 'email'));
  update forklifts set status = 'fault' where id = p_forklift;
end $$;

create or replace function public.close_fault(p_id uuid, p_tech text)
returns void language plpgsql security definer set search_path = public as $$
declare fid uuid;
begin
  if not public.can_write() then raise exception 'غير مسموح'; end if;
  update faults set status = 'closed', closed_at = current_date, tech = coalesce(nullif(trim(p_tech),''), tech)
   where id = p_id returning forklift_id into fid;
  if fid is not null and not exists (select 1 from faults where forklift_id = fid and status = 'open') then
    update forklifts set status = 'running' where id = fid and status = 'fault';
  end if;
end $$;

-- ---------- روابط المشاهدة فقط (بدون تسجيل دخول) ----------
create or replace function public.view_data(p_token text)
returns json language plpgsql security definer set search_path = public as $$
declare v view_links;
begin
  select * into v from view_links where token = p_token;
  if not found or v.revoked or (v.expires_at is not null and v.expires_at < now()) then
    return null;
  end if;
  update view_links set last_used = now() where token = p_token;
  return json_build_object(
    'forklifts', (select coalesce(json_agg(f), '[]'::json) from forklifts f),
    'readings',  (select coalesce(json_agg(x), '[]'::json) from (
                    select id, forklift_id, read_date, hours, level_pct, tech, notes, checks
                    from readings order by read_date desc, hours desc limit 3000) x),
    'logs',      (select coalesce(json_agg(l), '[]'::json) from (
                    select id, forklift_id, level_hours, done_hours, done_date, tech, cost, notes from maintenance_logs) l),
    'faults',    (select coalesce(json_agg(z), '[]'::json) from (
                    select id, forklift_id, title, description, opened_at, status, closed_at, tech from faults) z),
    'plans',     (select coalesce(json_agg(p), '[]'::json) from plans p),
    'settings',  (select coalesce(json_agg(s), '[]'::json) from settings s)
  );
end $$;

revoke execute on function public.add_reading(uuid,date,numeric,numeric,text,text,jsonb,text) from public, anon;
revoke execute on function public.add_service(uuid,numeric,numeric,date,text,numeric,text) from public, anon;
revoke execute on function public.add_fault(uuid,text,text,text,date) from public, anon;
revoke execute on function public.close_fault(uuid,text) from public, anon;
grant execute on function public.view_data(text) to anon, authenticated;

-- ---------- التحديث اللحظي ----------
do $$ declare t text; begin
  foreach t in array array['forklifts','readings','maintenance_logs','faults','plans','settings'] loop
    begin execute format('alter publication supabase_realtime add table public.%I', t);
    exception when others then null; end;
  end loop;
end $$;

-- ---------- بيانات مبدئية ----------
insert into public.settings(key, value) values ('soon_hours', '50') on conflict do nothing;

-- خطط الصيانة الافتراضية (قيم مبدئية: راجعها مع كتالوج كل ماركة وعدّلها من تبويب الإدارة)
insert into public.plans(type, level_hours, title, tasks) values
 ('diesel', 250,  'صيانة 250 ساعة',  'تغيير زيت وفلتر المحرك، تشحيم النقاط، فحص مستوى الهيدروليك والمياه، فحص الإطارات والفرامل'),
 ('diesel', 500,  'صيانة 500 ساعة',  'ما سبق + تغيير فلتر الوقود، فحص فلتر الهواء، فحص السيور والخراطيم'),
 ('diesel', 1000, 'صيانة 1000 ساعة', 'ما سبق + تغيير فلتر الهيدروليك، فحص ناقل الحركة والاكسل، ضبط الفرامل'),
 ('diesel', 2000, 'صيانة 2000 ساعة', 'ما سبق + تغيير زيت الهيدروليك وزيت ناقل الحركة وسائل التبريد، فحص عام شامل'),
 ('electric', 250,  'صيانة 250 ساعة',  'فحص البطارية (مياه وأقطاب)، تشحيم، فحص الكابلات والكونتاكتور، فحص الفرامل والإطارات'),
 ('electric', 500,  'صيانة 500 ساعة',  'ما سبق + فحص الشاحن، فحص الهيدروليك والسلاسل'),
 ('electric', 1000, 'صيانة 1000 ساعة', 'ما سبق + تغيير فلتر الهيدروليك، فحص موتورات الجر والرفع والفحم'),
 ('electric', 2000, 'صيانة 2000 ساعة', 'ما سبق + تغيير زيت الهيدروليك وزيت الجير، فحص عام شامل للبطارية'),
 ('scissor', 250,  'صيانة 250 ساعة',  'فحص الأسطوانات والخراطيم، تشحيم، فحص أجهزة الأمان والطوارئ والـ Pothole guards'),
 ('scissor', 500,  'صيانة 500 ساعة',  'ما سبق + فحص البطارية والشاحن، فحص كابلات وأطراف الكهرباء'),
 ('scissor', 1000, 'صيانة 1000 ساعة', 'ما سبق + تغيير فلتر الهيدروليك، فحص الصمامات والمفاصل'),
 ('scissor', 2000, 'صيانة 2000 ساعة', 'ما سبق + تغيير زيت الهيدروليك، فحص إنشائي شامل واختبار حمل')
on conflict (type, level_hours) do nothing;

-- ---------- الأدمن (غيّر الإيميل!) ----------
insert into public.members(email, name, role)
values (lower('abanobsamir25@gmail.com'), 'المدير', 'admin')
on conflict (email) do update set role = 'admin';

-- أمثلة (شيل -- لتفعيلها بعد ما تنشئ الحسابات من Authentication > Users):
-- insert into public.members(email, name, role) values (lower('abanob.samir@linkmisr.com'), 'فريق الفنيين', 'operator') on conflict (email) do nothing;
-- insert into public.members(email, name, role) values (lower('manager@linkmisr.com'), 'الإدارة', 'viewer') on conflict (email) do nothing;
