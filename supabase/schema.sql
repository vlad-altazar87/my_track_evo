-- ============================================================
-- My Track Evo — схема базы Supabase.
-- Выполните целиком в Dashboard -> SQL Editor -> New query.
-- Скрипт идемпотентен: его можно запускать повторно.
-- ============================================================

-- ---------- Профили ----------
create table if not exists public.profiles (
  id uuid primary key references auth.users (id) on delete cascade,
  display_name text not null default '',
  created_at timestamptz not null default now()
);

-- Автоматическое создание профиля при регистрации.
create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer set search_path = public
as $$
begin
  insert into public.profiles (id, display_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'display_name', ''))
  on conflict (id) do nothing;
  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
  after insert on auth.users
  for each row execute function public.handle_new_user();

-- ---------- Разделы ----------
create table if not exists public.sections (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references auth.users (id) on delete cascade,
  name text not null,
  position integer not null default 0,
  created_at timestamptz not null default now()
);
create index if not exists sections_user_idx on public.sections (user_id, position);

-- ---------- Карточки ----------
create table if not exists public.cards (
  id uuid primary key default gen_random_uuid(),
  section_id uuid not null references public.sections (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  title text not null default '',
  description text not null default '',
  status text not null default 'todo' check (status in ('todo', 'doing', 'done')),
  color text not null default 'grey',
  image_path text,
  position double precision not null default 0,
  created_at timestamptz not null default now(),
  started_at timestamptz,
  done_at timestamptz,
  archived_at timestamptz
);
create index if not exists cards_section_idx on public.cards (section_id, status, position);
create index if not exists cards_user_idx on public.cards (user_id);

-- Отметка «Начата» для баз, созданных до её появления.
alter table public.cards add column if not exists started_at timestamptz;

-- Распорядок дня: начало/конец карточки в минутах от полуночи (0..1440).
-- null — карточка не в распорядке. Для баз, созданных до появления функции.
alter table public.cards add column if not exists schedule_start integer;
alter table public.cards add column if not exists schedule_end integer;

-- ---------- RLS: каждый видит только свои данные ----------
alter table public.profiles enable row level security;
alter table public.sections enable row level security;
alter table public.cards enable row level security;

drop policy if exists "profiles_own" on public.profiles;
create policy "profiles_own" on public.profiles
  for all using (id = auth.uid()) with check (id = auth.uid());

drop policy if exists "sections_own" on public.sections;
create policy "sections_own" on public.sections
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

drop policy if exists "cards_own" on public.cards;
create policy "cards_own" on public.cards
  for all using (user_id = auth.uid()) with check (user_id = auth.uid());

-- ---------- Хранилище картинок ----------
insert into storage.buckets (id, name, public)
values ('card-images', 'card-images', false)
on conflict (id) do nothing;

drop policy if exists "card_images_own" on storage.objects;
create policy "card_images_own" on storage.objects
  for all using (
    bucket_id = 'card-images' and (storage.foldername(name))[1] = auth.uid()::text
  ) with check (
    bucket_id = 'card-images' and (storage.foldername(name))[1] = auth.uid()::text
  );

-- ---------- Удаление профиля (кнопка в настройках) ----------
-- Картинки клиент удаляет через Storage API ДО вызова этой функции:
-- Supabase запрещает прямой SQL-delete из storage.objects.
create or replace function public.delete_account()
returns void
language plpgsql
security definer set search_path = public
as $$
declare
  uid uuid := auth.uid();
begin
  if uid is null then
    raise exception 'Not authenticated';
  end if;
  delete from auth.users where id = uid; -- каскадно удалит профиль, разделы, карточки
end;
$$;

revoke all on function public.delete_account() from public, anon;
grant execute on function public.delete_account() to authenticated;

-- ---------- Realtime (синхронизация между устройствами) ----------
do $$
begin
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and tablename = 'sections'
  ) then
    alter publication supabase_realtime add table public.sections;
  end if;
  if not exists (
    select 1 from pg_publication_tables
    where pubname = 'supabase_realtime' and tablename = 'cards'
  ) then
    alter publication supabase_realtime add table public.cards;
  end if;
end;
$$;
