"""Exercise the production Word bridge on disposable DOCX files. Requires desktop Word."""
import json
import subprocess
import tempfile
import time
import uuid
from pathlib import Path
from xml.etree import ElementTree as ET
from zipfile import ZipFile

from PIL import Image
from word_image import write_fragment

ROOT = Path(__file__).resolve().parents[1]
BRIDGE = ROOT / "Sources/MacIntegration/Resources/word.js"
W = "{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"


def bridge(*args):
    return subprocess.run(["osascript", "-l", "JavaScript", str(BRIDGE), *map(str, args)],
                          capture_output=True, text=True, timeout=45)


def save_or_close(file, action):
    script = '''function run([path, action]) {
        const word = Application("com.microsoft.Word"), doc = word.documents.byName(path);
        if (!doc.exists()) return;
        if (String(doc.posixFullName()).replace(/^\\/private\\/tmp\\//, "/tmp/") !== path.replace(/^\\/private\\/tmp\\//, "/tmp/")) throw Error("wrong fixture");
        if (action === "save") doc.save(); else doc.close({saving:"no"});
    }'''
    subprocess.run(["osascript", "-l", "JavaScript", "-e", script, str(file), action], check=True, timeout=20)


def make_fixture(file, final):
    with ZipFile(ROOT / "Examples/Word-Demo.docx") as source, ZipFile(file, "x") as output:
        for part in source.infolist():
            data = source.read(part)
            if part.filename == "word/document.xml":
                root = ET.fromstring(data)
                body = root.find(W + "body")
                paragraphs = body.findall(W + "p")
                if final:
                    for paragraph in paragraphs[1:]:
                        body.remove(paragraph)
                anchor = paragraphs[0]
                props = ET.Element(W + "pPr")
                ET.SubElement(props, W + "jc", {W + "val": "right"})
                anchor.insert(0, props)
                run = anchor.find(W + "r")
                style = ET.Element(W + "rPr")
                ET.SubElement(style, W + "b")
                run.insert(0, style)
                run.find(W + "t").text = "图像校验 🌱"
                data = ET.tostring(root, encoding="utf-8")
            output.writestr(part, data)


def check(file, fragment, description, final):
    make_fixture(file, final)
    subprocess.run(["open", "-a", "Microsoft Word", str(file)], check=True)
    try:
        for _ in range(30):
            response = bridge("capture", file)
            if response.returncode == 0 and response.stdout.strip() != "null":
                break
            time.sleep(0.1)
        response.check_returncode()
        baseline = json.loads(response.stdout)
        edit = {"operation": "insertImageAfter", "paragraphStart": 0, "before": "图像校验 🌱", "after": "solar farm"}
        request = file.parent / "request.json"
        request.write_text(json.dumps({"baseline": baseline, "proposal": {"edits": [edit]},
                                       "image": {"path": str(fragment), "description": description}}))
        result = bridge("apply", request)
        assert result.returncode == 0, result.stderr
        fresh = bridge("capture", file)
        assert fresh.returncode == 0 and json.loads(fresh.stdout) == json.loads(result.stdout), fresh.stderr
        assert bridge("apply", request).returncode != 0
        save_or_close(file, "save")
        with ZipFile(file) as package:
            tree = ET.fromstring(package.read("word/document.xml"))
            paragraphs = tree.find(W + "body").findall(W + "p")
            assert len(paragraphs) == (2 if final else 5)
            text = lambda p: "".join(t.text or "" for t in p.iter(W + "t"))
            expected = baseline["body"].rstrip("\r").split("\r")
            assert [text(p) for p in paragraphs] == [expected[0], "", *expected[1:]]
            assert paragraphs[0].find(W + "pPr/" + W + "jc").get(W + "val") == "right"
            assert all(r.find(W + "rPr/" + W + "b") is not None for r in paragraphs[0].findall(W + "r") if text(r))
            assert paragraphs[1].find(".//{*}docPr").get("descr") == description
            embed = paragraphs[1].find(".//{*}blip").attrib
            rel_id = embed["{http://schemas.openxmlformats.org/officeDocument/2006/relationships}embed"]
            rels = ET.fromstring(package.read("word/_rels/document.xml.rels"))
            relationship = next(rel for rel in rels if rel.get("Id") == rel_id)
            assert relationship.get("TargetMode") != "External"
            assert package.read("word/" + relationship.get("Target"))
    finally:
        save_or_close(file, "close")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="office-word-picture-") as tmp:
        directory = Path(tmp).resolve()
        picture = directory / "qa.png"
        Image.new("RGB", (96, 48), "green").save(picture)
        fragment = directory / f"office-image-{uuid.uuid4()}.docx"
        description = write_fragment({"title": "QA & image", "license": "CC0", "path": picture,
                                      "sourceURL": "https://commons.wikimedia.org/"}, fragment)
        for final in (False, True):
            check(directory / f"Public-{uuid.uuid4()}.docx", fragment, description, final)
        print("Verified native middle and final image insertion, exact body, styled Unicode, embedded source and stale replay.")
