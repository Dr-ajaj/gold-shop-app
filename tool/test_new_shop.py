"""python3 -m unittest tool/test_new_shop.py"""
import json, os, sys, tempfile, unittest

from PIL import Image, ImageDraw

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import new_shop as ns  # noqa: E402


class NewShop(unittest.TestCase):
    def setUp(self):
        self.t = tempfile.TemporaryDirectory()
        self.addCleanup(self.t.cleanup)
        self.logo = os.path.join(self.t.name, "in.png")
        im = Image.new("RGB", (800, 500), "#FFFFFF")
        ImageDraw.Draw(im).ellipse((200, 100, 600, 400), fill="#0F6B4F")
        im.save(self.logo)
        with open(os.path.join(self.t.name, "azure-pipelines.yml"), "w") as f:
            f.write("    values: [dar_dahab]\n")

    def run_it(self, *extra, id="my_shop"):
        a = ns.parser().parse_args([id, "--name", "محل", "--name-en", "My Shop", "--logo", self.logo, *extra])
        return ns.make(a, self.t.name)

    def test_files(self):
        out = self.run_it("--color", "primary=#0f6b4f")
        self.assertEqual(out, os.path.join(self.t.name, "saudi/my_shop"))
        cfg = json.load(open(os.path.join(out, "shop.json"), encoding="utf-8"))
        self.assertEqual((cfg["country"], cfg["app_id"], cfg["exe_name"], cfg["supabase_url"]), ("SA", "app.goldshop.myshop", "MyShop", ""))
        self.assertEqual(cfg["colors"]["primary"], "#0F6B4F")
        self.assertEqual(set(cfg["colors"]), set(ns.IVORY) | {"on_primary"})
        self.assertEqual(cfg["colors"]["on_primary"], "#FFFFFF")
        self.assertEqual(Image.open(os.path.join(out, "logo_mask.png")).size, (480, 344))
        fg = Image.open(os.path.join(out, "app_icon_foreground.png"))
        x0, y0, x1, y1 = fg.getchannel("A").getbbox()
        self.assertLessEqual(((x1 - x0) ** 2 + (y1 - y0) ** 2) ** .5, 1024 * 66 / 108)
        self.assertEqual(fg.getpixel((0, 0))[3], 0)
        self.assertEqual(Image.open(os.path.join(out, "app_icon.png")).mode, "RGB")
        self.assertEqual(len(os.listdir(os.path.join(out, "web"))), 6)
        self.assertIn("[dar_dahab, my_shop]", open(os.path.join(self.t.name, "azure-pipelines.yml")).read())

    def test_again_keeps_the_server(self):
        out = self.run_it()
        with self.assertRaises(SystemExit):
            self.run_it()
        p = os.path.join(out, "shop.json")
        cfg = json.load(open(p, encoding="utf-8"))
        cfg["supabase_url"] = "https://x.example"
        json.dump(cfg, open(p, "w", encoding="utf-8"))
        self.run_it("--force")
        self.assertEqual(json.load(open(p, encoding="utf-8"))["supabase_url"], "https://x.example")
        self.assertEqual(open(os.path.join(self.t.name, "azure-pipelines.yml")).read().count("my_shop"), 1)

    def test_folder_of_the_country(self):
        self.assertEqual(self.run_it("--country", "SY"), os.path.join(self.t.name, "shops/my_shop"))
        for extra in ((), ("--force",)):  # one id, one shop, over both folders
            with self.assertRaises(SystemExit):
                self.run_it(*extra)
        self.assertFalse(os.path.exists(os.path.join(self.t.name, "saudi")))

    def test_refused(self):
        for extra in (["--color", "text=#CCCCCC"], ["--color", "icon_bg=#0F6B4F"], ["--icon-color", "red"], ["--color", "primary=gold"], ["--color", "nope=#000000"], ["--country", "XX"]):
            with self.assertRaises(SystemExit, msg=extra):
                self.run_it(*extra)
        with self.assertRaises(SystemExit):
            self.run_it(id="My-Shop")


if __name__ == "__main__":
    unittest.main()
