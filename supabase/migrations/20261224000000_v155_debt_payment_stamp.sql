-- v155: debt payments were refused by the server. private.stamp() wrote
-- new.created_at on every insert, but debt_payments has no such column
-- (it uses paid_at), so the insert raised 42703. Write it only where the
-- column exists. Safe to run twice.
create or replace function private.stamp() returns trigger
language plpgsql set search_path = '' as $$
declare r jsonb := to_jsonb(new); u uuid := (select auth.uid());
begin
  if tg_op = 'INSERT' then
    if u is not null then new.created_by := u; end if;
    if r ? 'created_at' then
      new.created_at := coalesce(new.created_at, now());
    end if;
  else
    if r ? 'updated_at' then
      new.updated_at := now();
      new.updated_by := u;
    end if;
  end if;
  return new;
end $$;
