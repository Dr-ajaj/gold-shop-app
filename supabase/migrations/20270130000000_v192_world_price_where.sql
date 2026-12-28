-- v192 — «شاشة الأسعار» / «المعرض الحي» links opened by a visitor stayed on
-- the logo for ever: show_page() → private.world_ounce() ran
-- `update private.world_gold set …` with no WHERE. Requests through the API
-- (PostgREST, the visitor's anon call included) run with pg-safeupdate, which
-- refuses an UPDATE without WHERE («UPDATE requires a WHERE clause»), so
-- show_page failed whenever the stored world price was older than 10 minutes
-- (i.e. almost always), and the page kept retrying. The pg_cron job does not
-- go through the API, which is why the stored price itself still moved.
-- Same function, the two updates now say `where one` (the table's only row).
-- Nothing else changes (no new grants, no data touched). Paste into the SQL Editor of the Saudi server (gold-saudi).

create or replace function private.world_ounce(p_age interval) returns numeric
language plpgsql security definer set search_path = '' as $$
declare w private.world_gold; r record; v numeric;
begin
  select * into w from private.world_gold;
  if w.at is null or w.at < now() - p_age then
    if (w.asked_at is null or w.asked_at < now() - interval '1 minute') and pg_try_advisory_xact_lock(hashtext('world_gold')) then
      update private.world_gold set asked_at = now() where one;
      begin
        perform extensions.http_set_curlopt('CURLOPT_TIMEOUT_MS', '4000');
        select * into r from extensions.http_get('https://xaus.com/api/v1/spot');
        if r.status = 200 then
          v := (r.content::jsonb ->> 'spot_usd_oz')::numeric;
          -- A broken answer is not a price.
          if v between 500 and 50000 then
            update private.world_gold set ounce = v, at = now() where one;
            return v;
          end if;
        end if;
      exception when others then null; -- asked again later
      end;
    end if;
  end if;
  return case when w.at > now() - interval '3 hours' then w.ounce end;
end $$;
revoke execute on function private.world_ounce(interval) from public, anon, authenticated;

-- server_version() is left as it is: this file does not depend on v191 and
-- can be pasted before or after it.
notify pgrst, 'reload schema';
