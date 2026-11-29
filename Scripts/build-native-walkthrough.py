#!/usr/bin/env python3
"""An explicitly labelled edited walkthrough of real native-window screenshots."""
import os
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
MEDIA = ROOT / "docs/media"
FONT = Path(os.environ.get("PPT_CURSOR_VIDEO_FONT", "/System/Library/Fonts/Supplemental/Arial.ttf"))
if not FONT.is_file():
    raise SystemExit("Set PPT_CURSOR_VIDEO_FONT to an installed TrueType font.")

SCENES = [
    ("native-before.png", "01 / YOUR POWERPOINT", "Keep working\nin your slide.",
     "A real public test deck.\nExisting text, arrows and\nstep numbers stay editable."),
    ("native-review.png", "02 / REVIEW THE SUGGESTION", "Ask. Search.\nReview first.",
     "No reference image uploaded.\nThe model found a real photo.\nPreview and source are visible."),
    ("native-accepted.png", "03 / ACCEPTED IN POWERPOINT", "Your decision.\nA real insertion.",
     "The photo was accepted.\nThe five existing objects stayed.\nThe next suggestion followed."),
]


def run(args):
    subprocess.run(["ffmpeg", "-y", "-hide_banner", "-loglevel", "error", *args], check=True)


with tempfile.TemporaryDirectory(prefix="ppt-native-video-") as temporary:
    scratch = Path(temporary)
    clips = []
    captions = ["WEBVTT", ""]
    for index, (asset, kicker, title, body) in enumerate(SCENES):
        files = {}
        for label, value in (("kicker", kicker), ("title", title), ("body", body)):
            files[label] = scratch / f"{index}-{label}.txt"
            files[label].write_text(value)
        # Fit the entire captured window; never reconstruct or repaint its UI.
        filters = ("[0:v]scale=1360:880:force_original_aspect_ratio=decrease,"
                   "pad=1360:880:(ow-iw)/2:(oh-ih)/2:color=0x102539[shot];"
                   "[1:v][shot]overlay=520:100,")
        for label, y, size, color in (("kicker", 128, 21, "0x78e0cf"),
                                      ("title", 235, 48, "white"),
                                      ("body", 450, 24, "0xc4d4db")):
            filters += (f"drawtext=fontfile='{FONT}':textfile='{files[label]}':"
                        f"x=48:y={y}:fontsize={size}:fontcolor={color}:line_spacing=16,")
        filters += (f"drawtext=fontfile='{FONT}':text='OFFICE CURSOR / OPEN SOURCE':x=48:y=55:fontsize=24:fontcolor=white,"
                    f"drawtext=fontfile='{FONT}':text='NATIVE APP SCREENSHOTS / EDITED WALKTHROUGH - NOT REAL-TIME':x=48:y=1010:fontsize=22:fontcolor=0x9eb6c0,"
                    "fade=t=in:st=0:d=0.2,format=yuv420p[out]")
        clip = scratch / f"{index}.mp4"
        run(["-loop", "1", "-framerate", "24", "-i", str(MEDIA / "source" / asset),
             "-f", "lavfi", "-i", "color=c=0x102539:s=1920x1080:r=24", "-filter_complex", filters,
             "-map", "[out]", "-t", "8", "-an", "-c:v", "libx264", "-preset", "fast", "-crf", "20", str(clip)])
        clips.append(clip)
        start, end = index * 8, (index + 1) * 8
        captions += [f"00:00:{start:02}.000 --> 00:00:{end:02}.000",
                     " ".join((title + " " + body).splitlines()), ""]
    listing = scratch / "clips.txt"
    listing.write_text("".join(f"file '{clip}'\n" for clip in clips))
    run(["-f", "concat", "-safe", "0", "-i", str(listing), "-c", "copy", "-movflags", "+faststart",
         str(MEDIA / "native-walkthrough.mp4")])
    (MEDIA / "native-walkthrough.vtt").write_text("\n".join(captions))
    run(["-ss", "10", "-i", str(MEDIA / "native-walkthrough.mp4"), "-frames:v", "1",
         str(MEDIA / "native-poster.png")])
print("Native screenshot walkthrough: 24 seconds. Not a real-time recording.")
