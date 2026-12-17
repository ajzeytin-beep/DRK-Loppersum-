-- Sani-Trainer – Update 9: Schutz für das Hauptkonto
-- Einmal im Supabase „SQL Editor“ ausführen (neue Abfrage → einfügen → Run).
-- Voraussetzung: update-4.sql wurde ausgeführt. Bestehende Daten bleiben erhalten.
-- Das Skript kann gefahrlos mehrfach ausgeführt werden.
--
-- Pro Kurs gibt es ein Hauptkonto. Ihm kann kein anderer Ausbilder die Rechte entziehen.
-- Hauptkonto wird automatisch der Ausbilder, der sich in diesem Kurs als Erster registriert hat.
-- In der App steht beim Hauptkonto „Hauptkonto“. Stimmt das nicht, unten in Abschnitt 4 ändern.

-- 1. Kennzeichen
alter table public.profiles add column if not exists is_owner boolean not null default false;

-- Höchstens ein Hauptkonto pro Kurs
create unique index if not exists profiles_one_owner_per_course
  on public.profiles (course_code) where is_owner;

-- 2. Für jeden Kurs ohne Hauptkonto: ältesten Ausbilder als Hauptkonto setzen
update public.profiles p set is_owner = true
 where p.role = 'instructor'
   and p.course_code is not null
   and not exists (select 1 from public.profiles o where o.course_code = p.course_code and o.is_owner)
   and p.id = (select x.id from public.profiles x
                where x.role = 'instructor' and x.course_code = p.course_code
                order by x.created_at, x.id limit 1);

-- 3. Funktionen
-- Liste der Ausbilder inkl. Hauptkonto-Kennzeichen
create or replace function public.course_instructors()
returns json
language plpgsql
security definer
set search_path = public
as $$
declare
  c text := _instructor_course();
begin
  return coalesce((
    select json_agg(json_build_object('id', id, 'name', display_name, 'email', email,
                                      'me', id = auth.uid(), 'owner', is_owner) order by is_owner desc, display_name)
    from profiles where role = 'instructor' and course_code = c
  ), '[]'::json);
end;
$$;

-- Ausbilder-Rechte entziehen: nie bei sich selbst, nie beim Hauptkonto
create or replace function public.demote_instructor(p_user uuid)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  c text := _instructor_course();
  v_name text;
begin
  if p_user = auth.uid() then
    raise exception 'Du kannst dir die Ausbilder-Rechte nicht selbst entziehen';
  end if;
  if exists (select 1 from profiles where id = p_user and is_owner) then
    raise exception 'Das Hauptkonto des Kurses ist geschützt – seine Rechte können nicht entzogen werden';
  end if;
  update profiles set role = 'learner'
   where id = p_user and role = 'instructor' and course_code = c
  returning display_name into v_name;
  if not found then
    raise exception 'Ausbilder nicht gefunden';
  end if;
  insert into learners (id, course_code, display_name)
  values (p_user, c, coalesce(nullif(v_name, ''), 'Unbenannt'))
  on conflict (id) do update set course_code = excluded.course_code;
  return true;
end;
$$;

revoke all on function public.course_instructors()    from public, anon;
revoke all on function public.demote_instructor(uuid) from public, anon;
grant execute on function public.course_instructors()    to authenticated;
grant execute on function public.demote_instructor(uuid) to authenticated;

-- 4. Nur bei Bedarf: Hauptkonto von Hand festlegen (E-Mail eintragen, beide Zeilen ohne „--“ ausführen)
-- update public.profiles set is_owner = false where course_code = 'LOP-2026';
-- update public.profiles set is_owner = true  where email = 'DEINE-EMAIL@beispiel.de' and role = 'instructor';
