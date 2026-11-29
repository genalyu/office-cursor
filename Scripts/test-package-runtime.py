"""Run with the unpacked app's --launch-native-worker, without a configured Python."""
import importlib.util
from pathlib import Path
import ssl
import sys
import tempfile
from unittest.mock import patch
from zipfile import ZipFile

from PIL import Image

resources = Path(sys.argv[1]).resolve()
assert Path(sys.executable).resolve() == resources / "Runtime/bin/python3.12"
assert sys.flags.ignore_environment and sys.flags.no_user_site and sys.dont_write_bytecode
assert Path(Image.__file__).resolve().is_relative_to(resources / "Runtime")
assert ssl.create_default_context().get_ca_certs(), "The runtime cannot verify HTTPS services"
sys.path.insert(0, str(resources))
from word_image import write_fragment

spec = importlib.util.spec_from_file_location("staging", resources / "stage-drawing.py")
staging = importlib.util.module_from_spec(spec)
spec.loader.exec_module(staging)
fixture = Path(__file__).resolve().parents[1] / "Examples/Tab-Demo.pptx"


def two_pages(source, output):
    with ZipFile(source) as deck, ZipFile(output, "x") as result:
        for item in deck.infolist():
            data = deck.read(item)
            if item.filename == "ppt/presentation.xml":
                data = data.replace(b"</p:sldIdLst>", b'<p:sldId id="950" r:id="rId179"/></p:sldIdLst>')
            elif item.filename == "ppt/_rels/presentation.xml.rels":
                data = data.replace(b"</Relationships>", b'<Relationship Id="rId179" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide12.xml"/></Relationships>')
            elif item.filename == "[Content_Types].xml":
                data = data.replace(b"</Types>", b'<Override PartName="/ppt/slides/slide12.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/></Types>')
            result.writestr(item.filename, data)
        second = deck.read("ppt/slides/slide1.xml").replace(b"<p:sld ", b'<p:sld show="0" ')
        second = second.replace(b"<p:cSld>", b'<p:cSld><p:bg><p:bgPr><a:solidFill><a:srgbClr val="2255BB"/></a:solidFill><a:effectLst/></p:bgPr></p:bg>')
        result.writestr("ppt/slides/slide12.xml", second)
        result.writestr("ppt/slides/_rels/slide12.xml.rels", deck.read("ppt/slides/_rels/slide1.xml.rels"))


with tempfile.TemporaryDirectory() as tmp:
    scratch = Path(tmp)
    image = scratch / "picture.png"
    Image.new("RGB", (64, 48), "orange").save(image)
    fragment = scratch / "picture.docx"
    write_fragment({"path": image, "title": "QA", "license": "CC0", "sourceURL": "https://commons.wikimedia.org/"}, fragment)
    with ZipFile(fragment) as doc:
        assert doc.read("word/media/photo.png") == image.read_bytes()
    original = scratch / "two.pptx"
    two_pages(fixture, original)
    selected = scratch / "second.pptx"
    staging.isolate_preview_slide(original, 2, selected)
    with ZipFile(selected) as deck:
        assert staging.slide_part(deck, "950") == "ppt/slides/slide12.xml"
        assert b'val="2255BB"' in deck.read("ppt/slides/slide12.xml")
        assert b'show="0"' not in deck.read("ppt/slides/slide12.xml") and "docProps/thumbnail.jpeg" not in deck.namelist()
    if "--system-preview" in sys.argv:
        for page, expected in [(1, "white"), (2, "blue")]:
            output = scratch / f"{page}.png"
            with patch.object(staging, "libreoffice", return_value=None):
                staging.render_pages(scratch, page, [(original, output)])
            with Image.open(output) as thumb:
                assert thumb.width >= 600 and abs(thumb.width / thumb.height - 4 / 3) < .02
                r, g, b = thumb.convert("RGB").getpixel((thumb.width // 2, thumb.height // 2))
                assert (min(r, g, b) > 230 if expected == "white" else b > r + 65 and b > g + 50), (page, r, g, b)
print("Verified packaged interpreter, TLS roots, Pillow, Word image and selected PowerPoint page.")
