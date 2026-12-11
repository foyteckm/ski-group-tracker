-- One shared Regular club skier list per app (Club Groups = alpine, Tele Club = tele).
-- Run once in the Supabase SQL Editor, on top of shared-regular-clubs.sql. Safe to run again.
-- Only accounts with plan 'comp' or 'season' can see or write shared skiers and notes.
-- Custom clubs are not touched. Schuss Club is not shared: its notes go back into schuss_state.
-- The old club tables (clubs, club_members, club_students, club_notes) are left as a backup.
-- Instructors get access by entering the instructor access code in Settings (redeem_access_code below).

-- ---------- tables ----------
create table if not exists public.skiers(
  id uuid primary key default gen_random_uuid(),
  app text not null check (app in ('alpine','tele')),
  name text not null,
  goals text not null default '',
  level int check (level between 1 and 9),
  created_at timestamptz not null default now(),
  unique (id, app));
create index if not exists skiers_app on public.skiers(app);

create table if not exists public.skier_notes(
  id uuid primary key default gen_random_uuid(),
  skier_id uuid not null,
  app text not null,
  group_id text not null default '',   -- the author's own Regular club group (in their personal data)
  author_id uuid not null default auth.uid(),
  author_name text not null default '',
  date date not null,
  conds jsonb not null default '[]',
  note text not null default '',
  created_at timestamptz not null default now(),
  foreign key (skier_id, app) references public.skiers(id, app) on delete cascade);
create index if not exists skier_notes_app on public.skier_notes(app);

-- ---------- who has access ----------
create or replace function public.has_skier_access() returns boolean
language sql stable security definer set search_path = public as $$
  select exists(select 1 from accounts where user_id = auth.uid() and plan in ('comp','season'))
$$;
revoke all on function public.has_skier_access() from public, anon;
grant execute on function public.has_skier_access() to authenticated;

-- Instructor access code, entered in Settings. Only its SHA-256 hash is stored here (this repo is public).
-- The right code gives the signed-in account plan 'comp' for good (a 'season' plan is kept as it is).
-- To change the code: put the hash of the new code (lowercase) below and run this file again.
create or replace function public.redeem_access_code(p_code text) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then return false; end if;
  if encode(sha256(convert_to(lower(trim(coalesce(p_code, ''))), 'UTF8')), 'hex')
     <> 'accae9b5f2517eea6cf3947c18f84cea33b5bd7a3d4884f1a0924f211f7729ca' then
    return false;
  end if;
  insert into accounts(user_id, email, plan)
    select id, email, 'comp' from auth.users where id = auth.uid()
    on conflict (user_id) do update set plan = case when accounts.plan in ('comp','season') then accounts.plan else 'comp' end;
  return true;
end $$;
revoke all on function public.redeem_access_code(text) from public, anon;
grant execute on function public.redeem_access_code(text) to authenticated;

-- ---------- row level security ----------
alter table public.skiers enable row level security;
alter table public.skier_notes enable row level security;
revoke all on public.skiers, public.skier_notes from anon;
revoke delete on public.skiers from authenticated;

drop policy if exists skiers_select on public.skiers;
drop policy if exists skiers_insert on public.skiers;
drop policy if exists skiers_update on public.skiers;
create policy skiers_select on public.skiers for select to authenticated using (has_skier_access());
create policy skiers_insert on public.skiers for insert to authenticated with check (has_skier_access());
create policy skiers_update on public.skiers for update to authenticated using (has_skier_access()) with check (has_skier_access());

drop policy if exists notes_select on public.skier_notes;
drop policy if exists notes_insert on public.skier_notes;
drop policy if exists notes_update on public.skier_notes;
drop policy if exists notes_delete on public.skier_notes;
create policy notes_select on public.skier_notes for select to authenticated using (has_skier_access());
create policy notes_insert on public.skier_notes for insert to authenticated with check (author_id = auth.uid() and has_skier_access());
create policy notes_update on public.skier_notes for update to authenticated using (author_id = auth.uid() and has_skier_access()) with check (author_id = auth.uid() and has_skier_access());
create policy notes_delete on public.skier_notes for delete to authenticated using (author_id = auth.uid() and has_skier_access());

-- ---------- move data out of the club tables ----------
do $m$
declare
  c record; u record; n record; kv record;
  tbl text; doc jsonb; gid text; days jsonb; sk jsonb; j int; idx int; d text;
begin
  if to_regclass('public.club_notes') is null then return; end if;

  -- 1. Skiers: one per app and name. Goals and level come from the copy used most recently.
  insert into skiers(id, app, name, goals, level, created_at)
  select distinct on (cl.app, lower(trim(s.name))) s.id, cl.app, trim(s.name), s.goals, s.level, s.created_at
  from club_students s join clubs cl on cl.id = s.club_id
  where cl.app in ('alpine','tele')
    and not exists(select 1 from skiers x where x.app = cl.app and lower(x.name) = lower(trim(s.name)))
  order by cl.app, lower(trim(s.name)), (select max(cn.date) from club_notes cn where cn.student_id = s.id) desc nulls last, s.created_at desc
  on conflict (id) do nothing;

  -- 2. Each club becomes a personal Regular club group again for everyone who used it.
  for c in select * from clubs loop
    tbl := case c.app when 'alpine' then 'app_state' when 'tele' then 'tele_state' else 'schuss_state' end;
    if to_regclass('public.' || tbl) is null then continue; end if;
    for u in select distinct x.uid from (
        select user_id as uid from club_members where club_id = c.id
        union select author_id from club_notes where club_id = c.id
        union select c.created_by) x loop
      doc := null; gid := null;
      execute format('select data from public.%I where user_id = $1', tbl) into doc using u.uid;
      if doc is not null and u.uid = c.created_by then   -- the creator's original group, matched by name
        select x->>'id' into gid from jsonb_array_elements(case when jsonb_typeof(doc->'groups') = 'array' then doc->'groups' else '[]' end) x
          where x->>'type' = 'dropin' and x->>'name' = c.name limit 1;
      end if;
      if gid is null then
        gid := c.id::text;
        if doc is not null and not exists(select 1 from jsonb_array_elements(coalesce(doc->'groups', '[]')) x where x->>'id' = gid) then
          doc := jsonb_set(doc, '{groups}', coalesce(doc->'groups', '[]') || jsonb_build_array(jsonb_build_object('id', gid, 'name', c.name, 'type', 'dropin')));
        end if;
      end if;
      if doc is not null then
        if doc #>> '{day,gid}' = c.id::text then doc := jsonb_set(doc, '{day,gid}', to_jsonb(gid)); end if;
        if jsonb_typeof(doc->'dnote') = 'object' then
          doc := jsonb_set(doc, '{dnote}', (select coalesce(jsonb_object_agg(
            case when key like c.id::text || '|%' then gid || substr(key, length(c.id::text) + 1) else key end, value), '{}') from jsonb_each(doc->'dnote')));
        end if;
      end if;

      if c.app in ('alpine','tele') then
        -- 3. Notes move to the shared list, under the author's own group.
        insert into skier_notes(id, skier_id, app, group_id, author_id, author_name, date, conds, note, created_at)
        select cn.id, (select x.id from skiers x where x.app = c.app and lower(x.name) = lower(trim(s.name)) limit 1),
               c.app, gid, cn.author_id, cn.author_name, cn.date, cn.conds, cn.note, cn.created_at
        from club_notes cn join club_students s on s.id = cn.student_id
        where cn.club_id = c.id and cn.author_id = u.uid
        on conflict (id) do nothing;
      elsif doc is not null then
        -- 4. Schuss: copy notes back into the author's own days (skipped if already there with the same text).
        for n in select cn.date::text as dt, cn.conds, cn.note, s.name as sname, s.goals as sgoals
                 from club_notes cn join club_students s on s.id = cn.student_id
                 where cn.club_id = c.id and cn.author_id = u.uid order by cn.date, cn.created_at loop
          days := case when jsonb_typeof(doc->'drop') = 'array' then doc->'drop' else '[]' end;
          j := null;
          select (t.i - 1)::int into j from jsonb_array_elements(days) with ordinality t(x, i) where t.x->>'gid' = gid and t.x->>'date' = n.dt limit 1;
          if j is null then
            days := days || jsonb_build_array(jsonb_build_object('id', substr(md5(random()::text), 1, 7), 'gid', gid, 'date', n.dt,
              'resort', 'Breckenridge', 'conds', n.conds, 'comment', '', 'skiers', '[]'::jsonb));
            j := jsonb_array_length(days) - 1;
          end if;
          sk := coalesce(days->j->'skiers', '[]'); idx := null;
          select (t.i - 1)::int into idx from jsonb_array_elements(sk) with ordinality t(x, i) where lower(t.x->>'name') = lower(n.sname) limit 1;
          if idx is null then
            sk := sk || jsonb_build_array(jsonb_build_object('id', substr(md5(random()::text), 1, 7), 'name', n.sname, 'goals', n.sgoals, 'comment', n.note));
          elsif n.note <> '' then
            sk := jsonb_set(sk, array[idx::text, 'comment'], to_jsonb(n.note));
          end if;
          doc := jsonb_set(doc, '{drop}', jsonb_set(days, array[j::text, 'skiers'], sk));
        end loop;
        -- whole-group day comments typed in the shared version
        for kv in select key, value #>> '{}' as val from jsonb_each(case when jsonb_typeof(doc->'dnote') = 'object' then doc->'dnote' else '{}' end)
                  where key like gid || '|%' and coalesce(value #>> '{}', '') <> '' loop
          d := substr(kv.key, length(gid) + 2);
          days := case when jsonb_typeof(doc->'drop') = 'array' then doc->'drop' else '[]' end;
          j := null;
          select (t.i - 1)::int into j from jsonb_array_elements(days) with ordinality t(x, i) where t.x->>'gid' = gid and t.x->>'date' = d limit 1;
          if j is null then
            days := days || jsonb_build_array(jsonb_build_object('id', substr(md5(random()::text), 1, 7), 'gid', gid, 'date', d,
              'resort', 'Breckenridge', 'conds', '[]'::jsonb, 'comment', kv.val, 'skiers', '[]'::jsonb));
          elsif coalesce(days->j->>'comment', '') = '' then
            days := jsonb_set(days, array[j::text, 'comment'], to_jsonb(kv.val));
          end if;
          doc := jsonb_set(doc, '{drop}', days);
        end loop;
      end if;

      if doc is not null then
        execute format('update public.%I set data = $1, updated_at = now() where user_id = $2', tbl) using doc, u.uid;
      end if;
    end loop;
  end loop;
end $m$;
