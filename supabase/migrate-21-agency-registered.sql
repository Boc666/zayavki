-- migrate-21: собствен адрес на агенция (напр. milenium.memoriox.eu)
-- Преди вход програмата пита дали кодът вече е регистриран:
--   не  → показва направо регистрацията (с имейл и потвърждение)
--   да  → показва само потребителско име и парола
-- Връща само да/не. Регистрацията (self_signup) и без това казва „кодът е зает“.

create or replace function public.agency_registered(p_code text)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select exists (select 1 from agencies where code = lower(trim(coalesce(p_code, ''))));
$$;

revoke all on function public.agency_registered(text) from public;
grant execute on function public.agency_registered(text) to anon, authenticated;
