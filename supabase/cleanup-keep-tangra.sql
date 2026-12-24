-- Изчиства всички агенции освен „tangra“ + техните потребители,
-- за да могат имейлите да се ползват отново за регистрация.
-- НЕОБРАТИМО. Пусни в Supabase → SQL Editor на LIVE проекта.
begin;

create temp table _del_ag on commit drop as
  select id from public.agencies where code <> 'tangra';
create temp table _del_u on commit drop as
  select id from public.profiles where agency_id in (select id from _del_ag);

do $$ begin
  if not exists (select 1 from public.agencies where code = 'tangra') then
    raise exception 'Няма агенция tangra — спирам.';
  end if;
  if exists (select 1 from _del_u where id in (select id from public.platform_admins)) then
    raise exception 'Сред потребителите за триене има платформен админ — спирам.';
  end if;
end $$;

update public.platform_admins set acting_agency = null where acting_agency in (select id from _del_ag);

delete from public.platform_invoices    where agency_id in (select id from _del_ag);
delete from public.payments             where agency_id in (select id from _del_ag);
delete from public.billing_subscriptions where agency_id in (select id from _del_ag);
delete from public.billing_events       where agency_id in (select id from _del_ag);
delete from public.tg_sent              where agency_id in (select id from _del_ag);
delete from public.public_links         where agency_id in (select id from _del_ag);
delete from public.calendar_tokens      where agency_id in (select id from _del_ag);
delete from public.counters             where agency_id in (select id from _del_ag);
delete from public.announcements        where agency_id in (select id from _del_ag);
delete from public.agency_secrets       where agency_id in (select id from _del_ag);
delete from public.consents             where agency_id in (select id from _del_ag);
delete from public.login_log            where agency_id in (select id from _del_ag);
delete from public.access_log           where agency_id in (select id from _del_ag);
delete from public.agency_signups       where agency_id in (select id from _del_ag);
delete from public.records              where agency_id in (select id from _del_ag);
delete from public.email_tokens         where user_id   in (select id from _del_u);
delete from public.profiles             where id        in (select id from _del_u);
delete from auth.users                  where id        in (select id from _del_u);
delete from public.agencies             where id        in (select id from _del_ag);
delete from public.signup_log;  -- нулира лимита „15 регистрации на час“

-- Проверка: трябва да остане само tangra
select code, name, (select count(*) from public.profiles p where p.agency_id = a.id) users
from public.agencies a;

commit;
