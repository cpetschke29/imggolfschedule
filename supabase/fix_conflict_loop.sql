-- Fix for the 12/15/26 CPU loop: run in Supabase > SQL Editor. Safe to re-run.
-- staff_save_week raised its "someone else saved first" conflict with errcode 40001. In Postgres 40001 means
-- "serialization failure, try again", so the API server (PostgREST) kept re-running the same stale save on its own,
-- hundreds of times a second, long after the browser had given up. Same function, only the error code changes.
create or replace function public.staff_save_week(
  p_pin text, p_week_key text, p_week_start date,
  p_sessions jsonb, p_news jsonb, p_coverage jsonb, p_trav jsonb, p_range_hours jsonb,
  p_published boolean, p_published_range boolean, p_expected_version integer
) returns integer
language plpgsql security definer set search_path = public, extensions as $$
declare v integer;
begin
  -- 'WPCON', never '40001' (see above)
  if p_expected_version is not null then
    select version into v from weeks where week_key = p_week_key;
    if found and p_expected_version <> v then
      raise exception 'conflict: week changed since you loaded it' using errcode = 'WPCON';
    end if;
  end if;
  if not public._pin_ok(p_pin) then raise exception 'bad pin' using errcode = '28000'; end if;
  select version into v from weeks where week_key = p_week_key for update;
  if not found then
    insert into weeks (week_key, week_start, sessions, news, coverage, trav, range_hours, published, published_range)
    values (p_week_key, p_week_start, p_sessions, p_news, p_coverage, p_trav, p_range_hours, p_published, p_published_range);
    return 1;
  end if;
  if p_expected_version is not null and p_expected_version <> v then
    raise exception 'conflict: week changed since you loaded it' using errcode = 'WPCON';
  end if;
  update weeks set week_start = p_week_start, sessions = p_sessions, news = p_news, coverage = p_coverage,
    trav = p_trav, range_hours = p_range_hours, published = p_published, published_range = p_published_range,
    version = v + 1, updated_at = now()
  where week_key = p_week_key;
  return v + 1;
end $$;
