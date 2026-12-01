# Media provenance and reproduction

The Chinese and English videos each follow a Topaz Solar Farm briefing in desktop PowerPoint and Word on macOS. Each language was recorded in its own Office session. The slide uses the project’s public solar workflow example and its supplied NASA satellite image. The Word notes describe the same image. Codex CLI generated the proposals from the open documents and the editing requests.

ScreenCaptureKit recorded the Office document windows and their native suggestion overlays. The PowerPoint worker in preview 76 accepted the proposal through the menu command. The Word capture used the production session, review panel and writeback code with a recording driver activating the confirm button. The slide gained one picture. In Word only the first paragraph changed. The edits trim waiting time, crop the windows, and caption the footage. The English cut slows the brief PowerPoint preview and shows the Word document before and after acceptance.

[Chinese tour](https://genalyu.github.io/office-cursor/#demo) · [English tour](https://genalyu.github.io/office-cursor/en.html#demo)

## Archived material

- `hero.svg`: original, code-authored workflow illustration, not an application screenshot.
- `promo.mp4`: 18-second overview of both editors, combining PowerPoint slide previews with native Word text-review and image-insertion captures.
- `demo.mp4`: 74-second walkthrough of real model-generated previews and accepted changes.
- `demo.gif`: lightweight README preview of the promotional overview.
- `*.vtt`: English captions; all substantive copy is also visible in the video.
- `source/process-00.png`: rendered public `Examples/Tab-Demo.pptx` baseline.
- `source/process-01.png` through `process-05.png`: previews corresponding to five actual accepted edits in PowerPoint on 2026-11-28, using qwen4-max. The first image was preserved as the next round's before-render; the remaining images are their respective after-renders.
- `source/solar-before.png` and `solar-after.png`: a public test slide before and after the model autonomously searched, selected and inserted an image. No user reference images were supplied.
- `source/request-before.png` and `request-after.png`: the real qwen4-max preview of an explicit request to change Research to Discover while retaining the remaining text and formatting; the control-window acceptance and actual PowerPoint result were verified.

- `source/compact-shapes-after.png`: build 44 real qwen4-max preview of three aligned number labels, later accepted as an editable PowerPoint group. This is a rendered slide, not a native application screenshot; it is not part of the current video sequence.

## Build 72 foreground tour

Build 72 used this tour for its cover and Pages video. The 13-second tour uses three native window captures. The Word frame shows a disposable Chinese weekly report and a suggested shorter title. A local model fixture supplied the example response to the production controller. ScreenCaptureKit captured the Word window and the nonactivating review panel together. The text in the report is illustrative. The menu panel shows an empty local usage history and the General page shows the appearance and keyboard settings.

[Word preview](source/word-inline-72.png) · [Menu bar](source/menu-usage.png) · [General settings](source/workspace-general.png) · [Tour with captions](https://genalyu.github.io/office-cursor/?lang=en#foreground)

Rebuild the MP4, poster and English captions with `python3 Scripts/build-foreground-tour.py`. The script requires FFmpeg with drawtext and a Chinese font. Set `OFFICE_CURSOR_CJK_FONT` to supply a font path on another system.

## Native-window captures

- `source/native-before.png`, `native-review.png`, `native-accepted.png`: unretouched window screenshots captured through the computer-use screenshot API during a real qwen4-max request on the public Native-Style-Live test deck. The request asked for a solar-power photo below the existing process. Commons search, preview, provenance and actual native insertion were verified; the original five objects were preserved, and an automatic caption proposal followed.
- The live capture retained the already-unlocked build 40 controller to avoid another credential authorization; its worker/preview were production build 48. Therefore the pictured control window predates the new multiline input and environment-check button. It is a real recorded UI state, not a reconstruction of the newest controller. The source pictures contain only the public test deck and ordinary app controls.
- `source/native-input-test.png`: the build 49 multiline request component in a separately identified native UI test harness. It called no model and edited no presentation; the test status is visible. It is retained as UI verification evidence, not used in the live-workflow video.
- `source/native-solar-credit.json`: the actual selected image's provenance, also retained in the inserted picture's alternative text. It is the same public-domain NASA Topaz image credited below.
- `native-walkthrough.mp4`: 24-second **edited native-screenshot walkthrough**, with a persistent label. It fits each complete window without repainting UI; titles and editorial scene durations are added outside the screenshots. It is not continuous recording or a physical-keyboard test. `native-walkthrough.vtt` supplies captions and `native-poster.png` is a frame from that video.

Rebuild the native-screenshot walkthrough with `python3 Scripts/build-native-walkthrough.py` (FFmpeg with drawtext; optional `PPT_CURSOR_VIDEO_FONT`). The original screenshots are included, so no model, credentials or live PowerPoint session is needed for reproduction.

**The overview and walkthrough are edited demonstrations.** Every scene is labelled accordingly. Process scenes zoom into the diagram; the solar and requested-edit slides are shown in full. Scene durations are editorial and must not be used as latency measurements. No generated mock screenshot is presented as native application footage. See the [live verification report](../QA-2026-11-28.md) for actual timings, writeback and limitations.

The solar image is [Topaz Solar Farm, California Valley](https://commons.wikimedia.org/wiki/File:Topaz_Solar_Farm,_California_Valley.jpg), marked public domain by Commons. Credit: Earth Observatory image by Jesse Allen, using EO-1 ALI data provided courtesy of the NASA EO-1 team; caption by Adam Voiland. Original attribution metadata is in `source/solar-credit.json` and is retained in the inserted picture's alternative text.

Rebuild using FFmpeg with `drawtext` support:

```sh
python3 Scripts/build-demo-media.py
```

The default font is macOS Arial. On other platforms set `PPT_CURSOR_VIDEO_FONT` to an installed TrueType font. There is no paid-media or model dependency in the media build. Rendered frames remain available so the public media can be reproduced without accessing a private presentation or provider account.

The 9-second Word walkthrough uses the public Word demo fixture and two native window captures in `source/word-review.png` and `source/word-result.png`. The first frame shows the real CLI proposal and the second frame shows the accepted sentence in Word. The clip uses edited screenshots.

## Word image search

The build 62 preview and acceptance JPEGs show the packaged Office Cursor window and Microsoft Word with a public test DOCX. The only processing was resizing and JPEG encoding. The image embedded in the document is [Topaz Solar Farm, California Valley](https://commons.wikimedia.org/wiki/File:Topaz_Solar_Farm,_California_Valley.jpg), marked public domain by Wikimedia Commons.

The 11-second `word-image.mp4` shows these two captures with English captions. Playback is edited for legibility.
