"""Prepare one reviewed Commons image as a self-contained native Word fragment."""
import json
import sys
from pathlib import Path
from xml.sax.saxutils import quoteattr
from zipfile import ZIP_DEFLATED, ZipFile

from PIL import Image
from web_assets import search_images


def write_fragment(asset, target):
    picture = asset["path"]
    description = f'{asset["title"]} | {asset["license"]} | {asset["sourceURL"]}'
    with Image.open(picture) as image:
        scale = min(1, 480 / image.width, 320 / image.height)
        cx, cy = (round(n * scale * 9525) for n in image.size)
    rels = "http://schemas.openxmlformats.org/package/2006/relationships"
    docrels = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
    drawing = "http://schemas.openxmlformats.org/drawingml/2006"
    with ZipFile(target, "x", ZIP_DEFLATED) as package:
        package.writestr("[Content_Types].xml", '''<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
<Default Extension="png" ContentType="image/png"/>
<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>''')
        for path, kind, dest in [("_rels/.rels", "officeDocument", "word/document.xml"),
                                 ("word/_rels/document.xml.rels", "image", "media/photo.png")]:
            package.writestr(path, f'<Relationships xmlns="{rels}"><Relationship Id="rId1" Type="{docrels}/{kind}" Target="{dest}"/></Relationships>')
        package.write(picture, "word/media/photo.png")
        package.writestr("word/document.xml", f'''<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"
xmlns:r="{docrels}" xmlns:wp="{drawing}/wordprocessingDrawing" xmlns:a="{drawing}/main" xmlns:pic="{drawing}/picture">
<w:body><w:p/><w:p><w:r><w:drawing><wp:inline><wp:extent cx="{cx}" cy="{cy}"/>
<wp:docPr id="1" name="Picture" descr={quoteattr(description)}/><a:graphic><a:graphicData uri="{drawing}/picture">
<pic:pic><pic:nvPicPr><pic:cNvPr id="0" name="Picture"/><pic:cNvPicPr/></pic:nvPicPr>
<pic:blipFill><a:blip r:embed="rId1"/><a:stretch><a:fillRect/></a:stretch></pic:blipFill>
<pic:spPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="{cx}" cy="{cy}"/></a:xfrm>
<a:prstGeom prst="rect"><a:avLst/></a:prstGeom></pic:spPr></pic:pic></a:graphicData></a:graphic>
</wp:inline></w:drawing></w:r></w:p><w:p/></w:body></w:document>''')
    return description


def main(query, directory):
    directory = Path(directory)
    assets = search_images(query, directory, limit=1, prefer_titles=True)
    if not assets:
        print("未找到可用的公共领域图片。请换一个更具体的主题。", file=sys.stderr)
        return 2
    asset = assets[0]
    fragment = directory / f"office-image-{directory.name}.docx"
    description = write_fragment(asset, fragment)
    metadata = {key: asset[key] for key in ("title", "license", "sourceURL")}
    metadata["description"] = description
    (directory / "metadata.json").write_text(json.dumps(metadata), encoding="utf-8")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main(*sys.argv[1:]))
    except (ValueError, OSError):
        print("公共素材下载失败，请检查网络后重试。", file=sys.stderr)
        sys.exit(1)
