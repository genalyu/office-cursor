import importlib.util
import io
import json
import sqlite3
import tempfile
import threading
import unittest
from contextlib import redirect_stdout
from pathlib import Path
from unittest.mock import patch
from urllib.parse import parse_qs, urlsplit
from zipfile import ZipFile
from PIL import Image
import web_assets
import word_image
from xml.etree import ElementTree

spec = importlib.util.spec_from_file_location("staging", Path(__file__).with_name("stage-drawing.py"))
staging = importlib.util.module_from_spec(spec)
spec.loader.exec_module(staging)


def page(license_name="Public domain", image="https://upload.wikimedia.org/image.png"):
    return {"title": "File:Solar panel.png", "index": 1, "imageinfo": [{"thumburl": image,
        "descriptionurl": "https://commons.wikimedia.org/wiki/File:Solar_panel.png", "mime": "image/png",
        "extmetadata": {"LicenseShortName": {"value": license_name}, "Artist": {"value": "<b>NASA</b>"}}}]}


class WebAssetTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory()
        self.addCleanup(scratch.cleanup)
        self.root = Path(scratch.name)
        cache = patch.object(web_assets, "CACHE_DB", self.root / "cache" / "thumbs.sqlite3")
        cache.start()
        self.addCleanup(cache.stop)

    def test_each_reuse_requires_a_current_license_and_matching_file_revision(self):
        item = page()
        info = item["imageinfo"][0]
        info["sha1"] = "a" * 40
        png = io.BytesIO()
        Image.new("RGB", (12, 8), "red").save(png, "PNG")
        downloads = []

        def fetch(url, _limit):
            if url.startswith("https://commons.wikimedia.org/w/api.php?"):
                self.assertIn("sha1", url)
                return json.dumps({"query": {"pages": [item]}}).encode()
            downloads.append(url)
            return png.getvalue()

        with patch.object(web_assets, "fetch", side_effect=fetch):
            first = web_assets.search_images("solar", self.root / "a")[0]
            info["extmetadata"]["Artist"]["value"] = "Updated source"
            second = web_assets.search_images("another query", self.root / "b")[0]
            self.assertEqual(first["path"].read_bytes(), second["path"].read_bytes())
            self.assertEqual(second["creator"], "Updated source")
            self.assertEqual(len(downloads), 1)
            info["extmetadata"]["LicenseShortName"]["value"] = "CC BY"
            self.assertEqual(web_assets.search_images("solar", self.root / "c"), [])
            info["extmetadata"]["LicenseShortName"]["value"] = "CC0"
            info["sha1"] = "b" * 40
            web_assets.search_images("solar", self.root / "d")
            self.assertEqual(len(downloads), 2)

    def test_cache_limits_expiry_corruption_and_unwritable_storage(self):
        with patch.object(web_assets, "CACHE_BYTES", 32):
            for n in range(12):
                web_assets.remember_pixels(str(n), b"12345678")
            with sqlite3.connect(web_assets.CACHE_DB) as db:
                self.assertLessEqual(db.execute("SELECT sum(length(pixels)) FROM thumbnails").fetchone()[0], 32)
                db.execute("UPDATE thumbnails SET pixels='bad' WHERE key='11'")
            self.assertIsNone(web_assets.cached_pixels("11"))
            self.assertEqual(web_assets.cached_pixels("10"), b"12345678")
            with patch.object(web_assets.time, "time", return_value=10**15):
                self.assertIsNone(web_assets.cached_pixels("10"))
        for n in range(70):
            web_assets.remember_pixels(str(n), b"x")
        with sqlite3.connect(web_assets.CACHE_DB) as db:
            self.assertEqual(db.execute("SELECT count(*) FROM thumbnails").fetchone()[0], 64)
            db.execute("BEGIN EXCLUSIVE")
            self.assertIsNone(web_assets.cached_pixels("69"))
            web_assets.remember_pixels("busy", b"optional")
        with patch.object(web_assets, "CACHE_DB", self.root):
            web_assets.remember_pixels("key", b"data")
            self.assertIsNone(web_assets.cached_pixels("key"))

    def test_parallel_thumbnail_reads_keep_rank_and_replace_failed_candidates(self):
        pages = []
        png = io.BytesIO()
        Image.new("RGB", (12, 8), "blue").save(png, "PNG")
        for n in range(4):
            item = page(image=f"https://upload.wikimedia.org/{n}.png")
            item["title"] = f"File:{n}.png"
            item["imageinfo"][0]["descriptionurl"] += str(n)
            pages.append(item)
        second_finished = threading.Event()

        def fetch(url, _limit):
            if "/w/api.php?" in url:
                return json.dumps({"query": {"pages": pages}}).encode()
            if url.endswith("/0.png"):
                self.assertTrue(second_finished.wait(2), "thumbnail reads did not overlap")
            if url.endswith("/1.png"):
                second_finished.set()
            if url.endswith("/2.png"):
                raise OSError("unavailable")
            return png.getvalue()

        with patch.object(web_assets, "fetch", side_effect=fetch):
            assets = web_assets.search_images("solar", self.root)
            self.assertEqual([a["title"] for a in assets], ["0.png", "1.png", "3.png"])
            self.assertEqual([a["path"].name for a in assets], ["web-0.png", "web-1.png", "web-2.png"])

    def test_fallback_checks_actual_license_and_pixels_after_empty_or_unreadable_results(self):
        bad_pixels = page(image="https://upload.wikimedia.org/broken.png")
        bad_pixels["imageinfo"][0]["descriptionurl"] += "_broken"
        malformed = page()
        malformed["imageinfo"][0]["extmetadata"] = None
        restricted_pages = [bad_pixels, page("CC BY 4.0"), malformed,
                            page(image="https://example.com/untrusted.png"), page("CC0")]
        png = io.BytesIO()
        Image.new("RGB", (12, 8), "green").save(png, "PNG")
        for word in (False, True):
            with self.subTest(word=word):
                queries, downloads = [], []
                def fetch(url, _limit):
                    if "/w/api.php?" in url:
                        params = parse_qs(urlsplit(url).query)
                        self.assertEqual(params["iiextmetadatafilter"], ["LicenseShortName|Artist|Credit"])
                        terms = params["gsrsearch"][0]
                        queries.append(terms)
                        if "haswbstatement:" in terms:
                            pages = restricted_pages
                        else:
                            pages = [] if terms.startswith("intitle:") else [bad_pixels]
                        return json.dumps({"query": {"pages": pages}}).encode()
                    downloads.append(url)
                    return b"broken" if url.endswith("broken.png") else png.getvalue()
                with patch.object(web_assets, "fetch", side_effect=fetch):
                    assets = web_assets.search_images("metro station", self.root,
                                                      limit=1 if word else 3, prefer_titles=word)
                self.assertEqual(len(queries), 3 if word else 2)
                self.assertEqual(queries[-2], "metro station")
                self.assertIn("haswbstatement:P6216=Q19652|P275=Q6938433", queries[-1])
                self.assertEqual(downloads, ["https://upload.wikimedia.org/broken.png",
                                             "https://upload.wikimedia.org/image.png"])
                self.assertEqual([asset["license"] for asset in assets], ["CC0"])

    def test_cancellation_before_fallback(self):
        fetched = []
        def fetch(url, _limit):
            fetched.append(url)
            return b'{"query":{"pages":[]}}'
        def check_current():
            if fetched:
                raise InterruptedError()
        with patch.object(web_assets, "fetch", side_effect=fetch), self.assertRaises(InterruptedError):
            web_assets.search_images("metro station", self.root, check_current)
        self.assertEqual(len(fetched), 1)

    def test_commons_thumbnail_host_and_source(self):
        thumb = "https://thumb.wikimedia.org/wikipedia/commons/thumb/example.png"
        entry = page(image=thumb)
        result = web_assets.candidates({"query": {"pages": [entry]}})
        self.assertEqual(result[0]["imageURL"], thumb)
        self.assertFalse(web_assets.allowed_url("https://thumb.wikimedia.org.example.org/x"))
        entry["imageinfo"][0]["descriptionurl"] = thumb
        self.assertEqual(web_assets.candidates({"query": {"pages": [entry]}}), [])

    def test_word_fragment_embeds_exact_preview_and_source(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            png = folder / "web-0.png"
            Image.new("RGB", (1200, 600)).save(png)
            asset = {"title": 'Panels & "sun"', "license": "CC0", "path": png,
                     "sourceURL": "https://commons.wikimedia.org/wiki/File:Panels"}
            with patch.object(word_image, "search_images", return_value=[asset]) as search:
                self.assertEqual(word_image.main("solar panels", tmp), 0)
                search.assert_called_once_with("solar panels", folder, limit=1, prefer_titles=True)
            meta = json.loads((folder / "metadata.json").read_text())
            with ZipFile(next(folder.glob("*.docx"))) as z:
                self.assertEqual(z.read("word/media/photo.png"), png.read_bytes())
                doc = ElementTree.fromstring(z.read("word/document.xml"))
                self.assertEqual(len(doc.findall(".//{*}p")), 3)
                self.assertEqual(doc.find(".//{*}docPr").get("descr"), meta["description"])
                self.assertIn(asset["sourceURL"], meta["description"])
                self.assertEqual(doc.find(".//{*}extent").attrib, {"cx": str(480 * 9525), "cy": str(240 * 9525)})

    def test_untrusted_addresses_and_license_filter(self):
        for url in ("http://upload.wikimedia.org/a", "https://127.0.0.1/a", "https://upload.wikimedia.org.evil/a",
                    "https://user@upload.wikimedia.org/a", "https://upload.wikimedia.org:443/a"):
            self.assertFalse(web_assets.allowed_url(url), url)
        self.assertEqual(web_assets.candidates({"query": {"pages": [page("CC BY 4.0"), page(image="https://evil.test/a")]}}), [])
        self.assertEqual(web_assets.candidates({"query": {"pages": [page()]}})[0]["creator"], "NASA")
        with self.assertRaises(ValueError):
            web_assets.VerifiedRedirect().redirect_request(None, None, 302, "", {}, "https://127.0.0.1/private")

    def test_search_downloads_and_normalizes_real_pixels(self):
        data = io.BytesIO()
        Image.new("RGB", (64, 32), "green").save(data, "PNG")
        with tempfile.TemporaryDirectory() as tmp, patch.object(web_assets, "fetch", side_effect=[
            json.dumps({"query": {"pages": [page()]}}).encode(), data.getvalue()]):
            assets = web_assets.search_images("solar panels", Path(tmp))
            self.assertEqual(len(assets), 1)
            with Image.open(assets[0]["path"]) as image:
                self.assertEqual(image.size, (64, 32))
                self.assertEqual(image.mode, "RGBA")
            self.assertEqual(assets[0]["license"], "Public domain")

    def predict_search(self, fail=False, imported=False):
        source = Path(__file__).resolve().parents[1] / "Examples/Tab-Demo.pptx"
        objects = [dict(id=json.dumps([f"TextBox {n}", 1], separators=(",", ":")),
                        x=60+(n-1)*190, y=200, width=145, height=45, rotation=0) for n in range(1, 4)]
        state = dict(document=str(source), slideID=256, width=720, height=540, objects=objects)
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            picture = folder / "solar.png"
            Image.new("RGB", (100, 50), "green").save(picture)
            history = folder / "history.json"
            history.write_text(json.dumps([state]))
            provenance = {"path": picture, "title": "Solar panel", "license": "Public domain",
                          "sourceURL": "https://commons.wikimedia.org/wiki/File:Solar_panel.png", "creator": "NASA"}
            responses = [dict(summary="Search", replaceID=None, drawing="", referenceID=None,
                              placement=None, imageSearch="solar panels"),
                         dict(summary="Insert image",
                              referenceID=None if fail else ("reference-1" if imported else "reference-0"),
                              placement=None if fail else dict(x=50, y=50, width=200, height=100))]
            if fail:
                responses[1].update(replaceID=None, drawing="", imageSearch=None)
            calls = []
            def model(settings, instructions, context, images, schema, **options):
                calls.append((json.loads(context), images, schema))
                return responses[len(calls)-1]
            def render(baseline, selector, fragment, output, replace_id, **kwargs):
                output.mkdir()
                staging.stage_reference(baseline, selector, output / "after.pptx", *kwargs["reference_picture"])
                return True
            staging._last_phase = None
            log = io.StringIO()
            with patch.object(staging, "api_proposal", side_effect=model), \
                 patch.object(staging, "web_search", side_effect=OSError("offline") if fail else None,
                              return_value=[provenance]), \
                 patch.object(staging, "render_pair", side_effect=render) as renderer, redirect_stdout(log):
                staging.predict_preview(source, "256", history, folder / "output",
                                        references=[(picture, "User supplied")] if imported else [], api={"model": "test"})
            phases = [line for line in log.getvalue().splitlines() if line.startswith("PPT_CURSOR_PHASE=")]
            self.assertEqual(phases[:3], ["PPT_CURSOR_PHASE=预测", "PPT_CURSOR_PHASE=搜素材", "PPT_CURSOR_PHASE=预测"])
            self.assertEqual(len(calls), 2)
            self.assertIn("imageSearch", calls[0][2]["required"])
            if fail:
                renderer.assert_not_called()
                self.assertEqual(calls[1][0]["references"], [])
            else:
                self.assertEqual(set(calls[1][2]["required"]), {"summary", "referenceID", "placement"})
                self.assertNotIn("shapes", calls[1][0])
                self.assertEqual(phases[-1], "PPT_CURSOR_PHASE=生成预览")
                self.assertEqual(len(calls[1][0]["references"]), 2 if imported else 1)
                self.assertEqual(len(calls[1][1]), 2 if imported else 1)
                with ZipFile(folder / "output/after.pptx") as package:
                    xml = package.read("ppt/slides/slide1.xml").decode()
                    self.assertIn("Source: https://commons.wikimedia.org/", xml)
                    self.assertIn("License: Public domain", xml)
                self.assertTrue((folder / "output/asset-source.json").is_file())

    def test_model_can_search_without_user_images(self):
        self.predict_search()

    def test_user_images_remain_optional_and_available(self):
        self.predict_search(imported=True)

    def test_search_failure_returns_to_normal_prediction(self):
        self.predict_search(fail=True)

if __name__ == "__main__":
    unittest.main()
