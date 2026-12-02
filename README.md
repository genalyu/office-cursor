<div align="center">

<img src="docs/screenshots/app-icon.png" width="88" alt="Office Cursor 应用图标">

# Office Cursor

**在 PowerPoint 里预览下一步修改，按 <kbd>Tab</kbd> 采纳。**

[![版本](https://img.shields.io/github/v/release/genalyu/office-cursor?label=release)](https://github.com/genalyu/office-cursor/releases/latest)
![平台](https://img.shields.io/badge/macOS-13%2B-555)
[![许可证](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

简体中文 · [English](README_EN.md)

[使用场景](#使用场景) · [安装](#安装) · [常用操作](#常用操作) · [更新记录](CHANGELOG.md)

</div>

## 使用场景

**给电站项目简报补一张卫星图。** 当前页已经排好勘察、设计和验收三个步骤，流程下方留给项目现场图。

<img src="docs/screenshots/ppt-zh-slide.png" width="850" alt="PowerPoint 编辑窗口中的托帕兹电站简报，流程图下方留白">

**核对建议。** 提供卫星照片后，Office Cursor 在 PowerPoint 左下角显示修改预览。可以先看照片的大小和位置，此时原幻灯片仍可编辑。

<img src="docs/screenshots/ppt-zh-preview.png" width="358" alt="真实建议面板的局部截图，显示配图预览、采纳 Tab 和忽略按钮">

**按 <kbd>Tab</kbd> 采纳。** 照片出现在流程图下方。选中边框和缩放手柄表明它已是 PowerPoint 图片，可以继续移动或裁剪。

<img src="docs/screenshots/ppt-zh-accepted.png" width="850" alt="采纳后的 PowerPoint 幻灯片，卫星照片被选中，原有流程保留">

## 安装

**推荐用 Codex 安装。** 把下面整句话复制到这台 Mac 的 Codex 对话里发送。Codex 会按仓库说明下载、校验并启动应用。

```text
请按这份说明，在我的 Mac 上安装并启动最新版 Office Cursor：https://github.com/genalyu/office-cursor/blob/main/docs/INSTALL.md
```

需要 macOS 13 或更高版本、桌面版 PowerPoint 或 Word，以及已登录的 Codex CLI 或在应用中配置的模型 API。预编译安装包适用于 Apple Silicon。

<details>
<summary>手动安装与更新</summary>

1. 从 GitHub 下载 [Apple Silicon 安装包](https://github.com/genalyu/office-cursor/releases/latest/download/office-cursor-macOS-arm64.zip)，解压后将 Office Cursor.app 拖入「应用程序」。
2. 打开应用，在菜单栏找到 Office Cursor，再打开本地的 `.pptx` 或 `.docx`。首次使用时，按 macOS 提示允许它控制对应的 Office 应用。当前安装包采用临时签名，尚未经过 Apple 公证。
3. 应用会检查 GitHub 新版。要立即检查，打开菜单栏面板，点齿轮 → **通用 → 检查更新**。

Intel Mac 可[从源码构建](docs/USER-GUIDE.zh-CN.md#从源码开始)。

</details>

## 常用操作

| 在哪里 | 可以做什么 |
| --- | --- |
| PowerPoint | 核对文字、布局或配图建议。在对象编辑状态按 <kbd>Tab</kbd> 采纳。编辑文本时按 <kbd>⌥</kbd> + <kbd>⌘</kbd> + <kbd>Return</kbd>，也可点预览面板的「采纳」。 |
| Word | 在当前页对照原文与建议，确认后写入正文。 |
| 切换应用 | Office 留在后台时继续准备建议。切回后会重新核对文稿和当前页，再显示预览。 |
| 菜单栏 | 左键或右键打开同一个快速面板，查看当前文稿、暂停或恢复自动预测。打开主窗口可以提交具体修改要求。 |

[使用指南](docs/USER-GUIDE.zh-CN.md) · [反馈问题](https://github.com/genalyu/office-cursor/issues) · [截图与图片来源](docs/screenshots/README.md) · [MIT 许可证](LICENSE)
