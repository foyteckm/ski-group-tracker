-- Shared Regular clubs for Club Groups, Tele Club and Schuss Club.
-- Run once in the Supabase SQL Editor. Safe to run again: nothing is duplicated.
-- Custom clubs are not touched: they stay in app_state / tele_state / schuss_state.

-- ---------- tables ----------
create table if not exists public.clubs(
  id uuid primary key default gen_random_uuid(),
  app text not null check (app in ('alpine','tele','schuss')),
  name text not null,
  code text not null unique,
  created_by uuid not null default auth.uid(),
  created_at timestamptz not null default now());

create table if not exists public.club_members(
  club_id uuid not null references public.clubs(id) on delete cascade,
  user_id uuid not null default auth.uid() references auth.users(id) on delete cascade,
  name text not null default '',
  joined_at timestamptz not null default now(),
  primary key (club_id, user_id));

create table if not exists public.club_students(
  id uuid primary key default gen_random_uuid(),
  club_id uuid not null references public.clubs(id) on delete cascade,
  name text not null,
  goals text not null default '',
  level int check (level between 1 and 9),
  created_at timestamptz not null default now(),
  unique (id, club_id));
create index if not exists club_students_club on public.club_students(club_id);

create table if not exists public.club_notes(
  id uuid primary key default gen_random_uuid(),
  student_id uuid not null,
  club_id uuid not null references public.clubs(id) on delete cascade,
  author_id uuid not null default auth.uid(),
  author_name text not null default '',
  date date not null,
  conds jsonb not null default '[]',
  note text not null default '',
  created_at timestamptz not null default now(),
  -- a note's student must belong to the note's club
  foreign key (student_id, club_id) references public.club_students(id, club_id) on delete cascade);
create index if not exists club_notes_club on public.club_notes(club_id);

-- ---------- helpers ----------
create or replace function public.is_club_member(c uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from club_members where club_id = c and user_id = auth.uid())
$$;

create or replace function public.club_code() returns text
language plpgsql set search_path = public as $$
declare c text;
begin
  loop
    c := '';
    for i in 1..6 loop
      c := c || substr('ABCDEFGHJKLMNPQRSTUVWXYZ23456789', 1 + floor(random() * 32)::int, 1);
    end loop;
    exit when not exists(select 1 from clubs where code = c);
  end loop;
  return c;
end $$;

-- Create a club and become its first member.
create or replace function public.create_club(p_app text, p_name text, p_member_name text) returns public.clubs
language plpgsql security definer set search_path = public as $$
declare r clubs;
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  insert into clubs(app, name, code, created_by) values (p_app, trim(p_name), club_code(), auth.uid()) returning * into r;
  insert into club_members(club_id, user_id, name) values (r.id, auth.uid(), coalesce(p_member_name, ''));
  return r;
end $$;

-- Join a club with its code. Returns null if no club in this app has that code.
create or replace function public.join_club(p_app text, p_code text, p_member_name text) returns public.clubs
language plpgsql security definer set search_path = public as $$
declare r clubs;
begin
  if auth.uid() is null then raise exception 'Sign in first'; end if;
  select * into r from clubs where app = p_app and code = upper(trim(p_code));
  if not found then return null; end if;
  insert into club_members(club_id, user_id, name) values (r.id, auth.uid(), coalesce(p_member_name, ''))
    on conflict (club_id, user_id) do update set name = excluded.name;
  return r;
end $$;

revoke all on function public.club_code() from public, anon, authenticated;
revoke all on function public.is_club_member(uuid) from public, anon;
revoke all on function public.create_club(text, text, text) from public, anon;
revoke all on function public.join_club(text, text, text) from public, anon;
grant execute on function public.is_club_member(uuid) to authenticated;
grant execute on function public.create_club(text, text, text) to authenticated;
grant execute on function public.join_club(text, text, text) to authenticated;

-- ---------- row level security ----------
alter table public.clubs enable row level security;
alter table public.club_members enable row level security;
alter table public.club_students enable row level security;
alter table public.club_notes enable row level security;
revoke all on public.clubs, public.club_members, public.club_students, public.club_notes from anon;

-- Clubs: members see and rename; only the creator deletes. New clubs only via create_club().
revoke insert, update on public.clubs from authenticated;
grant update (name) on public.clubs to authenticated;
drop policy if exists clubs_select on public.clubs;
drop policy if exists clubs_update on public.clubs;
drop policy if exists clubs_delete on public.clubs;
create policy clubs_select on public.clubs for select to authenticated using (is_club_member(id));
create policy clubs_update on public.clubs for update to authenticated using (is_club_member(id)) with check (is_club_member(id));
create policy clubs_delete on public.clubs for delete to authenticated using (created_by = auth.uid());

-- Members: see your clubs' instructors; change your own name; leave. Joining only via join_club().
revoke insert, update on public.club_members from authenticated;
grant update (name) on public.club_members to authenticated;
drop policy if exists members_select on public.club_members;
drop policy if exists members_update on public.club_members;
drop policy if exists members_delete on public.club_members;
create policy members_select on public.club_members for select to authenticated using (is_club_member(club_id));
create policy members_update on public.club_members for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());
create policy members_delete on public.club_members for delete to authenticated using (user_id = auth.uid());

-- Students: any club instructor sees, adds and edits (name, goals, ski level). No deleting.
revoke delete on public.club_students from authenticated;
drop policy if exists students_select on public.club_students;
drop policy if exists students_insert on public.club_students;
drop policy if exists students_update on public.club_students;
create policy students_select on public.club_students for select to authenticated using (is_club_member(club_id));
create policy students_insert on public.club_students for insert to authenticated with check (is_club_member(club_id));
create policy students_update on public.club_students for update to authenticated using (is_club_member(club_id)) with check (is_club_member(club_id));

-- Notes: club instructors see all; you add, edit and delete only your own.
drop policy if exists notes_select on public.club_notes;
drop policy if exists notes_insert on public.club_notes;
drop policy if exists notes_update on public.club_notes;
drop policy if exists notes_delete on public.club_notes;
create policy notes_select on public.club_notes for select to authenticated using (is_club_member(club_id));
create policy notes_insert on public.club_notes for insert to authenticated with check (author_id = auth.uid() and is_club_member(club_id));
create policy notes_update on public.club_notes for update to authenticated using (author_id = auth.uid()) with check (author_id = auth.uid() and is_club_member(club_id));
create policy notes_delete on public.club_notes for delete to authenticated using (author_id = auth.uid());

-- ---------- move existing Regular club data (every account, all three apps) ----------
-- Each Regular club group becomes a club. Skiers become club students (matched by name),
-- their latest goals become shared goals, and each day's comment becomes a note.
-- Whole-group day comments stay in the instructor's own data (as "dnote").
-- The old data is left in place as a backup; the row is marked regular_migrated.
do $mig$
declare
  t record; r record; g jsonb; d jsonb; k jsonb;
  cmap jsonb; dn jsonb; extra jsonb; cid uuid; sid uuid; nm text;
begin
  for t in select * from (values ('app_state','alpine'), ('tele_state','tele'), ('schuss_state','schuss')) v(tbl, app) loop
    if to_regclass('public.' || t.tbl) is null then continue; end if;
    for r in execute format('select user_id, data from public.%I where data is not null and not coalesce((data->>''regular_migrated'')::boolean, false)', t.tbl) loop
      nm := coalesce(nullif(trim(r.data #>> '{profile,name}'), ''), 'Instructor');
      cmap := '{}'; dn := coalesce(r.data->'dnote', '{}');
      for g in select x from jsonb_array_elements(case when jsonb_typeof(r.data->'groups') = 'array' then r.data->'groups' else '[]' end) x loop
        if coalesce(g->>'type', '') <> 'dropin' then continue; end if;
        insert into clubs(app, name, code, created_by) values (t.app, coalesce(nullif(g->>'name', ''), 'Regular Club'), club_code(), r.user_id) returning id into cid;
        insert into club_members(club_id, user_id, name) values (cid, r.user_id, nm);
        cmap := cmap || jsonb_build_object(g->>'id', cid);
      end loop;
      for d in select x from jsonb_array_elements(case when jsonb_typeof(r.data->'drop') = 'array' then r.data->'drop' else '[]' end) x order by x->>'date' loop
        if not coalesce(cmap ? (d->>'gid'), false) or coalesce(d->>'date', '') = '' then continue; end if;
        cid := (cmap->>(d->>'gid'))::uuid;
        if coalesce(d->>'comment', '') <> '' then dn := dn || jsonb_build_object(cid::text || '|' || (d->>'date'), d->>'comment'); end if;
        for k in select x from jsonb_array_elements(coalesce(d->'skiers', '[]')) x loop
          if coalesce(trim(k->>'name'), '') = '' then continue; end if;
          select id into sid from club_students where club_id = cid and lower(name) = lower(trim(k->>'name')) limit 1;
          if sid is null then
            insert into club_students(club_id, name) values (cid, trim(k->>'name')) returning id into sid;
          else
            update club_students set name = trim(k->>'name') where id = sid; -- latest spelling wins
          end if;
          if coalesce(trim(k->>'goals'), '') <> '' then update club_students set goals = trim(k->>'goals') where id = sid; end if;
          insert into club_notes(student_id, club_id, author_id, author_name, date, conds, note)
            values (sid, cid, r.user_id, nm, (d->>'date')::date, coalesce(d->'conds', '[]'), coalesce(k->>'comment', ''));
        end loop;
      end loop;
      extra := jsonb_build_object('regular_migrated', true, 'dnote', dn);
      if cmap ? (r.data #>> '{day,gid}') then
        extra := extra || jsonb_build_object('day', jsonb_set(r.data->'day', '{gid}', to_jsonb(cmap->>(r.data #>> '{day,gid}'))));
      end if;
      execute format('update public.%I set data = data || $1, updated_at = now() where user_id = $2', t.tbl) using extra, r.user_id;
    end loop;
  end loop;
end $mig$;
