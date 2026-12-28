#!/usr/bin/env python3
"""One SQL file that makes a new shop's empty server ready.

  python3 tool/server_setup.py <id> --owner owner@example.com [--out FILE]

The shop comes from shops/<id>/shop.json, or saudi/<id>/shop.json (tool/new_shop.py). The file holds
every migration in order and then the shop's own name, number, owner and
update link, in one transaction: either all of it is there or nothing is.
Paste it once in the SQL editor of the customer's own new project. It refuses
a server that already holds a shop, so it can never touch a running one.

Written to build/server/ (not in the repo: it names the owner's e-mail).
What SQL cannot do is in supabase/README.md, «A new shop's server».
"""
import argparse, glob, json, os, re, sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PAGES = "https://dr-ajaj.github.io"  # kPagesBase in update_service.dart

GUARD = """do $guard$ begin
  if to_regclass('public.shops') is not null then
    raise exception 'this server already holds a shop: nothing was changed';
  end if;
end $guard$;
"""

IDENTITY = """-- ===== the shop itself (the migrations seed a placeholder) =====
do $shop$
declare v_shop uuid; n integer;
begin
  select count(*) into n from public.shops;
  if n <> 1 then raise exception 'expected the one placeholder shop, found %', n; end if;
  select id into v_shop from public.shops;
  update public.shops set name_ar = {name}, customer_no = {no} where id = v_shop;
  update public.members set email = lower({owner}) where shop_id = v_shop and role = 'owner';
  get diagnostics n = row_count;
  if n <> 1 then raise exception 'expected the one placeholder owner, found %', n; end if;

  -- Some migrations keep things open for shops that were already running. This one is new: its plan decides.
  delete from public.shop_features where shop_id = v_shop;
  -- Every tool is built and tested: the hub's switches and packages decide.
  update public.features set released = true where not released;
{open_tools}  alter table public.shops disable trigger shops_guard_license;  -- the plan columns are the developer's; put back below
  update public.shops set staff_limit = null, staff_limit_set = false where id = v_shop;
  alter table public.shops enable trigger shops_guard_license;

  insert into public.app_config (key, value) values
    ('manifest_url', to_jsonb({manifest}::text)), ('server_version', to_jsonb({version}::text))
  on conflict (key) do update set value = excluded.value, updated_at = now();
  -- The lines above are not the shop's own history.
  delete from public.activity_log where shop_id = v_shop;
end $shop$;
{prices}
-- ===== last look before it is kept =====
do $check$
begin
  if not exists (select 1 from public.shops where name_ar = {name} and customer_no = {no} and not staff_limit_set)
     or not exists (select 1 from public.members where email = lower({owner}) and role = 'owner' and user_id is null)
     or (select count(*) from public.members) <> 1
     or exists (select 1 from public.shop_features)
     or exists (select 1 from pg_trigger where tgrelid = 'public.shops'::regclass and tgenabled = 'D')
     or (select value #>> '{{}}' from public.app_config where key = 'manifest_url') is distinct from {manifest} then
    raise exception 'the shop is not as asked: nothing was kept';
  end if;
end $check$;
"""


def q(s):
    """SQL text literal (standard strings: a backslash is just a backslash)."""
    return "'" + s.replace("'", "''") + "'"


SAUDI_OPEN = "  update public.features set always_open = true where key in ('piece_barcode', 'photo_webp', 'staff_confirm', 'staff_chat');\n"


def migrations(root=ROOT):
    out = []
    for p in sorted(glob.glob(os.path.join(root, "supabase/migrations/*.sql"))):
        with open(p, encoding="utf-8") as f:
            out.append((os.path.basename(p)[:-4], f.read()))
    if not out:
        sys.exit("no migrations found")
    return out


def build(shop, owner, files):
    if not re.fullmatch(r"[^@\s']+@[^@\s']+\.[^@\s']+", owner):
        sys.exit("--owner must be an e-mail")
    for k in ("shop_id", "name_ar"):
        if not str(shop.get(k) or "").strip():
            sys.exit(f"shop.json: {k} is missing")
    saudi = shop.get("country") == "SA"
    ref = re.fullmatch(r"https://([a-z0-9]+)\.supabase\.co/?", shop.get("supabase_url") or "")
    if not saudi and not ref:
        sys.exit("fill supabase_url in shop.json first: the price job needs it")
    v = {
        "name": q(shop["name_ar"].strip()),
        "no": int(shop.get("customer_no") or 0),
        "owner": q(owner.strip()),
        "manifest": q(f"{PAGES}/{shop['shop_id'].replace('_', '')}/latest.json"),
        "version": q(re.sub(r"^\d+_", "", files[-1][0]).split("_")[0]),
        # The server's price job reads Syrian prices only.
        "prices": "select cron.unschedule('fetch-prices-15m');\n" if saudi else "",
    }
    parts = [f"-- {shop['shop_id']}: a new shop's server. Run once, in the customer's own project only.\nbegin;\n", GUARD]
    for name, sql in files:
        if ref:
            sql = sql.replace("<project-ref>", ref[1])
        parts.append(f"-- ===== {name} =====\n{sql.rstrip()}\n")
    # Tools that no package decides are open in a shop on the Saudi base app (a
    # Saudi one, or a Syrian one with "base": "saudi", §74); the hub's switch closes them (2026-12-26).
    v["open_tools"] = SAUDI_OPEN if saudi or shop.get("base") == "saudi" else ""
    parts += [IDENTITY.format(**v), "commit;\n"]
    return "\n".join(parts)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("id")
    p.add_argument("--owner", required=True, help="the owner's e-mail: the account that opens the shop")
    p.add_argument("--out")
    a = p.parse_args(argv)
    path = next((p for p in (os.path.join(ROOT, d, a.id, "shop.json") for d in ("shops", "saudi")) if os.path.exists(p)), None)
    if path is None:
        sys.exit(f"{a.id} is not in shops/ or saudi/: make it with tool/new_shop.py first")
    with open(path, encoding="utf-8") as f:
        sql = build(json.load(f), a.owner, migrations())
    out = a.out or os.path.join(ROOT, "build", "server", f"{a.id}.sql")
    os.makedirs(os.path.dirname(os.path.abspath(out)), exist_ok=True)
    with open(out, "w", encoding="utf-8") as f:
        f.write(sql)
    print(f"{out} ({len(sql.encode()) // 1024} KB). Paste it once in the new project's SQL editor.")
    return out


if __name__ == "__main__":
    main()
