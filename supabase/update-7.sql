-- Sani-Trainer – Update 7: Sicherheits-Härtung
-- Einmal im Supabase „SQL Editor“ ausführen (neue Abfrage → einfügen → Run).
-- Voraussetzung: update-4.sql wurde ausgeführt. Bestehende Daten bleiben erhalten.
-- Das Skript kann gefahrlos mehrfach ausgeführt werden.
-- (Die Nummern 5 und 6 wurden von der Vereinsverwaltung belegt, die inzwischen im eigenen
--  Repository „Buchhaltung-Loppersum“ liegt. Dieses Update ändert nichts an deren Tabellen.)
--
-- 1. Ausbilder können Passwörter nur noch für FREIGEGEBENE Teilnehmer des eigenen Kurses setzen
--    (vorher auch für noch nicht geprüfte Registrierungen → mögliche Konto-Übernahme).
-- 2. Obergrenzen gegen Massen-Einträge (Speicher des kostenlosen Tarifs): pro Aufruf, pro Tag.
-- 3. Plausibilitätsprüfung: gültige Fragen-IDs, Stufen, Modi; „bestanden“ rechnet der Server selbst aus.

-- Serverseitiger Zeitpunkt des Eingangs (für die Tagesgrenze – der Zeitstempel der App ist nicht verlässlich)
alter table public.attempts add column if not exists received_at timestamptz not null default now();
alter table public.exams    add column if not exists received_at timestamptz not null default now();
create index if not exists attempts_learner_received_idx on public.attempts (learner_id, received_at);
create index if not exists exams_learner_received_idx    on public.exams (learner_id, received_at);

create or replace function public.record_my_progress(p_attempts jsonb, p_exams jsonb)
returns boolean
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid := auth.uid();
  v_attempts jsonb := coalesce(p_attempts, '[]'::jsonb);
  v_exams jsonb := coalesce(p_exams, '[]'::jsonb);
  v_today_attempts int;
  v_today_exams int;
begin
  if v_id is null then
    raise exception 'Nicht angemeldet';
  end if;
  if not exists (select 1 from learners where id = v_id) then
    raise exception 'Noch nicht freigegeben';
  end if;
  if jsonb_typeof(v_attempts) <> 'array' or jsonb_typeof(v_exams) <> 'array' then
    raise exception 'Ungültige Daten';
  end if;
  if jsonb_array_length(v_attempts) > 500 or jsonb_array_length(v_exams) > 20 then
    raise exception 'Zu viele Einträge auf einmal';
  end if;

  -- Tagesgrenzen (großzügig für echtes Lernen, verhindert Vollschreiben der Datenbank)
  select count(*) into v_today_attempts from attempts where learner_id = v_id and received_at > now() - interval '1 day';
  select count(*) into v_today_exams    from exams    where learner_id = v_id and received_at > now() - interval '1 day';
  if v_today_attempts + jsonb_array_length(v_attempts) > 3000 then
    raise exception 'Tageslimit für Antworten erreicht – morgen geht es weiter';
  end if;
  if v_today_exams + jsonb_array_length(v_exams) > 30 then
    raise exception 'Tageslimit für Prüfungen erreicht – morgen geht es weiter';
  end if;

  -- Antworten: nur plausible Einträge übernehmen, unsinnige still verwerfen
  insert into attempts (learner_id, question_id, topic, level, correct, mode, answered_at)
  select v_id,
         a->>'question_id',
         a->>'topic',
         (a->>'level')::int,
         (a->>'correct')::boolean,
         a->>'mode',
         greatest(least(coalesce((a->>'at')::timestamptz, now()), now()), now() - interval '2 years')
  from jsonb_array_elements(v_attempts) as a
  where jsonb_typeof(a) = 'object'
    and coalesce(a->>'question_id', '') ~ '^[a-z0-9-]{1,40}(#[0-9]{1,2})?$'
    and coalesce(a->>'topic', '') ~ '^[a-z]{1,20}$'
    and coalesce(a->>'level', '') ~ '^[0-5]$'
    and coalesce(a->>'correct', '') in ('true', 'false')
    and coalesce(a->>'mode', 'learn') in ('learn', 'topic', 'review', 'exam', 'protocol');

  -- Prüfungen: Werte prüfen, „bestanden“ selbst berechnen (ab 75 %, wie in js/config.js)
  insert into exams (learner_id, score, total, passed, taken_at)
  select v_id,
         (e->>'score')::int,
         (e->>'total')::int,
         (e->>'score')::numeric / (e->>'total')::int >= 0.75,
         greatest(least(coalesce((e->>'at')::timestamptz, now()), now()), now() - interval '2 years')
  from jsonb_array_elements(v_exams) as e
  where jsonb_typeof(e) = 'object'
    and coalesce(e->>'score', '') ~ '^[0-9]{1,3}$'
    and coalesce(e->>'total', '') ~ '^[0-9]{1,3}$'
    and (e->>'total')::int between 1 and 200
    and (e->>'score')::int <= (e->>'total')::int;

  update learners set last_seen = now() where id = v_id;
  return true;
end;
$$;

-- Passwort setzen: nur für freigegebene Teilnehmer des eigenen Kurses
create or replace function public.learner_set_password(p_user uuid, p_password text)
returns boolean
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  c text := _instructor_course();
begin
  if not exists (select 1 from profiles where id = p_user and role = 'learner' and course_code = c) then
    raise exception 'Teilnehmer nicht gefunden (Passwörter lassen sich nur für freigegebene Teilnehmer deines Kurses setzen)';
  end if;
  if length(coalesce(p_password, '')) < 8 then
    raise exception 'Das Passwort muss mindestens 8 Zeichen haben';
  end if;
  update auth.users set encrypted_password = crypt(p_password, gen_salt('bf')), updated_at = now() where id = p_user;
  return true;
end;
$$;

revoke all on function public.record_my_progress(jsonb, jsonb)   from public, anon;
revoke all on function public.learner_set_password(uuid, text)   from public, anon;
grant execute on function public.record_my_progress(jsonb, jsonb) to authenticated;
grant execute on function public.learner_set_password(uuid, text) to authenticated;
