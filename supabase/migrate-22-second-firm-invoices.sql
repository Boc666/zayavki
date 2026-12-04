-- migrate-22: втора фирма в агенцията (Милениум: хладилната камера)
-- Фактурите на втората фирма имат СВОЯ поредица номера (брояч „invoice_b“).
-- Те са само към стокови разписки (meta „receipts“, inv.firm = 'b').
-- За броячите „request“ и „invoice“ нищо не се променя: изразите са същите като в migrate-9.
begin;

alter table public.counters drop constraint if exists counters_name_check;
alter table public.counters add constraint counters_name_check check (name in ('request','invoice','invoice_b'));

-- номерата на фактурите на втората фирма, които вече са използвани в стоковите разписки
create or replace function public._receipt_inv_numbers_b(p_agency uuid) returns setof numeric
language sql stable security definer set search_path = public as $$
  select regexp_replace(it.value->'inv'->>'number', '\D', '', 'g')::numeric
  from records r, jsonb_each(case when jsonb_typeof(r.value->'value'->'items') = 'object' then r.value->'value'->'items' else '{}'::jsonb end) it
  where r.agency_id = p_agency and r.store = 'meta' and r.key = 'receipts'
    and it.value->'inv'->>'firm' = 'b'
    and regexp_replace(coalesce(it.value->'inv'->>'number',''), '\D', '', 'g') ~ '^\d{1,15}$'
$$;

create or replace function public._counter_seed(p_agency uuid, p_name text) returns bigint
language sql stable security definer set search_path = public as $$
  select case when p_name = 'invoice_b' then
    greatest(1,
      coalesce((select nullif(value->'value'->>'f2Next','')::bigint
                from records where agency_id = p_agency and store = 'meta' and key = 'settings'), 1),
      coalesce((select max(x)::bigint + 1 from public._receipt_inv_numbers_b(p_agency) x), 1))
  else
  greatest(1,
    coalesce((select nullif(value->'value'->>case when p_name = 'request' then 'nextNo' else 'invNext' end,'')::bigint
              from records where agency_id = p_agency and store = 'meta' and key = 'settings'), 1),
    coalesce((select max(nullif(regexp_replace(case when p_name = 'request' then value->>'number' else value->'inv'->>'number' end, '\D', '', 'g'), '')::numeric)::bigint + 1
              from records where agency_id = p_agency and store = 'requests' and coalesce(value->>'sample','false') <> 'true'
                and length(regexp_replace(coalesce(case when p_name = 'request' then value->>'number' else value->'inv'->>'number' end,''), '\D', '', 'g')) between 1 and 15), 1))
  end
$$;

create or replace function public._number_used(p_agency uuid, p_name text, n bigint) returns boolean
language sql stable security definer set search_path = public as $$
  select case when p_name = 'invoice_b' then
    exists (select 1 from public._receipt_inv_numbers_b(p_agency) x where x = n)
  else
  exists (select 1 from records where agency_id = p_agency and store = 'requests'
    and coalesce(value->>'sample','false') <> 'true'
    and regexp_replace(coalesce(case when p_name = 'request' then value->>'number' else value->'inv'->>'number' end,''), '\D', '', 'g') ~ '^\d{1,15}$'
    and regexp_replace(coalesce(case when p_name = 'request' then value->>'number' else value->'inv'->>'number' end,''), '\D', '', 'g')::numeric = n)
  end
$$;

create or replace function public._counter_check(p_name text, p_admin boolean) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare ag uuid := public.my_agency();
begin
  if ag is null then raise exception 'Нямате достъп.'; end if;
  if p_name not in ('request','invoice','invoice_b') then raise exception 'Непознат брояч.'; end if;
  if p_admin and not public.is_admin() then raise exception 'Само администратор може да сменя номерацията.'; end if;
  if not p_admin and not public.can_area(case when p_name = 'request' then 'req' else 'docs' end, 'edit') then
    raise exception 'Нямате права да издавате номера.'; end if;
  return ag;
end $$;

create or replace function public.peek_numbers() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare ag uuid := public.my_agency();
begin
  if ag is null then raise exception 'Нямате достъп.'; end if;
  return jsonb_build_object(
    'request', coalesce((select next from counters where agency_id = ag and name = 'request'), public._counter_seed(ag, 'request')),
    'invoice', coalesce((select next from counters where agency_id = ag and name = 'invoice'), public._counter_seed(ag, 'invoice')),
    'invoice_b', coalesce((select next from counters where agency_id = ag and name = 'invoice_b'), public._counter_seed(ag, 'invoice_b')));
end $$;

revoke execute on function public._receipt_inv_numbers_b(uuid), public._counter_seed(uuid, text), public._number_used(uuid, text, bigint),
  public._counter_check(text, boolean) from public, anon, authenticated;
revoke execute on function public.peek_numbers() from public, anon;
grant execute on function public.peek_numbers() to authenticated;

notify pgrst, 'reload schema';
commit;
