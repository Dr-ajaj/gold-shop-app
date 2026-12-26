import json
import pathlib
import sys
import tempfile
import unittest

sys.path.insert(0, str(pathlib.Path(__file__).parent))
import publish_web  # noqa: E402

CONFIG = {"supabase_url": "https://x.supabase.co/", "supabase_anon_key": "k"}


def build(root, name, version, number="1"):
    folder = root / name
    folder.mkdir()
    (folder / "index.html").write_text('<head>\n  <base href="/a_b/app/">\n  <meta></head>', encoding="utf-8")
    (folder / "version.json").write_text(json.dumps({"version": version, "build_number": number}), encoding="utf-8")
    return folder


class PublishWebTest(unittest.TestCase):
    def test_keeps_the_build_before(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = pathlib.Path(tmp)
            site = root / "site"
            (site / "ab").mkdir(parents=True)
            publish_web.publish("a_b", build(root, "v1", "1.0.0"), site, CONFIG)
            self.assertFalse((site / "ab/app-prev").exists())
            two = build(root, "v2", "1.0.1", "2")
            publish_web.publish("a_b", two, site, CONFIG)
            publish_web.publish("a_b", two, site, CONFIG)  # again: previous stays
            old = (site / "ab/app-prev/index.html").read_text(encoding="utf-8")
            new = (site / "ab/app/index.html").read_text(encoding="utf-8")
            self.assertEqual(publish_web.version_of(site / "ab/app-prev"), ("1.0.0", "1"))
            # Both know the newest build, so a later fix brings everyone forward.
            self.assertIn("latest = 2,", (site / "ab/app-prev/web_channel.js").read_text(encoding="utf-8"))
            self.assertIn('<base href="/ab/app-prev/">', old)
            self.assertIn('<base href="/ab/app/">', new)
            self.assertEqual(old.count("web_channel.js"), 1)
            self.assertEqual(new.count("web_channel.js"), 1)
            self.assertIn('"https://x.supabase.co", key = "k", latest = 2', (site / "ab/app/web_channel.js").read_text(encoding="utf-8"))


if __name__ == "__main__":
    unittest.main()
