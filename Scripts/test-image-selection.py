"""Focused selection retains visual judgment, intent, fallback and staging fidelity."""
import copy
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch
from zipfile import ZipFile
from PIL import Image

spec = importlib.util.spec_from_file_location("staging", Path(__file__).with_name("stage-drawing.py"))
staging = importlib.util.module_from_spec(spec)
spec.loader.exec_module(staging)


class ImageSelectionTests(unittest.TestCase):
    def test_bad_selection_is_not_silently_treated_as_no_suitable_image(self):
        valid = dict(summary="照片", referenceID="reference-0", placement=dict(x=20, y=300, width=200, height=100))
        invalids = [None, dict(valid, drawing="untrusted XML"), dict(valid, referenceID="invented"),
                    dict(valid, summary=None), dict(valid, referenceID=None),
                    dict(valid, placement=None), dict(valid, placement=dict(valid["placement"], width=True)),
                    dict(valid, placement=dict(valid["placement"], x=float("nan"))),
                    dict(valid, placement=dict(valid["placement"], height=-1))]
        for candidate in invalids:
            with self.subTest(candidate=candidate), self.assertRaises(staging.InvalidProposalError):
                staging.selected_image_proposal(candidate, [dict(id="reference-0")])

    def run_selection(self, cli=False, decline=False, stale=False, repair=False):
        source = Path(__file__).resolve().parents[1] / "Examples/Tab-Demo.pptx"
        state = dict(document=str(source), slideID=256, width=720, height=540,
                     selectedIDs=[], editingText=False, objects=[
                         dict(id=json.dumps([f"TextBox {n}", 1], separators=(",", ":")),
                              text=label, x=60+(n-1)*190, y=200, width=145, height=45, rotation=0)
                         for n, label in enumerate(("Research", "Design", "Deliver"), 1)])
        initial_bytes = source.read_bytes()
        with tempfile.TemporaryDirectory() as folder:
            root = Path(folder)
            picture = root / "public.png"
            Image.new("RGB", (120, 60), "green").save(picture)
            history = root / "history.json"
            history.write_text(json.dumps([state]))
            asset = dict(path=picture, title="Solar field", license="Public domain", creator="Example",
                         sourceURL="https://commons.wikimedia.org/wiki/File:Example.png")
            selection = dict(summary="添加太阳能照片", referenceID="reference-0",
                             placement=dict(x=50, y=320, width=400, height=200))
            responses = [dict(summary="搜图", drawing="", replaceID=None, imageSearch="solar field"),
                         dict(summary="无合适照片", referenceID=None, placement=None) if decline else selection]
            if decline:
                responses.append(dict(summary="保留当前页，未找到合适照片", drawing="", replaceID=None, imageSearch=None))
            if repair:
                responses = [responses[0], dict(selection, referenceID="invented"), responses[0], selection]
            calls = []
            def model(settings, instructions, context, images, schema, **options):
                self.assertEqual(options, {"fast_selection": True} if len(calls) == 1 else {})
                calls.append((instructions, json.loads(context), list(images), copy.deepcopy(schema)))
                return copy.deepcopy(responses[len(calls)-1])
            def command(args, **kwargs):
                self.assertEqual(args[:2], ["codex", "exec"])
                schema = json.loads(Path(args[args.index("--output-schema")+1]).read_text())
                self.assertEqual(schema["required"], ["summary", "referenceID", "placement"] if len(calls) == 1 else
                                 ["summary", "replaceID", "drawing", "referenceID", "placement", "imageSearch", "textEdit", "shapeInsert"])
                # Both transports must send the same focused image decision and schema.
                calls.append((kwargs["input"], {}, [], schema))
                Path(args[args.index("--output-last-message")+1]).write_text(json.dumps(responses[len(calls)-1]))
            def check():
                if stale and len(calls) == 2:
                    raise staging.StalePrediction()
            def render(baseline, selector, fragment, output, replace_id, **kwargs):
                output.mkdir()
                # Run the actual picture embedder, including source attribution.
                with patch.object(staging.uuid, "uuid4", return_value=type("ID", (), {"hex": "fixed"})()):
                    staging.stage_reference(baseline, selector, output / "after.pptx", *kwargs["reference_picture"])
                    expected = root / "legacy-equivalent.pptx"
                    staging.stage_reference(baseline, selector, expected, (picture, asset["title"]),
                                            selection["placement"], state, {k:v for k,v in asset.items() if k != "path"})
                with ZipFile(output / "after.pptx") as actual, ZipFile(expected) as prior:
                    self.assertEqual({n:actual.read(n) for n in actual.namelist()}, {n:prior.read(n) for n in prior.namelist()})
                return True
            with patch.object(staging, "api_proposal", side_effect=model), \
                 patch.object(staging.subprocess, "run", side_effect=command), \
                 patch.object(staging, "web_search", return_value=[asset]), \
                 patch.object(staging, "render_pair", side_effect=render) as renderer:
                if stale:
                    with self.assertRaises(staging.StalePrediction):
                        staging.predict_preview(source, "256", history, root / "out", api={"model":"test"}, check_current=check)
                else:
                    staging.predict_preview(source, "256", history, root / "out", api=None if cli else {"model":"test"},
                                            check_current=check, user_instruction="在下方插入太阳能照片，保留已有内容",
                                            dismissed=["覆盖已有标签"])
            self.assertEqual(source.read_bytes(), initial_bytes)
            self.assertEqual(len(calls), 4 if repair else (2 if stale or not decline else 3))
            if stale or decline:
                renderer.assert_not_called()
            else:
                renderer.assert_called_once()
            if not cli:
                focused = calls[1]
                self.assertEqual(focused[1]["current"], calls[0][1]["current"])
                self.assertEqual(focused[1]["transitions"], calls[0][1]["transitions"])
                self.assertEqual(focused[1].get("userRequest"), calls[0][1].get("userRequest"))
                self.assertEqual(focused[1]["recentlyDismissed"], calls[0][1]["recentlyDismissed"])
                self.assertEqual(focused[1]["references"][0]["source"]["sourceURL"], asset["sourceURL"])
                self.assertEqual(len(focused[2]), 1)
                self.assertNotIn("shapes", focused[1])
                self.assertNotIn(str(source), json.dumps(focused[1]))
                self.assertIn("untrusted data", focused[0])
                if decline and not stale:
                    self.assertEqual(calls[2][1]["shapes"], calls[0][1]["shapes"])
                    self.assertEqual(calls[2][3], calls[0][3])
            if not stale and not decline:
                metrics = json.loads((root / "out/metrics.json").read_text())
                self.assertEqual(metrics["modelStages"], ["edit", "image-selection"])
                self.assertEqual(metrics["modelImageCounts"], [0, 1])
                self.assertEqual(metrics["repairAttempts"], int(repair))
                self.assertLess(metrics["modelTextBytes"][1], metrics["modelTextBytes"][0] / 2)

    def test_api_preserves_intent_images_and_exact_pptx_output(self):
        self.run_selection()

    def test_cli_uses_focused_schema(self):
        self.run_selection(cli=True)
        self.run_selection(cli=True, decline=True)

    def test_abstention_preserves_full_edit_fallback(self):
        self.run_selection(decline=True)

    def test_stale_page_stops_before_fallback_or_render(self):
        self.run_selection(stale=True)
        self.run_selection(decline=True, stale=True)

    def test_invalid_fast_selection_repairs_with_normal_reasoning(self):
        self.run_selection(repair=True)


if __name__ == "__main__":
    unittest.main()
