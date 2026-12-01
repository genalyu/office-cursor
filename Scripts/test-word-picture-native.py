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
                anchor = paragraphs[0 if final else 1]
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
        index = 0 if final else 1
        anchor = baseline["paragraphs"][index]
        assert final or baseline["selectionEnd"] < anchor["start"]
        edit = {"operation": "insertImageAfter", "paragraphStart": anchor["start"], "before": "图像校验 🌱", "after": "solar farm"}
        request = file.parent / "request.json"
        request.write_text(json.dumps({"baseline": baseline, "proposal": {"edits": [edit]},
                                       "image": {"path": str(fragment), "description": description}}))
        result = bridge("apply", request)
        assert result.returncode == 0, result.stderr
        fresh = bridge("capture", file)
        assert fresh.returncode == 0 and json.loads(fresh.stdout) == json.loads(result.stdout), fresh.stderr
        assert json.loads(fresh.stdout)["visuals"][0]["description"] == description
        assert bridge("apply", request).returncode != 0
        save_or_close(file, "save")
        with ZipFile(file) as package:
            tree = ET.fromstring(package.read("word/document.xml"))
            paragraphs = tree.find(W + "body").findall(W + "p")
            assert len(paragraphs) == (2 if final else 5)
            text = lambda p: "".join(t.text or "" for t in p.iter(W + "t"))
            expected = baseline["body"].rstrip("\r").split("\r")
            assert [text(p) for p in paragraphs] == expected[:index+1] + [""] + expected[index+1:]
            assert paragraphs[index].find(W + "pPr/" + W + "jc").get(W + "val") == "right"
            assert all(r.find(W + "rPr/" + W + "b") is not None for r in paragraphs[index].findall(W + "r") if text(r))
            assert paragraphs[index+1].find(".//{*}docPr").get("descr") == description
            embed = paragraphs[index+1].find(".//{*}blip").attrib
            rel_id = embed["{http://schemas.openxmlformats.org/officeDocument/2006/relationships}embed"]
            rels = ET.fromstring(package.read("word/_rels/document.xml.rels"))
            relationship = next(rel for rel in rels if rel.get("Id") == rel_id)
            assert relationship.get("TargetMode") != "External"
            assert package.read("word/" + relationship.get("Target"))
    finally:
        save_or_close(file, "close")


def check_page_scope(file, split):
    """Use Word's actual automatic page breaks and keep the caret off the edit target."""
    with ZipFile(ROOT / "Examples/Word-Demo.docx") as source, ZipFile(file, "x") as output:
        for item in source.infolist():
            data = source.read(item)
            if item.filename == "word/document.xml":
                root = ET.fromstring(data)
                body = root.find(W + "body")
                for p in body.findall(W + "p"):
                    body.remove(p)
                lines = ["Solar arrays reflect light. " * 400] if split else [
                    f"Field note {n:03}: Topaz Solar Farm." for n in range(100)]
                for i, line in enumerate(lines):
                    para = ET.Element(W + "p")
                    ET.SubElement(ET.SubElement(para, W + "r"), W + "t").text = line
                    body.insert(i, para)
                data = ET.tostring(root, encoding="utf-8")
            output.writestr(item, data)
    subprocess.run(["open", "-a", "Microsoft Word", str(file)], check=True)
    try:
        for _ in range(40):
            response = bridge("capture", file)
            if response.returncode == 0 and response.stdout.strip() != "null":
                break
            time.sleep(0.15)
        response.check_returncode()
        first = json.loads(response.stdout)
        assert first["pageStart"] == 0 and first["pageEnd"] < len(first["body"])
        parts = first["paragraphs"]
        assert "".join(p["text"] for p in parts) == first["body"][:first["pageEnd"]]
        assert parts[0]["partial"] if split else len(parts) > 8
        target = parts[-1]
        text = target["text"].removesuffix("\r")
        edit = dict(operation="replaceText", paragraphStart=target["start"], before=text, after=text.replace("Solar", "solar", 1)
                    if split else text.replace("note", "NOTE"))
        req = file.with_suffix(".json")
        req.write_text(json.dumps(dict(baseline=first, proposal=dict(edits=[edit]))))
        # Moving the caret is a test action. The real capture never changes the selection.
        script = """function run([p,n]) {
            const w=Application("com.microsoft.Word");
            if(String(w.activeDocument.posixFullName()).replace(/^\/private\/tmp\//, "/tmp/") !== p.replace(/^\/private\/tmp\//, "/tmp/")) throw Error("wrong fixture");
            w.selection.selectionStart=Number(n); w.selection.selectionEnd=Number(n);
        }"""
        def select(position):
            subprocess.run(["osascript", "-l", "JavaScript", "-e", script, str(file), str(position)], check=True)
        select(first["pageEnd"] + 1)
        second = json.loads(bridge("capture", file).stdout)
        assert second["pageNumber"] == 2 and second["pageStart"] == first["pageEnd"]
        assert bridge("apply", req).returncode != 0
        select(0)
        result = bridge("apply", req)
        assert result.returncode == 0, result.stderr
        restored = json.loads(result.stdout)
        start = target["start"]
        assert restored["body"] == first["body"][:start] + edit["after"] + first["body"][start + len(text):]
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
        for split in (False, True):
            check_page_scope(directory / f"Page-{uuid.uuid4()}.docx", split)
        print("Verified native pagination, stale page rejection, and editing an off-caret target and a page fragment.")
        print("Verified native middle and final image insertion, exact body, styled Unicode, embedded source and stale replay.")
