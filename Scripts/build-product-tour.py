"""Render the two single-language cuts from the public PowerPoint edit sequence."""
from pathlib import Path
import subprocess
import tempfile

from PIL import Image, ImageDraw, ImageFont

MEDIA = Path(__file__).resolve().parents[1] / "docs/media"
SOURCE = MEDIA / "source"
FONT = "/System/Library/Fonts/Supplemental/Arial.ttf"
BOLD = "/System/Library/Fonts/Supplemental/Arial Bold.ttf"
CJK = "/System/Library/Fonts/STHeiti Medium.ttc"
W, H = 1280, 720
DURATIONS = [3, 4, 5, 4]
COPY = {
    "zh": [
        ("从三个步骤开始", "当前幻灯片"),
        ("建议加上顺序与连接箭头", "修改预览"),
        ("按 Tab 采纳，流程图仍可编辑", "采纳后"),
        ("在 Word 里，也能顺手精简标题", "标题建议"),
    ],
    "en": [
        ("Start with three steps", "Current slide"),
        ("Preview the sequence and arrows", "Suggested edit"),
        ("Press Tab to keep the editable diagram", "Accepted"),
        ("In Word, tighten a heading", "Suggested heading"),
    ],
}


def font(size, lang, bold=False):
    return ImageFont.truetype(CJK if lang == "zh" else (BOLD if bold else FONT), size)


def slide(index, lang):
    number = [0, 2, 5][index]
    image = Image.open(SOURCE / f"process-{number:02d}.png").convert("RGB").resize((820, 615), Image.Resampling.LANCZOS)
    if lang == "zh":
        draw = ImageDraw.Draw(image)
        for x, label in [(75, "调研"), (292, "设计"), (508, "交付")]:
            draw.rectangle((x-2, 230, x+108, 269), fill="white")
            draw.text((x, 247), label, anchor="lm", font=font(23, lang), fill="#141722")
        if index == 2:
            draw.rectangle((305, 95, 430, 142), fill="white")
            draw.text((367, 120), "工作流程", anchor="mm", font=font(23, lang, True), fill="#334155")
    return image.crop((28, 78, 710, 320)).resize((1074, 381), Image.Resampling.LANCZOS)


def frame(index, lang):
    zh = lang == "zh"
    im = Image.new("RGB", (W, H), "#151820")
    d = ImageDraw.Draw(im)
    heading, stage = COPY[lang][index]
    host = "PowerPoint" if index < 3 else "Word"
    accent = "#ff986d" if index < 3 else "#91b7ff"
    d.rounded_rectangle((68, 44, 75, 75), radius=3, fill=accent)
    d.text((92, 59), host, font=font(26, "en", True), anchor="lm", fill="#ffffff")
    d.text((1210, 60), "Office Cursor", font=font(24, "en"), anchor="rm", fill="#bfc3d0")
    d.text((68, 137), heading, font=font(45, lang, True), anchor="lm", fill="#ffffff")
    d.rounded_rectangle((66, 210, 1214, 645), radius=18, fill="white")
    if index < 3:
        im.paste(slide(index, lang), (102, 234))
    else:
        d.text((126, 276), "原文" if zh else "Original", font=font(23, lang), fill="#5e6676")
        before = "用户访谈阶段性工作情况总结" if zh else "Progress report on the user interview phase"
        after = "用户访谈阶段总结" if zh else "User interview summary"
        d.text((124, 340), before, font=font(36, lang), anchor="lm", fill="#565d69")
        d.line((124, 404, 1150, 404), fill="#d7dce5", width=2)
        d.text((126, 457), "建议" if zh else "Suggestion", font=font(23, lang), fill="#365d99")
        d.text((124, 540), after, font=font(43, lang, True), anchor="lm", fill="#172e50")
    d.text((69, 683), stage, font=font(21, lang), anchor="lm", fill="#c4cad5")
    return im


def ffmpeg(*args):
    subprocess.run(["ffmpeg", "-y", "-hide_banner", "-loglevel", "error", *map(str, args)], check=True)


for locale in COPY:
    with tempfile.TemporaryDirectory() as work:
        directory = Path(work)
        scenes = [frame(i, locale) for i in range(4)]
        scenes[2].save(MEDIA / f"tour-{locale}.png", optimize=True)
        # Dissolve between captured states while keeping text legible during holds.
        for i, (scene, seconds) in enumerate(zip(scenes, DURATIONS)):
            scene.save(directory / f"{i}.png")
            clip = directory / f"{i}.mp4"
            ffmpeg("-loop", 1, "-framerate", 24, "-i", directory / f"{i}.png",
                   "-vf", "fade=t=in:d=0.18:color=0x151820", "-t", seconds, "-an",
                   "-c:v", "libx264", "-pix_fmt", "yuv420p", "-crf", 17, "-preset", "fast", clip)
        listing = directory / "clips.txt"
        listing.write_text("".join(f"file '{i}.mp4'\n" for i in range(4)))
        ffmpeg("-f", "concat", "-safe", 1, "-i", listing, "-c", "copy", "-movflags", "+faststart", MEDIA / f"tour-{locale}.mp4")
        elapsed = 0
        cues = ["WEBVTT", ""]
        for (title, _), duration in zip(COPY[locale], DURATIONS):
            cues.extend([f"00:00:{elapsed:02d}.000 --> 00:00:{elapsed+duration:02d}.000", title, ""])
            elapsed += duration
        (MEDIA / f"tour-{locale}.vtt").write_text("\n".join(cues))
