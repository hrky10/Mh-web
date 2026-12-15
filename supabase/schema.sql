-- =====================================================================
--  MH – databáza pre administráciu webu
--  Spusti celý tento súbor naraz v Supabase: SQL Editor → New query → Run.
--  Súbor sa dá spustiť aj opakovane (nič nezduplikuje a texty neprepíše).
-- =====================================================================

create extension if not exists pgcrypto;

-- ---------------------------------------------------------------------
-- 1) ADMINISTRÁTORI – kto smie upravovať web (podľa e-mailu / Gmailu)
-- ---------------------------------------------------------------------
create table if not exists public.admins (
  email      text primary key,
  created_at timestamptz not null default now()
);

create or replace function public.is_admin()
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (
    select 1 from public.admins a
    where lower(a.email) = lower(coalesce(auth.jwt() ->> 'email', ''))
  );
$$;
grant execute on function public.is_admin() to anon, authenticated;

-- ---------------------------------------------------------------------
-- 2) PROJEKTY
-- ---------------------------------------------------------------------
create table if not exists public.projects (
  id             uuid primary key default gen_random_uuid(),
  kat            text not null default 'cnc' check (kat in ('cnc', 'foerder', 'verpackung')),
  title_de       text not null default '',
  title_sk       text not null default '',
  desc_de        text not null default '',
  desc_sk        text not null default '',
  ort            text not null default '',
  cover_photo_id uuid,
  published      boolean not null default false,
  sort           integer not null default 0,
  created_at     timestamptz not null default now(),
  updated_at     timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 3) FOTOGRAFIE (súbory sú v Storage, bucket "fotky")
-- ---------------------------------------------------------------------
create table if not exists public.photos (
  id         uuid primary key default gen_random_uuid(),
  project_id uuid references public.projects (id) on delete set null,
  path       text not null,
  thumb_path text not null,
  width      integer,
  height     integer,
  sort       integer not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists photos_project_idx on public.photos (project_id, sort);
create index if not exists projects_sort_idx on public.projects (sort);

do $$
begin
  if not exists (select 1 from pg_constraint where conname = 'projects_cover_fk') then
    alter table public.projects
      add constraint projects_cover_fk foreign key (cover_photo_id)
      references public.photos (id) on delete set null;
  end if;
end $$;

-- ---------------------------------------------------------------------
-- 4) TEXTY WEBU (SK + DE) a kontaktné údaje
-- ---------------------------------------------------------------------
create table if not exists public.texts (
  key        text primary key,
  grp        text not null,
  label      text not null,
  de         text not null default '',
  sk         text not null default '',
  single     boolean not null default false,   -- jedna hodnota pre oba jazyky (telefón, e-mail…)
  multiline  boolean not null default false,
  sort       integer not null default 0,
  updated_at timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- 5) POSLEDNÁ AKTIVITA v administrácii
-- ---------------------------------------------------------------------
create table if not exists public.activity (
  id         bigint generated always as identity primary key,
  created_at timestamptz not null default now(),
  user_email text not null default coalesce(auth.jwt() ->> 'email', ''),
  action     text not null,
  label      text not null default ''
);

-- ---------------------------------------------------------------------
-- 6) ZMENA PORADIA (jedným volaním)
-- ---------------------------------------------------------------------
create or replace function public.reorder_projects(ids uuid[])
returns void
language sql
security invoker
set search_path = public
as $$
  update public.projects p
     set sort = t.ord
    from unnest(ids) with ordinality as t (id, ord)
   where p.id = t.id;
$$;

create or replace function public.reorder_photos(ids uuid[])
returns void
language sql
security invoker
set search_path = public
as $$
  update public.photos ph
     set sort = t.ord
    from unnest(ids) with ordinality as t (id, ord)
   where ph.id = t.id;
$$;
grant execute on function public.reorder_projects(uuid[]) to authenticated;
grant execute on function public.reorder_photos(uuid[]) to authenticated;

-- ---------------------------------------------------------------------
-- 7) ROW LEVEL SECURITY – verejnosť len číta publikované, zapisuje len admin
-- ---------------------------------------------------------------------
alter table public.admins   enable row level security;
alter table public.projects enable row level security;
alter table public.photos   enable row level security;
alter table public.texts    enable row level security;
alter table public.activity enable row level security;

drop policy if exists "admins_self_read" on public.admins;
create policy "admins_self_read" on public.admins
  for select to authenticated
  using (lower(email) = lower(coalesce(auth.jwt() ->> 'email', '')));

drop policy if exists "projects_read" on public.projects;
create policy "projects_read" on public.projects
  for select using (published or public.is_admin());
drop policy if exists "projects_insert" on public.projects;
create policy "projects_insert" on public.projects
  for insert to authenticated with check (public.is_admin());
drop policy if exists "projects_update" on public.projects;
create policy "projects_update" on public.projects
  for update to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "projects_delete" on public.projects;
create policy "projects_delete" on public.projects
  for delete to authenticated using (public.is_admin());

drop policy if exists "photos_read" on public.photos;
create policy "photos_read" on public.photos
  for select using (
    public.is_admin()
    or exists (select 1 from public.projects p where p.id = photos.project_id and p.published)
  );
drop policy if exists "photos_insert" on public.photos;
create policy "photos_insert" on public.photos
  for insert to authenticated with check (public.is_admin());
drop policy if exists "photos_update" on public.photos;
create policy "photos_update" on public.photos
  for update to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "photos_delete" on public.photos;
create policy "photos_delete" on public.photos
  for delete to authenticated using (public.is_admin());

drop policy if exists "texts_read" on public.texts;
create policy "texts_read" on public.texts
  for select using (true);
drop policy if exists "texts_insert" on public.texts;
create policy "texts_insert" on public.texts
  for insert to authenticated with check (public.is_admin());
drop policy if exists "texts_update" on public.texts;
create policy "texts_update" on public.texts
  for update to authenticated using (public.is_admin()) with check (public.is_admin());

drop policy if exists "activity_read" on public.activity;
create policy "activity_read" on public.activity
  for select to authenticated using (public.is_admin());
drop policy if exists "activity_insert" on public.activity;
create policy "activity_insert" on public.activity
  for insert to authenticated with check (public.is_admin());

-- ---------------------------------------------------------------------
-- 8) STORAGE – bucket "fotky" (verejné čítanie, zápis len admin)
-- ---------------------------------------------------------------------
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('fotky', 'fotky', true, 10485760, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do update
  set public = true, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists "fotky_admin_select" on storage.objects;
create policy "fotky_admin_select" on storage.objects
  for select to authenticated using (bucket_id = 'fotky' and public.is_admin());
drop policy if exists "fotky_admin_insert" on storage.objects;
create policy "fotky_admin_insert" on storage.objects
  for insert to authenticated with check (bucket_id = 'fotky' and public.is_admin());
drop policy if exists "fotky_admin_update" on storage.objects;
create policy "fotky_admin_update" on storage.objects
  for update to authenticated using (bucket_id = 'fotky' and public.is_admin());
drop policy if exists "fotky_admin_delete" on storage.objects;
create policy "fotky_admin_delete" on storage.objects
  for delete to authenticated using (bucket_id = 'fotky' and public.is_admin());

-- ---------------------------------------------------------------------
-- 9) PREDVOLENÉ TEXTY (aktuálny obsah webu). Existujúce sa neprepíšu.
-- ---------------------------------------------------------------------
insert into public.texts (key, grp, label, de, sk, single, multiline, sort) values
  ('hero.eyebrow',      'hero', 'Malý nadpis nad titulkom', 'Mechanische Montage · DE & SK', 'Mechanická montáž · DE a SK', false, false, 10),
  ('hero.h1',           'hero', 'Hlavný nadpis (biela časť)', 'Wir montieren Ihre Maschinen.', 'Montujeme vaše stroje.', false, false, 20),
  ('hero.h1_accent',    'hero', 'Hlavný nadpis (modrá časť)', 'Präzise.', 'Presne.', false, false, 30),
  ('hero.lead',         'hero', 'Popis pod nadpisom', 'CNC-Maschinen, Fördertechnik und Verpackungsmaschinen – Aufbau, Ausrichtung und Übergabe aus einer Hand. Termintreu.', 'CNC stroje, dopravníky a baliace stroje – montáž, vyrovnanie a odovzdanie od jedného montážnika. Načas.', false, true, 40),
  ('hero.cta1',         'hero', 'Tlačidlo 1', 'Anfrage senden', 'Poslať dopyt', false, false, 50),
  ('hero.cta2',         'hero', 'Tlačidlo 2', 'Projekte ansehen', 'Pozrieť projekty', false, false, 60),

  ('svc.title',         'svc', 'Nadpis sekcie', 'Was wir montieren.', 'Čo montujeme.', false, false, 10),
  ('svc.title_em',      'svc', 'Nadpis – sivá časť', 'Und wie.', 'A ako.', false, false, 20),
  ('svc.lead',          'svc', 'Popis sekcie', 'Ein Ansprechpartner für den mechanischen Teil – vom Abladen bis zur Abnahme.', 'Jeden partner na mechanickú časť – od vyloženia po odovzdanie.', false, true, 30),
  ('svc.1.title',       'svc', 'Služba 1 – názov', 'CNC-Maschinen', 'CNC stroje', false, false, 40),
  ('svc.1.text',        'svc', 'Služba 1 – popis', 'Bearbeitungszentren, Dreh- und Fräsmaschinen.', 'Obrábacie centrá, sústruhy a frézky.', false, false, 41),
  ('svc.2.title',       'svc', 'Služba 2 – názov', 'Fördertechnik', 'Dopravníky', false, false, 50),
  ('svc.2.text',        'svc', 'Služba 2 – popis', 'Band-, Rollen- und Kettenförderer, Übergaben.', 'Pásové, valčekové a reťazové dopravníky.', false, false, 51),
  ('svc.3.title',       'svc', 'Služba 3 – názov', 'Verpackungsmaschinen', 'Baliace stroje', false, false, 60),
  ('svc.3.text',        'svc', 'Služba 3 – popis', 'Kartonierer, Palettierer, Wickler, Endverpackung.', 'Kartónovacie, paletizačné a ovíjacie stroje.', false, false, 61),
  ('svc.5.title',       'svc', 'Služba 5 – názov', 'Maschinenverlagerung', 'Premiestnenie strojov', false, false, 80),
  ('svc.5.text',        'svc', 'Služba 5 – popis', 'Demontage, Transportvorbereitung, Wiederaufbau.', 'Demontáž, príprava na prepravu, spätná montáž.', false, false, 81),
  ('svc.6.title',       'svc', 'Služba 6 – názov', 'Service & Umbau', 'Servis a úpravy', false, false, 90),
  ('svc.6.text',        'svc', 'Služba 6 – popis', 'Nacharbeiten, Teiletausch, kurzfristige Einsätze.', 'Dodatočné práce, výmena dielov, rýchle výjazdy.', false, false, 91),

  ('proj.title',        'proj', 'Nadpis sekcie', 'Aus unserer Arbeit.', 'Z našej práce.', false, false, 10),
  ('proj.title_em',     'proj', 'Nadpis – sivá časť', 'Vor Ort.', 'Priamo na mieste.', false, false, 20),

  ('contact.title',     'contact', 'Nadpis sekcie', 'Nächste Montage', 'Plánujete ďalšiu', false, false, 10),
  ('contact.title_em',  'contact', 'Nadpis – sivá časť', 'planen?', 'montáž?', false, false, 20),
  ('contact.lead',      'contact', 'Popis', 'Maschine, Standort und Zeitraum genügen – Sie erhalten ein Angebot, abgerechnet pro Kalenderwoche.', 'Stačí stroj, miesto a termín – dostanete ponuku, fakturované po kalendárnych týždňoch.', false, true, 30),
  ('contact.btn',       'contact', 'Tlačidlo formulára', 'Anfrage senden', 'Odoslať dopyt', false, false, 40),

  ('data.phone',        'data', 'Telefón (napr. +421 900 123 456)', '+421 [TELEFÓN]', '+421 [TELEFÓN]', true, false, 10),
  ('data.email',        'data', 'E-mail (sem chodia dopyty z formulára)', '', '', true, false, 20),
  ('data.owner',        'data', 'Meno v pätičke', 'Marek [Priezvisko]', 'Marek [Priezvisko]', true, false, 30),
  ('data.ico',          'data', 'IČO', '[00000000]', '[00000000]', true, false, 40)
on conflict (key) do nothing;


-- ---------------------------------------------------------------------
-- 10) DOPYTY z kontaktného formulára (verejnosť len odosiela, číta len admin)
-- ---------------------------------------------------------------------
create table if not exists public.inquiries (
  id         uuid primary key default gen_random_uuid(),
  created_at timestamptz not null default now(),
  name       text not null check (char_length(name) between 1 and 200),
  firma      text not null default '' check (char_length(firma) <= 200),
  email      text not null check (char_length(email) between 3 and 200),
  art        text not null default '' check (char_length(art) <= 100),
  msg        text not null check (char_length(msg) between 1 and 5000),
  lang       text not null default '' check (char_length(lang) <= 5),
  is_read    boolean not null default false
);
create index if not exists inquiries_created_idx on public.inquiries (created_at desc);
alter table public.inquiries enable row level security;
drop policy if exists "inquiries_public_insert" on public.inquiries;
create policy "inquiries_public_insert" on public.inquiries
  for insert to anon, authenticated with check (is_read = false);
drop policy if exists "inquiries_admin_read" on public.inquiries;
create policy "inquiries_admin_read" on public.inquiries
  for select to authenticated using (public.is_admin());
drop policy if exists "inquiries_admin_update" on public.inquiries;
create policy "inquiries_admin_update" on public.inquiries
  for update to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "inquiries_admin_delete" on public.inquiries;
create policy "inquiries_admin_delete" on public.inquiries
  for delete to authenticated using (public.is_admin());
grant insert on public.inquiries to anon, authenticated;
grant select, update, delete on public.inquiries to authenticated;
delete from public.texts where key in ('svc.4.title', 'svc.4.text');


-- ---------------------------------------------------------------------
-- 11) E-MAILOVÉ UPOZORNENIE na nový dopyt (Edge Function notify-inquiry + Resend)
--     Edge Function: supabase/functions/notify-inquiry/index.ts (verify_jwt = false)
--     Secret v Supabase → Edge Functions → Secrets: RESEND_API_KEY
-- ---------------------------------------------------------------------
create extension if not exists pg_net;
alter table public.inquiries add column if not exists notified_at timestamptz;
alter table public.inquiries add column if not exists notify_error text;
drop policy if exists "inquiries_public_insert" on public.inquiries;
create policy "inquiries_public_insert" on public.inquiries
  for insert to anon, authenticated
  with check (is_read = false and notified_at is null and notify_error is null);
create or replace function public.notify_new_inquiry()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  perform net.http_post(
    url := 'https://lxyeetmdexjovxjthbdz.supabase.co/functions/v1/notify-inquiry',
    body := jsonb_build_object('id', new.id),
    headers := '{"Content-Type": "application/json"}'::jsonb,
    timeout_milliseconds := 10000);
  return new;
end; $$;
revoke execute on function public.notify_new_inquiry() from public, anon, authenticated;
drop trigger if exists inquiries_notify on public.inquiries;
create trigger inquiries_notify after insert on public.inquiries
  for each row execute function public.notify_new_inquiry();


-- ---------------------------------------------------------------------
-- 12) KARIÉRA – pracovné ponuky
-- ---------------------------------------------------------------------
create table if not exists public.jobs (
  id uuid primary key default gen_random_uuid(),
  title_de text not null default '', title_sk text not null default '',
  place text not null default '',
  kind_de text not null default '', kind_sk text not null default '',
  text_de text not null default '', text_sk text not null default '',
  photo_path text, thumb_path text,
  published boolean not null default false,
  sort integer not null default 0,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index if not exists jobs_sort_idx on public.jobs (sort);
alter table public.jobs enable row level security;
drop policy if exists "jobs_read" on public.jobs;
create policy "jobs_read" on public.jobs for select using (published or public.is_admin());
drop policy if exists "jobs_insert" on public.jobs;
create policy "jobs_insert" on public.jobs for insert to authenticated with check (public.is_admin());
drop policy if exists "jobs_update" on public.jobs;
create policy "jobs_update" on public.jobs for update to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "jobs_delete" on public.jobs;
create policy "jobs_delete" on public.jobs for delete to authenticated using (public.is_admin());
create or replace function public.reorder_jobs(ids uuid[])
returns void language sql security invoker set search_path = public as $$
  update public.jobs j set sort = t.ord from unnest(ids) with ordinality as t (id, ord) where j.id = t.id;
$$;
grant execute on function public.reorder_jobs(uuid[]) to authenticated;
insert into public.texts (key, grp, label, de, sk, single, multiline, sort) values
  ('jobs.title',    'jobs', 'Nadpis sekcie', 'Karriere bei MH.', 'Kariéra v MH.', false, false, 10),
  ('jobs.title_em', 'jobs', 'Nadpis – sivá časť', 'Wir suchen Verstärkung.', 'Hľadáme posily.', false, false, 20),
  ('jobs.lead',     'jobs', 'Popis sekcie', 'Sie montieren gerne präzise und sauber? Dann passen Sie zu uns.', 'Montujete radi presne a čisto? Potom patríte k nám.', false, true, 30),
  ('jobs.btn',      'jobs', 'Tlačidlo pri ponuke', 'Stelle ansehen', 'Zobraziť ponuku', false, false, 40),
  ('jobs.apply',    'jobs', 'Tlačidlo „Prihlásiť sa“', 'Jetzt bewerben', 'Mám záujem', false, false, 50),
  ('jobs.empty',    'jobs', 'Keď nie je žiadna ponuka – nadpis', 'Aktuell keine offenen Stellen.', 'Momentálne nemáme otvorené pozície.', false, false, 60),
  ('jobs.empty_text','jobs', 'Keď nie je žiadna ponuka – text', 'Sie möchten trotzdem bei uns arbeiten? Senden Sie uns eine Initiativbewerbung.', 'Chcete u nás aj tak pracovať? Pošlite nám nezáväzný záujem.', false, true, 70)
on conflict (key) do nothing;


-- ---------------------------------------------------------------------
-- 13) Jazykové doplnky (miesto ponuky v SK, SEO a ďalšie texty)
-- ---------------------------------------------------------------------
alter table public.jobs add column if not exists place_sk text not null default '';
insert into public.texts (key, grp, label, de, sk, single, multiline, sort) values
  ('proj.lead',    'proj',    'Popis', 'Einblicke in unsere Montagen und Installationen direkt vor Ort.', 'Ukážky našich montáží a inštalácií priamo u zákazníkov.', false, true, 30),
  ('proj.more',    'proj',    'Tlačidlo „všetky projekty“', 'Alle Projekte ansehen', 'Zobraziť všetky projekty', false, false, 40),
  ('proj.empty',   'proj',    'Text, keď nie sú projekty', 'Weitere Projekte folgen in Kürze.', 'Ďalšie projekty pripravujeme.', false, false, 50),
  ('contact.note', 'contact', 'Poznámka pod formulárom', 'Ihre Angaben verwenden wir ausschließlich zur Bearbeitung Ihrer Anfrage.', 'Vaše údaje použijeme výlučne na spracovanie dopytu.', false, false, 50),
  ('seo.title',    'seo',     'Názov stránky (Google, záložka)', 'MH – Maschinenmontage, CNC & Verpackungsanlagen', 'MH – Montáž strojov, CNC a baliacich liniek', false, false, 10),
  ('seo.desc',     'seo',     'Popis pre Google', 'Montage von CNC-Maschinen, Fördertechnik und Verpackungsanlagen. Mechanischer Aufbau, Ausrichtung und Installation in Deutschland und Europa.', 'Profesionálna mechanická montáž CNC strojov, dopravníkov a baliacich zariadení. Montáž, ustavenie a inštalácia strojov na Slovensku, v Nemecku a zahraničí.', false, true, 20)
on conflict (key) do nothing;

-- =====================================================================
--  POSLEDNÝ KROK – pridaj seba ako administrátora (svoj Gmail):
--
--    insert into public.admins (email) values ('tvoj.email@gmail.com');
--
-- =====================================================================
