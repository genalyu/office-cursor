#!/usr/bin/env python3
"""Compare request sizes and rendered outputs with scripted responses, not provider speed."""
import argparse
import importlib.util
import json
from pathlib import Path
import subprocess
from unittest.mock import patch
from zipfile import ZipFile
from PIL import Image


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output", type=Path, required=True, help="A new benchmark directory")
    args = parser.parse_args()
    root = args.output.resolve()
    root.mkdir(parents=True, exist_ok=False)
    repo = Path(__file__).resolve().parents[1]
    control = root / "control"
    control.mkdir()
    for name in ("stage-drawing.py", "shape_inserts.py", "web_assets.py"):
        data = subprocess.check_output(["git", "show", f"v0.1.0-preview.52:Scripts/{name}"], cwd=repo)
        (control / name).write_bytes(data)
    source = repo / "Examples/Tab-Demo.pptx"
    state = dict(document=str(source), slideID=256, width=720, height=540,
                 selectedIDs=[], editingText=False, objects=[
                     dict(id=json.dumps([f"TextBox {n}", 1], separators=(",", ":")), text=text,
                          x=60+(n-1)*190, y=200, width=145, height=45, rotation=0)
                     for n, text in enumerate(("Research", "Design", "Deliver"), 1)])
    history = root / "history.json"
    history.write_text(json.dumps([state]))
    picture = root / "fixture.png"
    Image.new("RGB", (240, 120), "green").save(picture)
    asset = dict(path=picture, title="Controlled benchmark fixture", license="CC0",
                 creator="Generated test fixture", sourceURL="test-fixture:generated")
    selection = dict(summary="插入测试图片", referenceID="reference-0",
                     placement=dict(x=80, y=310, width=400, height=200))
    results = {}
    for label, script in (("control", control / "stage-drawing.py"),
                          ("focused", repo / "Scripts/stage-drawing.py")):
        spec = importlib.util.spec_from_file_location(label, script)
        module = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(module)
        calls = []

        def model(settings, instructions, context, images, schema, **options):
            calls.append(dict(textBytes=len((instructions + context + json.dumps(schema)).encode()),
                              responseFields=len(schema["properties"]), imageCount=len(images)))
            if len(calls) == 1:
                return dict(summary="搜图", drawing="", replaceID=None, imageSearch="test fixture")
            return dict(selection, drawing="", replaceID=None, imageSearch=None) if label == "control" else dict(selection)

        destination = root / label / "output"
        destination.parent.mkdir(exist_ok=True)
        with patch.object(module, "api_proposal", side_effect=model), \
             patch.object(module, "web_search", return_value=[asset]), \
             patch.object(module.uuid, "uuid4", return_value=type("ID", (), {"hex": "fixed"})()):
            module.predict_preview(source, "256", history, destination, api={"model": "scripted"},
                                   user_instruction="在下方插入图片，保留已有标签")
        results[label] = calls
    for name in ("before.png", "after.png", "overlay.png"):
        with Image.open(root / "control/output" / name) as a, Image.open(root / "focused/output" / name) as b:
            assert a.size == b.size and a.convert("RGBA").tobytes() == b.convert("RGBA").tobytes(), name
    with ZipFile(root / "control/output/after.pptx") as a, ZipFile(root / "focused/output/after.pptx") as b:
        assert {n:a.read(n) for n in a.namelist()} == {n:b.read(n) for n in b.namelist()}
    results["allPreviewPixelsAndPPTXPartsEqual"] = True
    results["selectionTextReduction"] = 1 - results["focused"][1]["textBytes"] / results["control"][1]["textBytes"]
    (root / "results.json").write_text(json.dumps(results, indent=2))
    print(json.dumps(results, indent=2))


if __name__ == "__main__":
    main()
