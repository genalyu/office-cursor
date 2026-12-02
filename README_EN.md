<div align="center">

<img src="docs/screenshots/app-icon.png" width="88" alt="Office Cursor app icon">

# Office Cursor

**Preview an edit in PowerPoint. Press <kbd>Tab</kbd> to apply it.**

[![Version](https://img.shields.io/github/v/release/genalyu/office-cursor?label=release)](https://github.com/genalyu/office-cursor/releases/latest)
![Platform](https://img.shields.io/badge/macOS-13%2B-555)
[![License](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

[简体中文](README.md) · English

[PowerPoint walkthrough](#powerpoint-walkthrough) · [Installation](#installation) · [Controls](#controls) · [Changelog](CHANGELOG.md)

</div>

## PowerPoint walkthrough

**Add a satellite photo to a project briefing.** The Topaz Solar Farm slide already covers the site survey, array design and commissioning. The space beneath the workflow is reserved for a site photo.

<img src="docs/screenshots/ppt-en-slide.png" width="850" alt="PowerPoint editing window showing three project milestones and an empty area for the site photo">

**Review the placement.** With the satellite image supplied, Office Cursor shows the proposed layout in the lower-left corner of PowerPoint. The slide stays editable while you review it.

<img src="docs/screenshots/ppt-en-preview.png" width="358" alt="Close-up of the native preview showing the proposed photo below the workflow">

**Press <kbd>Tab</kbd> to accept.** The photo is now selected on the slide. Use PowerPoint’s handles to resize it, or move and crop it as you would any other picture.

<img src="docs/screenshots/ppt-en-accepted.png" width="850" alt="The satellite photo selected in PowerPoint beneath the original workflow">

## Installation

**Install with Codex.** Copy the following message into Codex on your Mac. The linked instructions cover downloading, verifying and launching the app.

```text
Install and launch the latest Office Cursor on my Mac using these instructions: https://github.com/genalyu/office-cursor/blob/main/docs/INSTALL.md
```

Requires macOS 13 or later, desktop PowerPoint or Word, and either a signed-in Codex CLI or a model API configured in the app. The prebuilt download runs on Apple Silicon.

<details>
<summary>Manual installation and updates</summary>

1. Download the [Apple Silicon ZIP](https://github.com/genalyu/office-cursor/releases/latest/download/office-cursor-macOS-arm64.zip) from GitHub. Unzip it and drag Office Cursor.app into Applications.
2. Launch Office Cursor, find it in the menu bar, and open a local `.pptx` or `.docx`. Grant permission to control the relevant Office app when macOS asks. The current package is ad-hoc signed and has not been notarized by Apple.
3. Office Cursor checks GitHub for updates. To check immediately, open the menu bar panel and choose the gear → **通用 → 检查更新** (General → Check for Updates).

Intel Mac users can [build from source](docs/USER-GUIDE.zh-CN.md#从源码开始).

</details>

## Controls

| Where | What you can do |
| --- | --- |
| PowerPoint | Review text, layout and image suggestions. Press <kbd>Tab</kbd> when editing objects. While typing text, use <kbd>⌥</kbd> + <kbd>⌘</kbd> + <kbd>Return</kbd>, or click the accept button. |
| Word | Compare the original passage with its proposed edit on the current page, then accept it into the document. |
| Switching apps | Suggestions continue to prepare while Office is in the background. When you return, Office Cursor checks the document and page before showing the preview. |
| Menu bar | Click or right-click the icon to see the current document and pause or resume predictions. Open the main window to request a specific change. |

[User guide (Chinese)](docs/USER-GUIDE.zh-CN.md) · [Report an issue](https://github.com/genalyu/office-cursor/issues) · [Screenshot credits](docs/screenshots/README.md) · [MIT license](LICENSE)
