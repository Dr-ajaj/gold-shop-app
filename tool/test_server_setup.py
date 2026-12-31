"""python3 -m unittest tool/test_server_setup.py

With PGHOST/PGPORT/PGUSER of a throwaway local Postgres, the whole file is
also run there (supabase/tests/stub_*.sql stand in for Supabase)."""
import os, re, subprocess, sys, tempfile, unittest

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import server_setup as ss  # noqa: E402

SA = {"shop_id": "my_shop", "name_ar": "مجوهرات '\\الندى$$", "customer_no": 7, "country": "SA", "supabase_url": ""}
SY = {"shop_id": "other", "name_ar": "محل", "customer_no": 8, "supabase_url": "https://abcxyz.supabase.co"}


class Text(unittest.TestCase):
    def test_refusals(self):
        for shop, owner in ((SA, "nobody"), (SA, "a'b@x.co"), ({**SA, "name_ar": " "}, "a@b.co"), ({**SY, "supabase_url": ""}, "a@b.co")):
            with self.assertRaises(SystemExit):
                ss.build(shop, owner, ss.migrations())

    def test_every_migration_once_in_order(self):
        sql = ss.build(SA, "a@b.co", ss.migrations())
        names = [n for n, _ in ss.migrations()]
        self.assertEqual(re.findall(r"^-- ===== (\d+_\S+) =====$", sql, re.M), names)
        self.assertTrue(sql.rstrip().endswith("commit;"))
        self.assertIn(ss.SAUDI_OPEN, sql)
        self.assertNotIn(ss.SAUDI_OPEN, ss.build(SY, "a@b.co", ss.migrations()))
        self.assertNotIn("<project-ref>.supabase.co", ss.build(SY, "a@b.co", ss.migrations()))

    def test_the_folder(self):
        with tempfile.TemporaryDirectory() as t:
            out = ss.main(["saudi_base", "--owner", "a@b.co", "--out", os.path.join(t, "x.sql")])
            self.assertTrue(open(out, encoding="utf-8").read().startswith("-- saudi_base:"))
        with self.assertRaises(SystemExit):
            ss.main(["no_such_shop", "--owner", "a@b.co"])


@unittest.skipUnless(os.environ.get("PGHOST"), "no local Postgres")
class RunIt(unittest.TestCase):
    db = "gold_server_setup_test"

    def psql(self, *a, db=None, inp=None, ok=True):
        r = subprocess.run(["psql", "-v", "ON_ERROR_STOP=1", "-qAt", "-d", db or self.db, *a], input=inp, capture_output=True, text=True)
        if ok and r.returncode:
            self.fail(r.stderr[-2000:])
        return r.stdout.strip() if ok else r

    def setUp(self):
        self.psql("-c", f"drop database if exists {self.db}", "-c", f"create database {self.db}", db="postgres")
        self.addCleanup(lambda: self.psql("-c", f"drop database if exists {self.db}", db="postgres"))
        for f in ("stub_supabase", "stub_extensions"):
            self.psql("-f", os.path.join(ss.ROOT, f"supabase/tests/{f}.sql"))

    def install(self, shop, owner="Owner@Shop.co", ok=True):
        sql = ss.build(shop, owner, ss.migrations())
        # The stubs above stand in for these three.
        return self.psql("-f", "-", inp=re.sub(r"(?m)^create extension if not exists (http|pg_cron|pg_net)\b.*$", "", sql), ok=ok)

    def test_saudi(self):
        self.install(SA)
        self.assertEqual(self.psql("-c", "select name_ar, customer_no, staff_limit_set from public.shops"), f"{SA['name_ar']}|7|f")
        self.assertEqual(self.psql("-c", "select email, role, user_id is null from public.members"), "owner@shop.co|owner|t")
        self.assertEqual(self.psql("-c", "select value #>> '{}' from public.app_config where key = 'manifest_url'"), "https://dr-ajaj.github.io/myshop/latest.json")
        self.assertEqual(self.psql("-c", "select jobname from cron.job order by 1"), "chat-purge-hourly\nday-summary-hourly\nhub-clean-daily\nprice-history-trim\nprice-targets-10m\npush-dead-tokens-hourly\nsync_min_build\ntrim-cron-log-daily")
        self.assertEqual(self.psql("-c", "select count(*) from public.shop_features"), "0")
        self.assertEqual(self.psql("-c", "select count(*) from public.features where not released"), "0")
        # What no package decides is open by itself in a Saudi shop.
        outside = "select string_agg(key, ',' order by key) from public.features where always_open and key in ('piece_barcode', 'photo_webp', 'staff_confirm', 'staff_chat')"
        self.assertEqual(self.psql("-c", outside), "photo_webp,piece_barcode,staff_chat,staff_confirm")
        self.assertEqual(self.psql("-c", "select count(*) from storage.buckets where not public"), "1")
        # No other shop's name anywhere in the data.
        dump = subprocess.run(["pg_dump", "--data-only", "-d", self.db], capture_output=True, text=True, check=True).stdout
        for w in ("دار دهب", "dardahab", "dar_dahab"):
            self.assertFalse(w in dump, w)
        self.assertEqual(self.psql("-c", "select count(*) from public.activity_log"), "0")
        # The owner's first confirmed sign-in opens the shop, and he can work in it.
        self.psql("-c", "insert into auth.users (id, email, email_confirmed_at) values ('00000000-0000-0000-0000-0000000000a1', 'owner@shop.co', now())")
        self.assertEqual(self.psql("-c", "select user_id from public.members"), "00000000-0000-0000-0000-0000000000a1")
        # A second run, and a run on a server with a shop, change nothing.
        r = self.install({**SA, "name_ar": "غيره"}, ok=False)
        self.assertNotEqual(r.returncode, 0)
        self.assertIn("already holds a shop", r.stderr)
        self.assertEqual(self.psql("-c", "select name_ar from public.shops"), SA["name_ar"])

    def test_syrian_keeps_its_price_job(self):
        self.install(SY)
        self.assertIn("https://abcxyz.supabase.co/functions", self.psql("-c", "select command from cron.job where jobname = 'fetch-prices-15m'"))
        # Every 5 minutes since v193, and its history trims itself.
        self.assertEqual(self.psql("-c", "select schedule from cron.job where jobname = 'fetch-prices-15m'"), "*/5 * * * *")
        self.assertEqual(self.psql("-c", "select schedule from cron.job where jobname = 'price-history-trim'"), "17 3 * * *")

    def test_syrian_on_the_saudi_base(self):
        self.install({**SY, "base": "saudi"})
        self.assertIn("https://abcxyz.supabase.co/functions", self.psql("-c", "select command from cron.job where jobname = 'fetch-prices-15m'"))
        outside = "select string_agg(key, ',' order by key) from public.features where always_open and key in ('piece_barcode', 'photo_webp', 'staff_confirm', 'staff_chat')"
        self.assertEqual(self.psql("-c", outside), "photo_webp,piece_barcode,staff_chat,staff_confirm")

    def test_a_failure_leaves_nothing(self):
        files = ss.migrations() + [("99999999999999_v999_bad", "select 1/0;")]
        sql = ss.build(SA, "a@b.co", files)
        r = self.psql("-f", "-", inp=re.sub(r"(?m)^create extension if not exists (http|pg_cron|pg_net)\b.*$", "", sql), ok=False)
        self.assertIn("division by zero", r.stderr)
        self.assertEqual(self.psql("-c", "select to_regclass('public.shops') is null"), "t")


if __name__ == "__main__":
    unittest.main()
