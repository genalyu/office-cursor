# Install Office Cursor on a Mac

The public download is for Apple Silicon on macOS 13 or later. For Intel Macs, use the [source build instructions](USER-GUIDE.zh-CN.md#从源码开始).

1. Find the newest published macOS build in the [official GitHub Releases](https://github.com/genalyu/office-cursor/releases). Include prereleases. The Apple Silicon assets are named `office-cursor-macOS-arm64.zip` and `office-cursor-macOS-arm64.zip.sha256`. Download both from the same tag to a temporary directory.
2. In that directory, run `shasum -a 256 -c office-cursor-macOS-arm64.zip.sha256`. After the checksum passes, extract the ZIP with `ditto -x -k office-cursor-macOS-arm64.zip unpacked`. Verify the app with `codesign --verify --deep --strict "unpacked/Office Cursor.app"`. The bundle identifier is `io.github.genalyu.pptcursor`.
3. For a new install, place the app in `~/Applications/Office Cursor.app` and open it. If Office Cursor is already installed, compare its integer `CFBundleVersion` with the downloaded app. Open the existing copy if it is current or newer. To upgrade an older copy, let Office Cursor quit normally and keep the previous bundle until the new one has launched.
4. Verify the running app's path and build. It starts in the menu bar. Open desktop PowerPoint or Word to begin. A signed-in Codex CLI or configured API connection provides the model.

Build 76 and later check GitHub at launch and every 12 hours while running. The menu bar offers an update when one is available. To check manually, open the gear, then **通用 → 检查更新**. The current release uses an ad-hoc signature. macOS may ask the user to approve opening the app or unlocking an existing Keychain connection.
