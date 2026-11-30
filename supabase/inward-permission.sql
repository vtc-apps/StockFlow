-- Stock Inward allowed only for: admin, vtl01, vtl02, jdn (Jindal Nagar), ho (Head Office)
-- vtl01 / vtl02 may record Stock Inward for ANY branch (inward on behalf of all branches)
create or replace function public.sf_can_inward() returns boolean
language sql stable security definer set search_path = public as $$
  select public.sf_is_admin()
      or split_part(lower(coalesce(auth.jwt() ->> 'email', '')), '@', 1) in ('vtl01','vtl02','jdn','ho');
$$;

create or replace function public.sf_entry_rules()
 returns trigger language plpgsql as $function$
declare
  today date := (now() at time zone 'Asia/Kolkata')::date;
  d date;
  mine text;
begin
  if tg_op = 'UPDATE' and current_setting('pgim.respond', true) = '1' then
    return new;
  end if;
  if tg_op = 'INSERT' and exists (select 1 from public.transactions where id = new.id) then
    return new;
  end if;
  begin
    d := (new.data->>'date')::date;
  exception when others then
    raise exception 'The entry date is not valid.' using errcode = 'P0001';
  end;
  if d > today + 1 then
    raise exception 'Entries can''t be dated in the future (%).', to_char(d, 'DD-MM-YYYY') using errcode = 'P0001';
  end if;
  if public.sf_is_admin() then
    return new;
  end if;
  if new.data->>'type' = 'opening' then
    raise exception 'Only an admin can record opening stock.' using errcode = 'P0001';
  end if;
  if tg_op = 'INSERT' and new.data->>'type' = 'inward' and not public.sf_can_inward() then
    raise exception 'Stock Inward is only for Head Office, Jindal Nagar, VTL01 and VTL02. Your branch receives stock through Stock Accept.' using errcode = 'P0001';
  end if;
  if d < today - 7 then
    raise exception 'Staff can date entries up to 7 days back (this one is dated %). Ask an admin to record it.', to_char(d, 'DD-MM-YYYY') using errcode = 'P0001';
  end if;
  mine := public.sf_my_branch();
  if mine is not null and new.data->>'branchId' is distinct from mine
     and not (new.data->>'type' = 'inward'
              and split_part(lower(coalesce(auth.jwt() ->> 'email', '')), '@', 1) in ('vtl01','vtl02')) then
    raise exception 'This login can only record entries for its own branch.' using errcode = 'P0001';
  end if;
  if new.data->>'dispatchType' = 'branch_transfer' then
    new.data := (new.data - 'respondedAt' - 'respondedBy' - 'responseNote') || '{"transferStatus":"pending"}'::jsonb;
  end if;
  return new;
end $function$;
