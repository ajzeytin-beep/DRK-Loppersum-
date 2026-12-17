-- Sani-Trainer – Update 8: Stufe „Einsatzpraxis“
-- Einmal im Supabase „SQL Editor“ ausführen (neue Abfrage → einfügen → Run).
-- Voraussetzung: update-7.sql wurde ausgeführt. Bestehende Daten bleiben erhalten.
-- Das Skript kann gefahrlos mehrfach ausgeführt werden.
--
-- Die neue Erweiterungsstufe hat die Nummer 6. Update 7 hat nur die Stufen 0–5 angenommen;
-- ab jetzt werden auch Antworten aus Stufe 6 gespeichert (für die Ausbilder-Auswertung).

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
    and coalesce(a->>'level', '') ~ '^[0-9]$'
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

revoke all on function public.record_my_progress(jsonb, jsonb) from public, anon;
grant execute on function public.record_my_progress(jsonb, jsonb) to authenticated;
