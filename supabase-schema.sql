-- ============================================================
-- 100% DE RÉUSSITE — schéma Supabase complet
-- À exécuter une seule fois dans Supabase > SQL Editor.
-- Les comptes sont gérés par Supabase Auth, les données par PostgreSQL,
-- les pièces jointes dans le bucket privé school-documents.
-- ============================================================

create extension if not exists pgcrypto;

create sequence if not exists public.profile_code_seq start 100001;
create sequence if not exists public.student_code_seq start 100001;

-- ------------------------------------------------------------
-- Profils et rôles
-- ------------------------------------------------------------
create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  public_id text not null unique default ('USR-' || lpad(nextval('public.profile_code_seq')::text, 6, '0')),
  email text not null,
  first_name text not null default '',
  last_name text not null default '',
  role text not null default 'student' check (role in ('student','parent','teacher','admin','super_admin')),
  account_status text not null default 'active' check (account_status in ('active','disabled')),
  gender text check (gender is null or gender in ('Masculin','Féminin')),
  birth_date date,
  birth_place text,
  phone text,
  address text,
  father_name text,
  mother_name text,
  avatar_path text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create or replace function public.is_school_admin()
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role in ('admin','super_admin') and p.account_status = 'active'
  );
$$;

create or replace function public.is_school_super_admin()
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role = 'super_admin' and p.account_status = 'active'
  );
$$;


create or replace function public.is_active_school_user()
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.account_status = 'active'
  );
$$;

create or replace function public.is_school_staff()
returns boolean language sql stable security definer set search_path = public
as $$
  select exists (
    select 1 from public.profiles p
    where p.id = auth.uid() and p.role in ('teacher','admin','super_admin') and p.account_status = 'active'
  );
$$;

create or replace function public.handle_new_school_user()
returns trigger language plpgsql security definer set search_path = public
as $$
declare
  requested_role text;
begin
  requested_role := lower(coalesce(new.raw_user_meta_data->>'role', 'student'));
  if requested_role not in ('student','parent') then requested_role := 'student'; end if;

  insert into public.profiles (id, email, first_name, last_name, role)
  values (
    new.id,
    coalesce(new.email, ''),
    coalesce(new.raw_user_meta_data->>'first_name', ''),
    coalesce(new.raw_user_meta_data->>'last_name', ''),
    requested_role
  )
  on conflict (id) do update set email = excluded.email;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created_profile on auth.users;
create trigger on_auth_user_created_profile
after insert on auth.users
for each row execute procedure public.handle_new_school_user();

create or replace function public.protect_school_profile_privileges()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  new.updated_at := now();

  if new.id is distinct from old.id
     or new.public_id is distinct from old.public_id
     or new.email is distinct from old.email
     or new.created_at is distinct from old.created_at then
    raise exception 'Identifiants du profil non modifiables.';
  end if;

  if auth.uid() is not null then
    if old.role = 'super_admin' and not public.is_school_super_admin() then
      raise exception 'Le compte super administrateur est protégé.';
    end if;

    if not public.is_school_super_admin() and new.role is distinct from old.role then
      raise exception 'Seul le super administrateur peut modifier les rôles.';
    end if;

    if auth.uid() = old.id and not public.is_school_admin()
       and new.account_status is distinct from old.account_status then
      raise exception 'Vous ne pouvez pas modifier votre propre statut.';
    end if;

    if not public.is_school_admin() and auth.uid() is distinct from old.id then
      raise exception 'Modification non autorisée.';
    end if;
  end if;

  return new;
end;
$$;

drop trigger if exists protect_school_profile on public.profiles;
create trigger protect_school_profile
before update on public.profiles
for each row execute procedure public.protect_school_profile_privileges();

-- ------------------------------------------------------------
-- Classes, élèves et relations parents-enfants
-- ------------------------------------------------------------
create table if not exists public.school_classes (
  id uuid primary key default gen_random_uuid(),
  name text not null unique,
  level text not null,
  sort_order integer not null default 0,
  created_at timestamptz not null default now()
);

create table if not exists public.students (
  id uuid primary key default gen_random_uuid(),
  user_id uuid unique references public.profiles(id) on delete set null,
  application_id uuid unique,
  admission_number text not null unique default ('ELV-' || lpad(nextval('public.student_code_seq')::text, 6, '0')),
  first_name text not null,
  last_name text not null,
  gender text check (gender is null or gender in ('Masculin','Féminin')),
  birth_date date,
  phone text,
  class_name text references public.school_classes(name) on update cascade on delete set null,
  status text not null default 'active' check (status in ('active','inactive','transferred','graduated')),
  created_at timestamptz not null default now()
);

create table if not exists public.parent_student_links (
  id uuid primary key default gen_random_uuid(),
  parent_id uuid not null references public.profiles(id) on delete cascade,
  student_id uuid not null references public.students(id) on delete cascade,
  relationship text,
  created_at timestamptz not null default now(),
  unique(parent_id, student_id)
);

-- ------------------------------------------------------------
-- Admissions et demandes de passage
-- ------------------------------------------------------------
create table if not exists public.admission_applications (
  id uuid primary key default gen_random_uuid(),
  submitted_by uuid not null references public.profiles(id) on delete restrict,
  first_name text not null,
  last_name text not null,
  gender text not null check (gender in ('Masculin','Féminin')),
  birth_date date not null,
  phone text not null,
  email text,
  requested_class text not null references public.school_classes(name) on update cascade,
  country text not null default 'Bénin',
  department text not null,
  commune text not null,
  district text,
  village text,
  father_contact text,
  mother_contact text,
  guardian_contact text,
  document_paths text[] not null default '{}',
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.promotion_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  student_id uuid references public.students(id) on delete set null,
  first_name text not null,
  last_name text not null,
  requested_class text not null references public.school_classes(name) on update cascade,
  annual_average numeric(5,2) not null check (annual_average between 0 and 20),
  current_rank integer not null check (current_rank > 0),
  status text not null default 'pending' check (status in ('pending','approved','rejected')),
  reviewed_by uuid references public.profiles(id),
  reviewed_at timestamptz,
  created_at timestamptz not null default now()
);

-- ------------------------------------------------------------
-- Vie scolaire : personnel, annonces, notes et emploi du temps
-- ------------------------------------------------------------
create table if not exists public.school_staff (
  id uuid primary key default gen_random_uuid(),
  first_name text not null,
  last_name text not null,
  position text not null,
  subject text,
  phone text,
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.announcements (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  body text not null,
  is_published boolean not null default false,
  created_by uuid references public.profiles(id),
  published_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.grades (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete cascade,
  subject text not null,
  term text not null check (term in ('1er trimestre','2e trimestre','3e trimestre')),
  score numeric(5,2) not null check (score between 0 and 20),
  coefficient numeric(5,2) not null default 1 check (coefficient > 0),
  teacher_id uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  unique(student_id, subject, term)
);

create table if not exists public.timetable_entries (
  id uuid primary key default gen_random_uuid(),
  class_name text not null references public.school_classes(name) on update cascade on delete cascade,
  day_of_week smallint not null check (day_of_week between 1 and 5),
  subject text not null,
  start_time time not null,
  end_time time not null,
  teacher_name text,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now(),
  check (end_time > start_time)
);

-- ------------------------------------------------------------
-- Comptabilité, communication, bibliothèque et actualités
-- ------------------------------------------------------------
create table if not exists public.payments (
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null references public.students(id) on delete restrict,
  category text not null,
  amount numeric(14,2) not null check (amount > 0),
  payment_date date not null,
  reference text,
  recorded_by uuid not null references public.profiles(id),
  status text not null default 'pending' check (status in ('pending','confirmed','rejected')),
  confirmed_by uuid references public.profiles(id),
  confirmed_at timestamptz,
  created_at timestamptz not null default now()
);

create table if not exists public.contact_messages (
  id uuid primary key default gen_random_uuid(),
  sender_id uuid not null references public.profiles(id) on delete cascade,
  sender_name text not null,
  sender_email text not null,
  subject text not null,
  message text not null,
  is_read boolean not null default false,
  created_at timestamptz not null default now()
);

create table if not exists public.library_books (
  id uuid primary key default gen_random_uuid(),
  title text not null,
  author text,
  subject text not null,
  description text,
  book_code text unique,
  available_copies integer not null default 1 check (available_copies >= 0),
  is_active boolean not null default true,
  created_at timestamptz not null default now()
);

create table if not exists public.book_requests (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles(id) on delete cascade,
  book_id uuid not null references public.library_books(id) on delete restrict,
  status text not null default 'pending' check (status in ('pending','approved','rejected','returned')),
  created_at timestamptz not null default now()
);

create table if not exists public.news_posts (
  id uuid primary key default gen_random_uuid(),
  category text not null,
  title text not null,
  body text not null,
  source text,
  is_published boolean not null default false,
  created_by uuid references public.profiles(id),
  created_at timestamptz not null default now()
);

-- ------------------------------------------------------------
-- Relations parent-enfant et décisions d'admission
-- ------------------------------------------------------------
create or replace function public.review_admission_application(application_uuid uuid, decision text)
returns void language plpgsql security definer set search_path = public
as $$
declare
  application_row public.admission_applications%rowtype;
  applicant_role text;
  new_student_id uuid;
begin
  if not public.is_school_admin() then
    raise exception 'Action réservée à l’administration.';
  end if;
  if decision not in ('approved','rejected') then
    raise exception 'Décision invalide.';
  end if;

  select * into application_row
  from public.admission_applications
  where id = application_uuid
  for update;

  if not found then raise exception 'Dossier introuvable.'; end if;
  if application_row.status <> 'pending' then raise exception 'Ce dossier a déjà été traité.'; end if;

  update public.admission_applications
  set status = decision, reviewed_by = auth.uid(), reviewed_at = now()
  where id = application_uuid;

  if decision = 'approved' then
    select role into applicant_role from public.profiles where id = application_row.submitted_by;
    insert into public.students (
      user_id, application_id, first_name, last_name, gender, birth_date,
      phone, class_name, status
    ) values (
      case when applicant_role = 'student'
        and not exists (select 1 from public.students s where s.user_id = application_row.submitted_by)
        then application_row.submitted_by else null end,
      application_row.id, application_row.first_name, application_row.last_name,
      application_row.gender, application_row.birth_date, application_row.phone,
      application_row.requested_class, 'active'
    ) returning id into new_student_id;

    if applicant_role = 'parent' then
      insert into public.parent_student_links(parent_id, student_id, relationship)
      values (application_row.submitted_by, new_student_id, 'Parent / tuteur')
      on conflict(parent_id, student_id) do nothing;
    end if;
  end if;
end;
$$;

-- ------------------------------------------------------------
-- Index pour les consultations usuelles
-- ------------------------------------------------------------
create index if not exists idx_students_user_id on public.students(user_id);
create index if not exists idx_students_class on public.students(class_name);
create index if not exists idx_parent_links_parent on public.parent_student_links(parent_id);
create index if not exists idx_admissions_submitter on public.admission_applications(submitted_by, created_at desc);
create index if not exists idx_payments_student on public.payments(student_id, created_at desc);
create index if not exists idx_grades_student_term on public.grades(student_id, term);
create index if not exists idx_announcements_published on public.announcements(is_published, published_at desc);
create index if not exists idx_timetable_class_day on public.timetable_entries(class_name, day_of_week, start_time);

-- ------------------------------------------------------------
-- RLS : tout est fermé par défaut, puis ouvert par rôle/propriétaire.
-- ------------------------------------------------------------
alter table public.profiles enable row level security;
alter table public.school_classes enable row level security;
alter table public.students enable row level security;
alter table public.parent_student_links enable row level security;
alter table public.admission_applications enable row level security;
alter table public.promotion_requests enable row level security;
alter table public.school_staff enable row level security;
alter table public.announcements enable row level security;
alter table public.grades enable row level security;
alter table public.timetable_entries enable row level security;
alter table public.payments enable row level security;
alter table public.contact_messages enable row level security;
alter table public.library_books enable row level security;
alter table public.book_requests enable row level security;
alter table public.news_posts enable row level security;

-- Les privilèges SQL ne remplacent jamais les politiques RLS.
revoke all on public.profiles, public.school_classes, public.students, public.parent_student_links,
  public.admission_applications, public.promotion_requests, public.school_staff,
  public.announcements, public.grades, public.timetable_entries, public.payments,
  public.contact_messages, public.library_books, public.book_requests, public.news_posts from public, anon;
revoke all on sequence public.profile_code_seq, public.student_code_seq from public, anon;

grant usage on schema public to authenticated;
grant select, update on public.profiles to authenticated;
grant select on public.school_classes, public.school_staff, public.announcements,
  public.library_books, public.news_posts to authenticated;
grant select, insert, update, delete on public.students, public.parent_student_links,
  public.admission_applications, public.promotion_requests, public.grades,
  public.timetable_entries, public.payments, public.contact_messages,
  public.book_requests, public.school_staff, public.announcements,
  public.library_books, public.news_posts to authenticated;
grant execute on function public.review_admission_application(uuid,text) to authenticated;
grant execute on function public.is_school_admin() to authenticated;
grant execute on function public.is_school_super_admin() to authenticated;
grant execute on function public.is_school_staff() to authenticated;
grant execute on function public.is_active_school_user() to authenticated;
revoke all on function public.review_admission_application(uuid,text) from public, anon;
revoke all on function public.is_school_admin() from public, anon;
revoke all on function public.is_school_super_admin() from public, anon;
revoke all on function public.is_school_staff() from public, anon;
revoke all on function public.is_active_school_user() from public, anon;
revoke all on function public.handle_new_school_user() from public, anon, authenticated;
revoke all on function public.protect_school_profile_privileges() from public, anon, authenticated;

-- Profils : chaque personne voit son profil ; l'administration gère les comptes.
drop policy if exists profiles_select_self_or_admin on public.profiles;
create policy profiles_select_self_or_admin on public.profiles for select to authenticated
using (id = auth.uid() or public.is_school_admin());
drop policy if exists profiles_update_self_or_admin on public.profiles;
create policy profiles_update_self_or_admin on public.profiles for update to authenticated
using ((id = auth.uid() and public.is_active_school_user()) or public.is_school_admin())
with check ((id = auth.uid() and public.is_active_school_user()) or public.is_school_admin());

-- Référentiel de classes : lecture par comptes connectés, édition par admin.
drop policy if exists classes_read_authenticated on public.school_classes;
create policy classes_read_authenticated on public.school_classes for select to authenticated using (public.is_active_school_user());
drop policy if exists classes_admin_manage on public.school_classes;
create policy classes_admin_manage on public.school_classes for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

-- Élèves : l'élève, ses parents rattachés, le personnel et l'administration.
drop policy if exists students_read_authorized on public.students;
create policy students_read_authorized on public.students for select to authenticated
using (
  (public.is_active_school_user() and (
    user_id = auth.uid()
    or exists (select 1 from public.parent_student_links l where l.student_id = students.id and l.parent_id = auth.uid())
  ))
  or public.is_school_staff()
);
drop policy if exists students_admin_manage on public.students;
create policy students_admin_manage on public.students for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

-- Liens parent-enfant : lecture du lien propre, gestion réservée à l'administration.
drop policy if exists parent_links_read_own on public.parent_student_links;
create policy parent_links_read_own on public.parent_student_links for select to authenticated
using ((parent_id = auth.uid() and public.is_active_school_user()) or public.is_school_admin());
drop policy if exists parent_links_admin_manage on public.parent_student_links;
create policy parent_links_admin_manage on public.parent_student_links for all to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

-- Admissions : soumission et consultation personnelle ; traitement par admin.
drop policy if exists admissions_read_own_or_admin on public.admission_applications;
create policy admissions_read_own_or_admin on public.admission_applications for select to authenticated
using ((submitted_by = auth.uid() and public.is_active_school_user()) or public.is_school_admin());
drop policy if exists admissions_insert_own on public.admission_applications;
create policy admissions_insert_own on public.admission_applications for insert to authenticated
with check (submitted_by = auth.uid() and public.is_active_school_user() and status = 'pending');
drop policy if exists admissions_admin_update on public.admission_applications;
create policy admissions_admin_update on public.admission_applications for update to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());
drop policy if exists admissions_admin_delete on public.admission_applications;
create policy admissions_admin_delete on public.admission_applications for delete to authenticated using (public.is_school_admin());

-- Passage de classe.
drop policy if exists promotion_read_own_or_admin on public.promotion_requests;
create policy promotion_read_own_or_admin on public.promotion_requests for select to authenticated using ((user_id = auth.uid() and public.is_active_school_user()) or public.is_school_admin());
drop policy if exists promotion_insert_own on public.promotion_requests;
create policy promotion_insert_own on public.promotion_requests for insert to authenticated with check (user_id = auth.uid() and public.is_active_school_user() and status = 'pending');
drop policy if exists promotion_admin_manage on public.promotion_requests;
create policy promotion_admin_manage on public.promotion_requests for all to authenticated using (public.is_school_admin()) with check (public.is_school_admin());

-- Personnel : liste visible par les utilisateurs ; administration seule pour l'édition.
drop policy if exists staff_read_authenticated on public.school_staff;
create policy staff_read_authenticated on public.school_staff for select to authenticated using (public.is_active_school_user());
drop policy if exists staff_admin_manage on public.school_staff;
create policy staff_admin_manage on public.school_staff for all to authenticated using (public.is_school_admin()) with check (public.is_school_admin());

-- Annonces.
drop policy if exists announcements_read_published on public.announcements;
create policy announcements_read_published on public.announcements for select to authenticated using ((is_published and public.is_active_school_user()) or public.is_school_admin());
drop policy if exists announcements_admin_manage on public.announcements;
create policy announcements_admin_manage on public.announcements for all to authenticated using (public.is_school_admin()) with check (public.is_school_admin());

-- Notes : visibles uniquement par l'élève concerné, son parent et le personnel autorisé.
drop policy if exists grades_read_authorized on public.grades;
create policy grades_read_authorized on public.grades for select to authenticated
using (
  public.is_school_staff()
  or (public.is_active_school_user() and (
    exists (select 1 from public.students s where s.id = grades.student_id and s.user_id = auth.uid())
    or exists (select 1 from public.parent_student_links l where l.student_id = grades.student_id and l.parent_id = auth.uid())
  ))
);
drop policy if exists grades_staff_insert on public.grades;
create policy grades_staff_insert on public.grades for insert to authenticated
with check (public.is_school_staff() and (public.is_school_admin() or teacher_id = auth.uid()));
drop policy if exists grades_admin_manage on public.grades;
create policy grades_admin_manage on public.grades for update to authenticated using (public.is_school_admin()) with check (public.is_school_admin());
drop policy if exists grades_admin_delete on public.grades;
create policy grades_admin_delete on public.grades for delete to authenticated using (public.is_school_admin());

-- Emploi du temps.
drop policy if exists timetable_read_authenticated on public.timetable_entries;
create policy timetable_read_authenticated on public.timetable_entries for select to authenticated using (public.is_active_school_user());
drop policy if exists timetable_admin_manage on public.timetable_entries;
create policy timetable_admin_manage on public.timetable_entries for all to authenticated using (public.is_school_admin()) with check (public.is_school_admin());

-- Paiements : accès au dossier élève rattaché ; confirmation par admin.
drop policy if exists payments_read_authorized on public.payments;
create policy payments_read_authorized on public.payments for select to authenticated
using (
  public.is_school_admin()
  or (public.is_active_school_user() and (
    exists (select 1 from public.students s where s.id = payments.student_id and s.user_id = auth.uid())
    or exists (select 1 from public.parent_student_links l where l.student_id = payments.student_id and l.parent_id = auth.uid())
  ))
);
drop policy if exists payments_insert_authorized on public.payments;
create policy payments_insert_authorized on public.payments for insert to authenticated
with check (
  recorded_by = auth.uid() and public.is_active_school_user() and status = 'pending'
  and (
    exists (select 1 from public.students s where s.id = payments.student_id and s.user_id = auth.uid())
    or exists (select 1 from public.parent_student_links l where l.student_id = payments.student_id and l.parent_id = auth.uid())
  )
);
drop policy if exists payments_admin_update on public.payments;
create policy payments_admin_update on public.payments for update to authenticated
using (public.is_school_admin()) with check (public.is_school_admin());

-- Messages : créateur et administration.
drop policy if exists messages_read_own_or_admin on public.contact_messages;
create policy messages_read_own_or_admin on public.contact_messages for select to authenticated using ((sender_id = auth.uid() and public.is_active_school_user()) or public.is_school_admin());
drop policy if exists messages_insert_own on public.contact_messages;
create policy messages_insert_own on public.contact_messages for insert to authenticated with check (sender_id = auth.uid() and public.is_active_school_user());
drop policy if exists messages_admin_update on public.contact_messages;
create policy messages_admin_update on public.contact_messages for update to authenticated using (public.is_school_admin()) with check (public.is_school_admin());

-- Bibliothèque et demandes d'ouvrages.
drop policy if exists books_read_active on public.library_books;
create policy books_read_active on public.library_books for select to authenticated using ((is_active and public.is_active_school_user()) or public.is_school_admin());
drop policy if exists books_admin_manage on public.library_books;
create policy books_admin_manage on public.library_books for all to authenticated using (public.is_school_admin()) with check (public.is_school_admin());
drop policy if exists book_requests_read_own on public.book_requests;
create policy book_requests_read_own on public.book_requests for select to authenticated using ((user_id = auth.uid() and public.is_active_school_user()) or public.is_school_admin());
drop policy if exists book_requests_insert_own on public.book_requests;
create policy book_requests_insert_own on public.book_requests for insert to authenticated with check (user_id = auth.uid() and public.is_active_school_user() and status = 'pending');
drop policy if exists book_requests_admin_manage on public.book_requests;
create policy book_requests_admin_manage on public.book_requests for all to authenticated using (public.is_school_admin()) with check (public.is_school_admin());

-- Actualités.
drop policy if exists news_read_published on public.news_posts;
create policy news_read_published on public.news_posts for select to authenticated using ((is_published and public.is_active_school_user()) or public.is_school_admin());
drop policy if exists news_admin_manage on public.news_posts;
create policy news_admin_manage on public.news_posts for all to authenticated using (public.is_school_admin()) with check (public.is_school_admin());

-- ------------------------------------------------------------
-- Stockage : documents privés, pas d'URL publique permanente.
-- ------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('school-documents','school-documents',false,10485760,array['image/jpeg','image/png','image/webp','application/pdf'])
on conflict (id) do update set public=false, file_size_limit=10485760,
  allowed_mime_types=array['image/jpeg','image/png','image/webp','application/pdf'];

 drop policy if exists school_documents_upload_own on storage.objects;
create policy school_documents_upload_own on storage.objects for insert to authenticated
with check (
  bucket_id = 'school-documents'
  and split_part(name,'/',1) = auth.uid()::text
  and public.is_active_school_user()
);
 drop policy if exists school_documents_read_owner_or_admin on storage.objects;
create policy school_documents_read_owner_or_admin on storage.objects for select to authenticated
using (
  bucket_id = 'school-documents'
  and ((split_part(name,'/',1) = auth.uid()::text and public.is_active_school_user()) or public.is_school_admin())
);
 drop policy if exists school_documents_delete_owner_or_admin on storage.objects;
create policy school_documents_delete_owner_or_admin on storage.objects for delete to authenticated
using (
  bucket_id = 'school-documents'
  and ((split_part(name,'/',1) = auth.uid()::text and public.is_active_school_user()) or public.is_school_admin())
);

-- ------------------------------------------------------------
-- Classes et ouvrages initiaux : exemples modifiables par l'administration.
-- ------------------------------------------------------------
insert into public.school_classes(name,level,sort_order) values
('6e','Sixième',10),('5e','Cinquième',20),('4e','Quatrième',30),('3e','Troisième',40),
('2nde A','Seconde',50),('2nde B','Seconde',51),('2nde C','Seconde',52),('2nde D','Seconde',53),
('1ère A','Première',60),('1ère B','Première',61),('1ère C','Première',62),('1ère D','Première',63),
('Tle A','Terminale',70),('Tle B','Terminale',71),('Tle C','Terminale',72),('Tle D','Terminale',73)
on conflict(name) do nothing;

insert into public.library_books(title,author,subject,description,book_code,available_copies,is_active) values
('Grammaire française','Édition scolaire','Français','Ouvrage de référence pour les bases grammaticales.','FR-001',5,true),
('Mathématiques collège','Collection pédagogique','Mathématiques','Exercices et notions de mathématiques.','MA-001',5,true),
('Sciences de la vie et de la Terre','Édition scolaire','Sciences','Notions fondamentales de SVT.','SVT-001',3,true),
('Histoire et géographie','Collection pédagogique','Histoire-Géographie','Repères historiques et géographiques.','HG-001',3,true),
('English for learners','School Edition','Langues','Ressources de base pour apprendre l’anglais.','EN-001',4,true)
on conflict do nothing;

-- ------------------------------------------------------------
-- CRÉATION DU PREMIER ADMINISTRATEUR
-- 1) Créez d'abord un compte normal depuis le site.
-- 2) Remplacez l'adresse ci-dessous et exécutez uniquement cette requête.
-- 3) Ne publiez jamais une clé service_role dans les fichiers du site.
-- ------------------------------------------------------------
-- update public.profiles set role = 'super_admin' where email = 'votre.email@example.com';

