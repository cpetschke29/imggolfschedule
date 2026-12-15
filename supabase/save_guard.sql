-- Save gate: run ONCE in Supabase > SQL Editor. Safe to re-run.
-- Adds the emergency brake against runaway saving (same as the "save gate" section of schema.sql) and turns saving back on.
-- Changes: 1 new table (save_guard), 1 new function (_save_gate), and the existing PIN check _pin_ok now passes the gate first.
--
-- Pause all staff saving:   update public.save_guard set paused = true  where id = 1;
-- Turn it back on:          update public.save_guard set paused = false where id = 1;
-- Change the limit:         update public.save_guard set max_per_min = 200 where id = 1;   (staff calls per minute, all browsers)

create table if not exists public.save_guard (
  id           integer primary key default 1 check (id = 1),
  paused       boolean not null default false,
  max_per_min  integer not null default 120,
  window_start timestamptz not null default now(),
  calls        integer not null default 0
);
insert into public.save_guard (id) values (1) on conflict do nothing;
alter table public.save_guard enable row level security;
revoke all on public.save_guard from anon, authenticated;

create or replace function public._save_gate() returns void
language plpgsql security definer set search_path = public, extensions as $$
declare g public.save_guard%rowtype;
begin
  update public.save_guard
     set calls        = case when window_start < now() - interval '1 minute' then 1 else calls + 1 end,
         window_start = case when window_start < now() - interval '1 minute' then now() else window_start end
   where id = 1
  returning * into g;
  if not found then return; end if;
  if g.paused then raise exception 'saving to the shared schedule is paused' using errcode = 'WPSTP'; end if;
  if g.calls > g.max_per_min then raise exception 'too many saves this minute; try again shortly' using errcode = '53400'; end if;
end $$;
revoke all on function public._save_gate() from public, anon, authenticated;

-- the PIN check every staff function already calls: now it passes the gate before the slow hash
create or replace function public._pin_ok(p_pin text) returns boolean
language plpgsql security definer set search_path = public, extensions as $$
begin
  perform public._save_gate();
  return exists (select 1 from staff_secrets where id = 1 and pin_hash = crypt(coalesce(p_pin, ''), pin_hash));
end $$;
revoke all on function public._pin_ok(text) from public, anon, authenticated;

-- turn saving back on (undoes the earlier revoke)
grant execute on function public.staff_save_week(text,text,date,jsonb,jsonb,jsonb,jsonb,jsonb,boolean,boolean,integer) to anon, authenticated;
