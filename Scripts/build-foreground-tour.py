"""Build the Chinese/English build 72 tour from its three public window captures."""
import os
from pathlib import Path
import subprocess
import tempfile

MEDIA = Path(__file__).resolve().parents[1] / "docs/media"
FONT = Path(os.environ.get("OFFICE_CURSOR_CJK_FONT", "/System/Library/Fonts/STHeiti Medium.ttc"))
if not FONT.is_file():
    raise SystemExit("Set OFFICE_CURSOR_CJK_FONT to a Chinese TrueType font or collection.")

scenes = [
    ("word-inline-72.png", 5, "在 Word 里\n按 Tab 采纳", "Review in Word.\nPress Tab to accept.",
     "The lower-left preview compares two titles. Word keeps keyboard focus."),
    ("menu-usage.png", 4, "从菜单栏\n查看协作用量", "Open the menu bar panel\nto see local activity.",
     "Select a time range to see how many suggestions this Mac generated and accepted."),
    ("workspace-general.png", 4, "需要时\n再打开设置", "Open settings from\nthe menu bar.",
     "General settings include the Tab shortcut, appearance and launch at login."),
]


def ffmpeg(*args):
    subprocess.run(["ffmpeg", "-hide_banner", "-loglevel", "error", "-y", *args], check=True)


with tempfile.TemporaryDirectory() as directory:
    work = Path(directory)
    captions = ["WEBVTT", ""]
    elapsed = 0
    for number, (source, seconds, title, english, caption) in enumerate(scenes):
        layout = (
            "[0:v]scale=940:802:force_original_aspect_ratio=decrease:flags=lanczos,format=rgba[window];"
            "[1:v][window]overlay=x=614+(940-w)/2:y=(900-h)/2,"
        )
        for name, value, y, size, color in [
            ("brand", "Office Cursor", 108, 36, "0xffffff"),
            ("title", title, 266, 64, "0xf8fafc"),
            ("english", english, 482, 32, "0xb8c5cf"),
            ("build", "macOS  /  Preview 72", 752, 23, "0x99d7e5"),
        ]:
            text = work / (name + ".txt")
            text.write_text(value)
            layout += (f"drawtext=fontfile='{FONT}':textfile='{text}':x=72:y={y}:fontsize={size}:"
                       f"line_spacing=14:fontcolor={color},")
        clip = work / f"{number}.mp4"
        ffmpeg("-loop", "1", "-framerate", "24", "-i", str(MEDIA / "source" / source),
               "-f", "lavfi", "-i", "color=c=0x181b20:s=1600x900:r=24",
               "-filter_complex", layout + "format=yuv420p", "-t", str(seconds), "-an",
               "-c:v", "libx264", "-preset", "fast", "-crf", "19", str(clip))
        captions.extend([f"00:00:{elapsed:02}.000 --> 00:00:{elapsed + seconds:02}.000", caption, ""])
        elapsed += seconds

    listing = work / "clips.txt"
    listing.write_text("".join(f"file '{n}.mp4'\n" for n in range(len(scenes))))
    movie = MEDIA / "foreground-72.mp4"
    ffmpeg("-f", "concat", "-safe", "1", "-i", str(listing), "-c", "copy", "-movflags", "+faststart", str(movie))
    ffmpeg("-i", str(movie), "-frames:v", "1", str(MEDIA / "foreground-72-poster.png"))
    (MEDIA / "foreground-72.vtt").write_text("\n".join(captions))
