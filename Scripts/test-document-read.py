"""Read failures stay distinct from model faults and never start stale inference."""
import importlib.util
import json
import multiprocessing
import os
import time
from pathlib import Path
import subprocess
import tempfile
import unittest
from unittest.mock import patch

spec=importlib.util.spec_from_file_location('staging',Path(__file__).with_name('stage-drawing.py'))
staging=importlib.util.module_from_spec(spec)
spec.loader.exec_module(staging)


def watch_with_fixture_reader(folder, events):
    root = Path(folder)
    os.environ["PPT_CURSOR_CONTROL_DIRECTORY"] = folder

    def capture(*args, **kwargs):
        events.send("read")
        raise StopIteration

    try:
        with patch.object(staging, "phase", side_effect=events.send), \
             patch.object(staging.subprocess, "check_output", side_effect=capture), \
             patch.object(staging, "predict_preview", side_effect=AssertionError("unexpected prediction")):
            staging.watch_preview(root / "test.pptx", root / "preview")
    except StopIteration:
        pass
    events.close()


class DocumentReadTests(unittest.TestCase):
    def test_permission_and_invalid_reader_output_have_redacted_read_errors(self):
        cases=[subprocess.CalledProcessError(1,['reader'],stderr=b'/Users/private/script.js: Not authorized (-1743)'),
               subprocess.CalledProcessError(1,['reader'],stderr=b'/Users/private/script.js: failed'),
               b'bad JSON', b'[]', b'{"missingDocument":true}']
        for value in cases:
            with self.subTest(value=value), tempfile.TemporaryDirectory() as folder:
                root=Path(folder);source=root/'test.pptx';source.touch()
                with patch.object(staging.subprocess,'check_output',side_effect=[value]), \
                     patch.object(staging,'predict_preview') as model:
                    with self.assertRaises(staging.DocumentReadError) as caught:
                        staging.watch_preview(source,root/'preview',root/'canvas')
                self.assertIn('PowerPoint',str(caught.exception))
                self.assertNotIn('/Users/private',str(caught.exception))
                model.assert_not_called()

    def test_background_worker_wakes_only_for_foreground_or_stop(self):
        context = multiprocessing.get_context("spawn")
        for stop in (False, True):
            with self.subTest(stop=stop), tempfile.TemporaryDirectory() as folder:
                root = Path(folder)
                marker = root / "powerpoint-background"
                marker.touch()
                receive, send = context.Pipe(duplex=False)
                worker = context.Process(target=watch_with_fixture_reader, args=(folder, send))
                worker.start()
                send.close()
                try:
                    self.assertTrue(receive.poll(8))
                    self.assertEqual(receive.recv(), "待切回")
                    (root / "retry").touch()
                    self.assertFalse(receive.poll(0.65), "Launched a reader while backgrounded")
                    resumed = time.monotonic()
                    if stop:
                        (root / "stop").touch()
                    else:
                        marker.unlink()
                        self.assertTrue(receive.poll(3))
                        self.assertEqual(receive.recv(), "read")
                        print(f"Foreground signal to fixture read notification: {(time.monotonic() - resumed) * 1000:.2f} ms")
                    worker.join(3)
                    self.assertEqual(worker.exitcode, 0)
                    with self.assertRaises(EOFError):
                        receive.recv()
                finally:
                    if worker.is_alive():
                        worker.kill()
                        worker.join()
                    receive.close()

    def test_timeout_shows_read_failure_then_recovers(self):
        errors=[subprocess.TimeoutExpired(['reader'],20),
                subprocess.CalledProcessError(1,['reader'],stderr=b'Apple event timed out (-1712)')]
        for error in errors:
            with self.subTest(error=error), tempfile.TemporaryDirectory() as folder:
                root=Path(folder);source=root/'test.pptx';source.touch()
                state=dict(document=str(source),slideID=256,width=720,height=540,objects=[])
                with patch.object(staging.subprocess,'check_output',side_effect=[error,json.dumps(state),json.dumps(state)]), \
                     patch.object(staging,'predict_preview',side_effect=StopIteration) as model, \
                     patch.object(staging,'restore_checkpoint',return_value=None), \
                     patch.object(staging,'phase') as phase, patch.object(staging.time,'sleep'):
                    with self.assertRaises(StopIteration):
                        staging.watch_preview(source,root/'preview',root/'canvas')
                self.assertEqual(model.call_count,1)
                names=[call.args[0] for call in phase.call_args_list]
                self.assertIn('读取失败',names)
                self.assertNotIn('待切回',names)

    def test_timeout_during_freshness_check_invalidates_prediction(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder);source=root/'test.pptx';source.touch()
            state=dict(document=str(source),slideID=256,width=720,height=540,objects=[])
            def predict(*args,**kwargs):
                with self.assertRaises(staging.StalePrediction):
                    args[8]()
                raise StopIteration()
            with patch.object(staging.subprocess,'check_output',side_effect=[json.dumps(state),json.dumps(state),
                    subprocess.TimeoutExpired(['reader'],20)]), \
                 patch.object(staging,'predict_preview',side_effect=predict), \
                 patch.object(staging,'restore_checkpoint',return_value=None), patch.object(staging.time,'sleep'):
                with self.assertRaises(StopIteration):
                    staging.watch_preview(source,root/'preview',root/'canvas')


if __name__=='__main__':
    unittest.main()
