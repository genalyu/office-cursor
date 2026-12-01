# Office Cursor

Review AI suggestions inside Microsoft Word and PowerPoint on macOS. Press **Tab** to accept. Office Cursor runs quietly in the menu bar and follows the document in the foreground.

[Download for Apple Silicon](https://github.com/genalyu/office-cursor/releases/download/v0.1.0-preview.73/office-cursor-macOS-arm64.zip) · [Watch the 13-second tour](https://genalyu.github.io/office-cursor/?lang=en#foreground) · [User guide (Chinese)](docs/USER-GUIDE.zh-CN.md) · [简体中文](README.md)

[![Build 72 showing the original and suggested titles in a lower-left Word preview with a Tab action](docs/media/foreground-72-poster.png)](https://genalyu.github.io/office-cursor/?lang=en#foreground)

## Editing in Office

- **Word** considers the entire body page containing the caret. It can revise another paragraph on that page or proactively find an image that helps explain the subject. Review the proposed change at the lower left. Press Tab to accept or continue typing to refresh the suggestion.
- **PowerPoint** previews changes to slide text, layout and images. It searches for public images automatically and accepts optional reference pictures. While editing slide text, use ⌥⌘Return or the shortcut shown in the preview.
- **Switching apps** hands prediction to the foreground editor. Other apps put the assistant on standby. A preview left visible for 15 seconds gives way to another prediction.

## Menu bar and settings

The menu bar symbol changes as Office Cursor reads, predicts, searches, previews and writes. Click it to see the current phase and local activity. The workspace and settings open when you select them in this panel.

<table><tr><td width="29%"><a href="docs/media/source/menu-usage.png"><img src="docs/media/source/menu-usage.png" alt="Menu bar panel with local suggestion and acceptance counts" /></a></td><td width="71%"><a href="docs/media/source/workspace-general.png"><img src="docs/media/source/workspace-general.png" alt="General settings for appearance, Tab and launch at login" /></a></td></tr></table>

[Full-size Word preview](docs/media/source/word-inline-72.png) · [Build 73 whole-page and image tests](docs/OFFICE-CURSOR-QA.md#whole-page-word-predictions-build-73) · [Roadmap](docs/OFFICE-CURSOR-PLAN.md) · [Contributing](CONTRIBUTING.md) · [MIT license](LICENSE)

<details>
<summary>Earlier demos · consecutive edits, image search and editable examples</summary>

[![Word before and after preview](docs/media/word-poster.png)](https://genalyu.github.io/office-cursor/?lang=en#word)

[18-second overview](https://genalyu.github.io/office-cursor/?lang=en#promo) · [74-second demo](https://genalyu.github.io/office-cursor/?lang=en#demo) · [Captions and credits](docs/media/README.md)

An edited replay of real model previews: five consecutive accepted edits, an explicit text-edit request, and an autonomously searched image. **Not a real-time screen recording; scene durations are not latency measurements.**

[![Office Cursor — real model preview replay](docs/media/demo.gif)](https://genalyu.github.io/office-cursor/?lang=en#demo)

### Earlier application windows

The actual search result and review controls on the left; the accepted image in PowerPoint on the right. No reference image was uploaded. Existing text, arrows and step numbers were preserved. Click either screenshot for its original size.

<table><tr><td width="33%"><a href="docs/media/source/native-review.png"><img src="docs/media/source/native-review.png" alt="Native control window with searched image preview, acceptance controls and source link" /></a></td><td width="67%"><a href="docs/media/source/native-accepted.png"><img src="docs/media/source/native-accepted.png" alt="Actual PowerPoint window after native image insertion" /></a></td></tr></table>

The [24-second native-window walkthrough](https://genalyu.github.io/office-cursor/?lang=en#native) edits screenshots from this live test. **It is not continuous screen recording or a latency benchmark.** Watch inline, switch demos or download the MP4 on the bilingual player page. [Capture details and credits](docs/media/README.md).

[Watch the 11-second Word image demo](https://genalyu.github.io/office-cursor/?lang=en#word-image). In Word, ask for a photo, review its source and accept it into the document. [See the image preview](docs/media/source/word-image-preview.jpg) · [See the saved Word document](docs/media/source/word-image-accepted.jpg)

Open the editable result of five consecutive acceptances in build 65. The slide contains the original labels, two arrows, a title, a public-domain photo and its caption. [Download the PowerPoint example](https://github.com/genalyu/office-cursor/raw/refs/heads/main/Examples/Solar-Workflow.pptx)

</details>

## Features

- Give an explicit editing request for the current slide, then preview and accept the proposed change.
- Move, resize and rotate shapes, with a fast geometry preview.
- Edit text, uniform font size, bold and italic styles, and supported native shapes; compose grouped visuals.
- Let the model search public-domain/CC0 images on Wikimedia Commons, choose a real candidate and preview its placement. Uploaded references are optional.
- Review the current suggestion in the control window, accept or dismiss it, pause or retry.
- Follow live prediction, image search, rendering and writeback phases with elapsed time.
- Continue after acceptance; recover accepted unsaved objects across worker restarts using bounded local checkpoints.
- Keep using the control window while macOS waits for Keychain authorization; an existing in-memory connection does not need another key read or rewrite.

Complex replacements may require saving a suggested copy. The floating preview stays in the lower-left of the PowerPoint window, with acceptance controls above it. Review each proposed edit before accepting.

## Download

[Apple Silicon preview v0.1.0-preview.73](https://github.com/genalyu/office-cursor/releases/download/v0.1.0-preview.73/office-cursor-macOS-arm64.zip) · [Release notes and checksum](https://github.com/genalyu/office-cursor/releases/tag/v0.1.0-preview.73)

Unzip and open `Office Cursor.app`. To start it in the menu bar at login, enable the login option under General. Pausing automatic prediction applies to both editors and persists across restarts. Open the desktop Word or PowerPoint app for the document you want to edit. Click the menu bar icon to open the workspace or settings. App Configuration contains the model connection and environment check. Intel Mac users currently need a source build. This package passed CI tests and packaging checks; it is not Apple-notarized.

Use **环境检查… (Environment Check)** in the app or menu to find missing local dependencies without reading the Keychain. The copyable summary excludes credentials, slide contents and full local paths. Installation checks do not verify model login or network access. [Troubleshooting guide](docs/USER-GUIDE.zh-CN.md#环境检查).

## Build and run

Install Xcode Command Line Tools (Swift 5.9+). For Word text and paragraph formatting only, clone the repository, run `./Scripts/build-app.sh`, then `./Scripts/check-environment.sh word`. For Word image search, set up the Python environment below. For PowerPoint, install desktop PowerPoint. LibreOffice is optional in the built app.

```sh
git clone https://github.com/genalyu/office-cursor.git
cd office-cursor
python3 -m venv .venv
. .venv/bin/activate
pip install -r requirements.txt
./Scripts/check-environment.sh
./Scripts/build-app.sh
open "dist/Office Cursor.app"
```

[Other releases](https://github.com/genalyu/office-cursor/releases): check the commit, architecture and dependencies. Default lightweight source builds discover the repository's `.venv`; relocated apps require a Python installation with Pillow in a supported location.

For Word, open a copy of the [Word example](Examples/Word-Demo.docx) and place the cursor in a body paragraph. Review the automatic suggestion in Word. Open the workspace from the menu bar for a specific instruction.

Five consecutive Word acceptances were verified against the saved public DOCX. Office Cursor now follows the active document. [Word verification record](docs/OFFICE-CURSOR-QA.md#five-word-acceptances-and-switching-files)

For PowerPoint, follow these steps.

1. Open a copy of [Tab-Demo.pptx](Examples/Tab-Demo.pptx) in PowerPoint.
2. Configure Codex CLI, OpenAI or Alibaba Cloud Bailian in the model settings. API keys stay in macOS Keychain; Codex CLI must already be signed in.
3. Bring PowerPoint to the foreground. Edit, release the mouse and review the suggestion.
4. Accept, dismiss, or pause. Accepted changes lead to another suggestion without a fixed round limit.

A proposal failing model-output validation gets one immediate correction attempt before the normal 15/30/60-second backoff. Network/service faults, rate limits and empty proposals retain backoff; authorization errors require fixing the connection. An active session can make repeated billable model requests.

## Performance and verification

A measured geometry-render example took **0.103 seconds**, versus **2.998 seconds** with LibreOffice on the same machine. This is one rendering-stage measurement, **not end-to-end latency**. Text, new shapes and images still need full rendering. Model response latency depends on the provider, model and context. Image search adds network work and a second model call.

Common text edits and new native shapes use compact instructions. Actual qwen4-max samples, excluding user review and background waiting:

| Scenario | Model response | Preview rendering |
| --- | --- | --- |
| Two text edits | 1.793 / 2.106 s | 2.621 / 2.636 s |
| Three aligned number labels | 4.608 s | 2.404 s |
| Next automatic shape suggestion | 6.686 s | 1.732 s |

Session profile reuse reduced warm full-preview time from **2.206–2.276 s to 1.499–1.517 s** in a same-slide benchmark, preserving all RGBA pixels and PPTX parts. Cold initialization remains. A three-label response is 517 bytes in compact form versus 2,626 bytes as DrawingML. Neither the payload reduction nor these samples imply a fixed speedup for every model or document; complex styling retains the full DrawingML path.

Build 50 prepares the before-page render while the model responds. One real text request reached display-ready in **5.11 s**, including 1.71 s model and 1.09 s result rendering; native acceptance and continuation passed. With a fixed simulated 2-second model, the controlled benchmark measured 4.23–4.66 s → 3.28–3.33 s with identical preview pixels and PPTX parts. [Reproduction and timing definitions](docs/PERFORMANCE.md).

[Validation notes](docs/QA-2026-11-28.md) distinguish mocked regressions from live provider requests and actual PowerPoint writes. [Office Cursor roadmap](docs/OFFICE-CURSOR-PLAN.md).

## Privacy

The chosen model receives slide text, object properties and up to eight recent content states. Whole-slide images are off by default. Search keywords go to Wikimedia Commons; candidate images and source metadata go to the model. The prompt requests generic keywords, which is not a guarantee of sensitive-data redaction.

Accepted snapshots are cached locally for at most twelve pages and seven days, with source/structure checks before restoration. The app does not automatically save your original file. No application analytics are implemented. [Security and data handling](SECURITY.md).

## Development

```sh
./Scripts/test-offline.sh
python3 Scripts/test-fast-preview.py --benchmark # optional LibreOffice comparison
```

[Contributing](CONTRIBUTING.md) · [Report an issue](https://github.com/genalyu/office-cursor/issues/new/choose) · [MIT License](LICENSE)
