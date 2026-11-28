"""Requested edits stay on their page and stop steering after acceptance."""
import importlib.util
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("staging", Path(__file__).with_name("stage-drawing.py"))
staging = importlib.util.module_from_spec(spec)
spec.loader.exec_module(staging)


class InstructionTests(unittest.TestCase):
    def test_timing_separates_search_checks_from_network_work(self):
        source = Path(__file__).resolve().parents[1] / "Examples/Tab-Demo.pptx"
        state = dict(document=str(source), slideID=256, width=720, height=540, objects=[])
        clock = [0.0]
        def check():
            clock[0] += 0.25
        answers = iter([
            dict(summary="搜图", drawing="", replaceID=None, imageSearch="solar power"),
            dict(summary="添加照片", drawing="", replaceID=None, referenceID="reference-0",
                 placement=dict(x=10,y=10,width=100,height=100), imageSearch=None)])
        def model(*args):
            clock[0] += 2
            return next(answers)
        def search(query, directory, verify):
            clock[0] += 3
            verify()
            return [dict(path=Path("image.png"),title="public image",license="Public domain")]
        def render(source, slide, fragment, output, *args, **kwargs):
            clock[0] += 1
            output.mkdir()
            return True
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            history = root / "history.json"
            history.write_text(json.dumps([state]))
            with patch.object(staging.time, "monotonic", side_effect=lambda:clock[0]), \
                    patch.object(staging, "copy_live_geometry", return_value=None), \
                    patch.object(staging, "model_shapes", return_value=[]), \
                    patch.object(staging, "api_proposal", side_effect=model), \
                    patch.object(staging, "web_search", side_effect=search), \
                    patch.object(staging, "reference_inputs", return_value=([dict(id="reference-0")], [])), \
                    patch.object(staging, "render_pair", side_effect=render):
                staging.predict_preview(source, "256", history, root / "out", api={"model":"test"},
                                        check_current=check)
            metrics = json.loads((root / "out/metrics.json").read_text())
            self.assertEqual(metrics["modelSeconds"], [2, 2])
            self.assertEqual(metrics["searchSeconds"], 3)
            self.assertEqual(metrics["renderSeconds"], 1)
            self.assertGreaterEqual(metrics["foregroundCheckSeconds"], 1)
            self.assertEqual(metrics["predictionSeconds"], clock[0])
            self.assertEqual(metrics["localProcessingSeconds"], 0)
            self.assertAlmostEqual(sum(metrics["modelSeconds"]) + sum(metrics[k] for k in
                ("searchSeconds", "renderSeconds", "foregroundCheckSeconds", "localProcessingSeconds")),
                metrics["predictionSeconds"])

    def test_explicit_request_skips_only_initial_debounce(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            source = folder / "test.pptx"
            source.touch()
            before = dict(document=str(source), slideID=256, width=720, height=540,
                          objects=[dict(id="shape", x=0)])
            changed = dict(before, objects=[dict(id="shape", x=10)])
            request = dict(text="向右移动", document=str(source), slideID=256)
            for explicit, edited, expected_waits in ((True, False, 0), (False, False, 1), (True, True, 1)):
                with self.subTest(explicit=explicit, edited=edited):
                    snapshots = [before, changed, changed] if edited else [before, before]
                    def predict(baseline, slide, history, *args, **kwargs):
                        self.assertEqual(json.loads(history.read_text())[-1]["objects"], snapshots[-1]["objects"])
                        raise StopIteration()
                    with patch.object(staging.subprocess, "check_output", side_effect=[json.dumps(s) for s in snapshots]) as capture, \
                            patch.object(staging, "predict_preview", side_effect=predict), \
                            patch.object(staging.time, "sleep") as sleep, \
                            patch.object(staging, "restore_checkpoint", return_value=None):
                        with self.assertRaises(StopIteration):
                            staging.watch_preview(source, folder / "preview", folder / "canvas",
                                                  instruction=request if explicit else None)
                    self.assertEqual(capture.call_count, len(snapshots))
                    self.assertEqual(sleep.call_count, expected_waits)
                    self.assertTrue(all(call.args == (0.5,) for call in sleep.call_args_list))

    def test_scope_and_validation(self):
        with tempfile.TemporaryDirectory() as tmp:
            source = Path(tmp) / "test.pptx"
            source.touch()
            request = dict(text=" 将标题改为测试 ", document=str(source), slideID=256)
            state = dict(document=str(source), slideID=256)
            self.assertEqual(staging.instruction_text(request, source, state), "将标题改为测试")
            for changed in (None, dict(state, slideID=257), dict(state, document=str(source.parent / "other.pptx"))):
                with self.assertRaises(ValueError):
                    staging.instruction_text(request, source, changed)
            for changes in (dict(text=""), dict(text="x"*2001), dict(slideID=True), dict(document="wrong"), dict(extra=1)):
                with self.assertRaises(ValueError):
                    staging.instruction_text(dict(request, **changes), source, state)

    def test_request_is_forwarded_and_explanation_preserved(self):
        source = Path(__file__).resolve().parents[1] / "Examples/Tab-Demo.pptx"
        state = dict(document=str(source), slideID=256, width=720, height=540, objects=[
            dict(id=json.dumps([f"TextBox {n}", 1], separators=(",", ":")),
                 x=60+(n-1)*190, y=200, width=145, height=45, rotation=0)
            for n in range(1, 4)])
        with tempfile.TemporaryDirectory() as tmp:
            history = Path(tmp) / "history.json"
            history.write_text(json.dumps([state]))
            answer = dict(summary="当前标题已经符合要求", drawing="", replaceID=None)
            with patch.object(staging, "api_proposal", return_value=answer) as api:
                reason = staging.predict_preview(source, "256", history, Path(tmp) / "out",
                                                 api={"model": "test"}, user_instruction="保持原有标题")
            self.assertEqual(reason, answer["summary"])
            self.assertEqual(json.loads(api.call_args.args[2])["userRequest"], "保持原有标题")
            self.assertIn("Prioritize that request", api.call_args.args[1])

    def test_acceptance_returns_to_automatic_suggestions(self):
        with tempfile.TemporaryDirectory() as tmp:
            folder = Path(tmp)
            source = folder / "test.pptx"
            source.touch()
            before = dict(document=str(source), slideID=256, width=720, height=540,
                          objects=[dict(id="shape", x=0)])
            after = dict(before, objects=[dict(id="shape", x=10)])
            request = dict(text="向右移动", document=str(source), slideID=256)
            seen = []
            def predict(baseline, slide, history, candidate, *args, **kwargs):
                seen.append(kwargs.get("user_instruction"))
                if len(seen) == 2:
                    raise StopIteration()
                candidate.mkdir()
                (candidate / "summary.txt").write_text("Move")
            def accept(command):
                (Path(command[-1]) / "accepted.json").write_text(json.dumps(after))
            with patch.object(staging.subprocess, "check_output", return_value=json.dumps(before)), \
                    patch.object(staging.subprocess, "run", side_effect=accept), \
                    patch.object(staging, "predict_preview", side_effect=predict), patch.object(staging.time, "sleep"):
                with self.assertRaises(StopIteration):
                    staging.watch_preview(source, folder / "preview", folder / "canvas", instruction=request)
            self.assertEqual(seen, ["向右移动", None])


if __name__ == "__main__":
    unittest.main()
