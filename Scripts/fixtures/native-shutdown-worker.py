#!/usr/bin/env python3
"""Opt-in UI fixture: real native write on one configured PUBLIC test deck, no model.

Install only as stage-drawing.py in a disposable app copy. Keep the production
worker as stage-drawing-real.py and provide native-shutdown-config.json beside it.
The separately configured preview must already match the open public fixture.
"""
import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

resources = Path(__file__).resolve().parent
config = json.loads((resources / "native-shutdown-config.json").read_text())
source = Path(config["source"]).resolve(strict=True)
if (sys.argv[1:2] != ["session"] or len(sys.argv) < 3 or "--api-stdin" in sys.argv
        or Path(sys.argv[2]).resolve() != source
        or source.name != "Write-Pause-Test.pptx"
        or hashlib.sha256(source.read_bytes()).hexdigest() != config["sourceSHA256"]):
    raise SystemExit("This fixture only accepts its unchanged public Write-Pause-Test.pptx; API use is prohibited.")
if os.getpgrp() != os.getpid():
    os.setpgid(0, 0)
root = Path(config["evidenceRoot"])
evidence = root / "runs" / str(os.getpid())
evidence.mkdir(parents=True, mode=0o700)
os.environ["PPT_CURSOR_ACCEPTED_CACHE"] = str(root / "checkpoints")
spec = importlib.util.spec_from_file_location("staging", resources / "stage-drawing-real.py")
staging = importlib.util.module_from_spec(spec)
spec.loader.exec_module(staging)
control = Path(os.environ["PPT_CURSOR_CONTROL_DIRECTORY"])
(evidence / "control.txt").write_text(str(control))
preview = control / "native-shutdown-preview"
shutil.copytree(Path(config["preview"]), preview)
baseline = json.loads((preview / "baseline.json").read_text())
if not staging.matches_document(baseline["document"], source):
    raise SystemExit("Preview belongs to another document")
revision = staging.file_revision(source)
print("真实写入暂停测试：仅修改公开测试副本，不调用模型。", flush=True)
with staging.preview_transaction() as active:
    if active:
        binary = resources.parent / "MacOS/OfficeCursor"
        subprocess.run([str(binary), "--show-staged-preview", str(preview)], check=True)
        accepted = preview / "accepted.json"
        if accepted.exists():
            shutil.copy2(accepted, evidence / "accepted.json")
            (evidence / "native-finished-at.json").write_text(json.dumps(time.time()))
            final = json.loads(accepted.read_text())
            staging.save_checkpoint(source, revision, preview / "after.pptx", [baseline, final])
            (evidence / "checkpoint-finished-at.json").write_text(json.dumps(time.time()))
            (evidence / "stop-observed.json").write_text(json.dumps((control / "stop").exists()))
        else:
            (evidence / "not-accepted").touch()
print("真实写入暂停测试已结束。", flush=True)
