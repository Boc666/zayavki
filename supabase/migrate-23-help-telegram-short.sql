-- =====================================================================
-- МИГРАЦИЯ 23 — запитванията от „Помощ“ без лични данни в Telegram (изисква миграции 16, 17 и 20)
--  В Telegram отива само видът на запитването и агенцията (име и код).
--  Текстът, името и телефонът остават в базата и се четат от панела на собственика → „Запитвания“.
-- Само подменя help_request() и добавя platform_help_requests(). Данни не се променят.
-- ПЪРВО се публикува програмата (разделът „Запитвания“), после се пуска този файл:
-- иначе текстът на новите запитвания няма къде да се прочете.
-- Пуска се първо в ТЕСТОВИЯ проект (klcaiengszmdvpgkybxn), после в живия.
-- Връщане: пуснете отново migrate-20-help-requests.sql (и реда в края на файла).
-- =====================================================================
begin;

create or replace function public.help_request(p_id uuid, p_topic text, p_text text, p_phone text, p_info text)
returns void
language plpgsql security definer set search_path = public as $$
declare
  ag uuid := my_agency(); me uuid := auth.uid(); nm text;
  kind text := case when p_topic in ('Въпрос', 'Проблем', 'Предложение', 'Абонамент') then p_topic else 'Въпрос' end;
  txt text := trim(coalesce(p_text, '')); ph text := left(trim(coalesce(p_phone, '')), 60);
  inf text := left(trim(coalesce(p_info, '')), 160); rid uuid := coalesce(p_id, gen_random_uuid());
begin
  if me is null or ag is null then raise exception 'Нямате достъп. Влезте отново в програмата.'; end if;
  if txt = '' then raise exception 'Напишете съобщението си.'; end if;
  if length(txt) > 1500 then raise exception 'Съобщението е твърде дълго (най-много 1500 знака).'; end if;
  if length(regexp_replace(ph, '\D', '', 'g')) < 6 then raise exception 'Попълнете телефон за връзка.'; end if;

  perform pg_advisory_xact_lock(hashtextextended('help_request:' || ag::text, 0));   -- лимитът не се заобикаля с едновременни заявки
  if exists (select 1 from help_requests where id = rid and user_id = me) then return; end if;   -- повторно натискане: вече е прието
  if (select count(*) from help_requests where user_id = me and created_at > now() - interval '1 hour') >= 5
     or (select count(*) from help_requests where agency_id = ag and created_at > now() - interval '1 day') >= 20 then
    raise exception 'Изпратихте много съобщения. Опитайте по-късно или се обадете на +359 893 008 182.';
  end if;

  select coalesce((select name from profiles where id = me), (select name from platform_admins where id = me), '') into nm;
  insert into help_requests(id, agency_id, user_id, user_name, topic, body, phone, info)
  values (rid, ag, me, nm, kind, txt, ph, inf);

  -- без текст, име, телефон и екран: те остават само в базата
  perform _tg_send(E'🆘 Запитване: ' || kind || E'\n\n'
    || (select a.name || ' (' || a.code || ')' from agencies a where a.id = ag)
    || E'\n\nТекстът и телефонът са в панела → „Запитвания“.');
end $$;
revoke all on function public.help_request(uuid, text, text, text, text) from public, anon, authenticated;
grant execute on function public.help_request(uuid, text, text, text, text) to authenticated;

-- собственик: последните запитвания (най-новите първо)
create or replace function public.platform_help_requests(p_limit int default 200) returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not is_platform() then raise exception 'Само за собственика на платформата.'; end if;
  return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (
    select h.id, h.created_at, a.name as agency, a.code, h.user_name, h.topic, h.body, h.phone, h.info
      from help_requests h join agencies a on a.id = h.agency_id
     order by h.created_at desc limit least(greatest(coalesce(p_limit, 200), 1), 1000)) x), '[]'::jsonb);
end $$;
revoke all on function public.platform_help_requests(int) from public, anon, authenticated;
grant execute on function public.platform_help_requests(int) to authenticated;

commit;
notify pgrst, 'reload schema';

-- ---------- ВРЪЩАНЕ (след повторно пускане на миграция 20) ----------
-- drop function if exists public.platform_help_requests(int);
