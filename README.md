<p align="center">
  <img src="docs/media/hero.svg" alt="Office Cursor — 你编辑，AI 接着想。先预览，再采纳。" width="100%" />
</p>

<p align="center">
  <a href="https://github.com/genalyu/office-cursor/actions/workflows/preview.yml"><img src="https://github.com/genalyu/office-cursor/actions/workflows/preview.yml/badge.svg" alt="Build and tests" /></a>
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-138c85" alt="MIT License" /></a>
  <img src="https://img.shields.io/badge/macOS-13%2B-263c50" alt="macOS 13 or later" />
  <img src="https://img.shields.io/badge/status-preview-e9aa4b" alt="Preview" />
</p>

<p align="center">
  简体中文 · <a href="README_EN.md">English</a><br />
  <a href="https://genalyu.github.io/office-cursor/">在线演示</a> · <a href="#开始使用">开始使用</a> · <a href="docs/USER-GUIDE.zh-CN.md">使用指南</a> · <a href="docs/OFFICE-CURSOR-PLAN.md">路线图</a> · <a href="CONTRIBUTING.md">参与贡献</a>
</p>

**Office Cursor 是用于 Microsoft Word 和 PowerPoint 的开源 macOS 编辑助手。** 打开后静默驻留菜单栏，自动跟随前台 Word 或 PowerPoint。留在文稿中查看左下角预览，按 Tab 采纳。点击菜单栏图标可查看状态、用量或打开主窗口。

- **Word**：选择正文段落，可以改写文字、在前后插入新段落、调整对齐方式、把正文设为标题，或让模型为这一段搜索配图。预览会显示文字对照、插入位置、标题级别、对齐变化或带来源的图片，按 Tab 采纳后继续预测。继续输入会更新建议，停留 15 秒未采纳会自动换一条。
- **PowerPoint**：在左下角查看当前页的修改建议，按 Tab 或点击采纳。停留 15 秒未采纳会继续寻找建议。需要配图时可自动搜索公开素材。

[观看 Word 段落改写演示](https://genalyu.github.io/office-cursor/#word) · [观看 PowerPoint 连续采纳](https://genalyu.github.io/office-cursor/#demo)

> 当前为 macOS 预览版。需要相应的桌面版 Office 应用和模型连接。下载包内置 Python 和 Pillow。PowerPoint 在未安装 LibreOffice 时使用 macOS 快速查看生成页面预览。应用尚未 Apple 公证；完整兼容性验证仍在进行。顶部图是工作流程示意，实际功能以本文与验证记录为准。

## 看看协作过程

菜单栏用量面板与主窗口的通用设置。用量从本机首次记录建议时开始累计。

<table><tr><td width="29%"><img src="docs/media/source/menu-usage.png" alt="Office Cursor menu bar" /></td><td width="71%"><img src="docs/media/source/workspace-general.png" alt="Office Cursor settings" /></td></tr></table>

[![Word 修改前后的对照预览](docs/media/word-poster.png)](https://genalyu.github.io/office-cursor/#word)

[18 秒项目介绍](https://genalyu.github.io/office-cursor/#promo) · [74 秒演示回放](https://genalyu.github.io/office-cursor/#demo) · [字幕与素材来源](docs/media/README.md)

下面是本次真实模型输出的剪辑回放，包含五轮连续采纳、按明确要求修改文字，以及自主搜索配图。**不是实时录屏；播放时长不代表响应速度。**

[![Office Cursor — real model preview replay](docs/media/demo.gif)](https://genalyu.github.io/office-cursor/#demo)

### 真实界面

左侧是实际搜图建议和来源入口，右侧是采纳后的 PowerPoint。没有上传参考图；原有文字、箭头和编号保留。点击图片可查看原图。

<table><tr><td width="33%"><a href="docs/media/source/native-review.png"><img src="docs/media/source/native-review.png" alt="真实控制窗口：自动搜图后的预览、采纳与素材来源" /></a></td><td width="67%"><a href="docs/media/source/native-accepted.png"><img src="docs/media/source/native-accepted.png" alt="真实 PowerPoint：太阳能电站照片已插入，原有流程图保持可编辑" /></a></td></tr></table>

[24 秒原生界面导览](https://genalyu.github.io/office-cursor/#native)使用这次实测的窗口截图剪辑，**不是连续录屏，也不用于测速**。演示页可直接播放、切换视频或下载 MP4。[截图、版本与素材说明](docs/media/README.md)。

[11 秒 Word 配图演示](https://genalyu.github.io/office-cursor/#word-image)。在 Word 中也可以直接要求配图。左图是采纳前的预览和来源，右图是照片嵌入原文后的 Word 窗口。

<table><tr><td width="33%"><a href="docs/media/source/word-image-preview.jpg"><img src="docs/media/source/word-image-preview.jpg" alt="Word 图片预览与来源" /></a></td><td width="67%"><a href="docs/media/source/word-image-accepted.jpg"><img src="docs/media/source/word-image-accepted.jpg" alt="光伏电站照片已插入标题与正文之间" /></a></td></tr></table>

第 65 版在一份公开文稿中连续采纳五次，留下可编辑的文字、箭头、照片和图注。[下载这份 PPTX 示例](https://github.com/genalyu/office-cursor/raw/refs/heads/main/Examples/Solar-Workflow.pptx)

## 可以一起做什么

| 场景 | Office Cursor 的工作方式 |
| --- | --- |
| 说清怎么改 | 在「本次修改要求」输入具体目标，针对当前页生成一条建议；预览确认后采纳 |
| 完成布局 | 移动、缩放、旋转；纯几何修改采用快速示意预览 |
| 继续编辑 | 支持文本、统一字号／加粗／斜体、部分原生图形和组合图形修改，采纳后继续提出建议 |
| 找到配图 | 模型自行提出关键词，搜索 Commons 公有领域／CC0 素材，预览后插入；上传图片是可选补充 |
| 保持控制 | 采纳、忽略、暂停、重新预测；切换应用时暂停展示，返回后重新核对 |
| 知道进展 | 区分预测、搜素材、生成预览、待采纳、写入等状态，处理阶段显示已用时间 |
| 接着上次做 | 已采纳对象保留本地恢复缓存，支持未保存插入对象后的会话恢复 |

控制窗口提供修改要求输入、当前建议缩略图和采纳／忽略入口；浮动预览固定在 PowerPoint 窗口左下角，采纳按钮位于其上方。等待系统钥匙串授权时窗口保持响应。复杂替换可能只能另存为建议副本。详细支持范围和故障处理见[使用指南](docs/USER-GUIDE.zh-CN.md)。

## 开始使用

如需登录 Mac 后自动驻留菜单栏，可在「通用」中启用「登录 Mac 时启动 Office Cursor」。两个编辑器共用的暂停选择会保留到下次启动。

### 下载预览版

[下载 v0.1.0-preview.72 · Apple Silicon](https://github.com/genalyu/office-cursor/releases/download/v0.1.0-preview.72/office-cursor-macOS-arm64.zip) · [发布说明与校验文件](https://github.com/genalyu/office-cursor/releases/tag/v0.1.0-preview.72)

解压后打开 `Office Cursor.app`。使用 Word 模式需要桌面版 Word；PowerPoint 模式需要桌面版 PowerPoint。两种模式共用应用内的模型连接。在主窗口打开「应用配置 → 环境检查…」查看缺少的依赖，无需再次输入密钥；详见[环境检查指南](docs/USER-GUIDE.zh-CN.md#环境检查)。Intel Mac 当前请从源码构建。此包已通过 CI 测试和打包校验，但尚未 Apple 公证。

### 从源码构建

在 macOS 13+ 上安装 Xcode Command Line Tools（Swift 5.9+）。以下步骤构建 Word 配图和 PowerPoint 编辑所需的 Python 环境。仅使用 Word 的文字与段落格式功能时，克隆仓库后直接运行 `./Scripts/build-app.sh`，再运行 `./Scripts/check-environment.sh word`。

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

[其他版本](https://github.com/genalyu/office-cursor/releases)。核对 release 说明中的提交、架构和依赖。默认的轻量源码构建会优先使用项目 `.venv`，移动应用后需确保常见 Python 安装位置中有 Pillow。

### 第一条建议

使用 Word 时，打开 [Word 示例](Examples/Word-Demo.docx) 的副本，在正文段落内放置光标。Word 会自动出现建议，在左下角核对后按 Tab 采纳。

在公开 DOCX 上已验证连续五次采纳，并核对了保存后的正文。当前版本会跟随前台文稿。[Word 实测记录](docs/OFFICE-CURSOR-QA.md#five-word-acceptances-and-switching-files)

使用 PowerPoint 时按以下步骤操作。

1. 复制并打开 [Tab-Demo.pptx](Examples/Tab-Demo.pptx)，保留原始示例。
2. 在「模型连接…」选择 Codex CLI、OpenAI 或阿里云百炼。API 密钥保存在 macOS 钥匙串；Codex CLI 需先登录。
3. 将 PowerPoint 切到前台，编辑当前页并松开鼠标。
4. 看清预览后按 Tab 或点击「采纳当前建议」。不合适就忽略；暂时不需要就暂停。

每次采纳后自动继续，没有三次或固定次数上限。模型输出未通过格式或图形校验时，先立即纠正一轮；仍失败时，再按 15、30、60 秒间隔重试。网络、限流等临时故障与空建议保留退避，权限与鉴权问题需要修正连接。持续运行会产生后续模型调用。

## 速度：分阶段说明

常见文字修改和新增图形使用简短指令，由应用保留格式或生成原生可编辑图形，减少模型输出量。同机公开测试文稿的实测如下（不含人工审阅和后台等待）：

| 场景 | 模型响应 | 预览渲染 |
| --- | --- | --- |
| 两次文字修改 | 1.793 / 2.106 秒 | 2.621 / 2.636 秒 |
| 三个对齐的编号标签 | 4.608 秒 | 2.404 秒 |
| 采纳后的下一条图形建议 | 6.686 秒 | 1.732 秒 |

同页受控渲染基准中，会话复用临时配置将后续完整预览从 **2.206–2.276 秒降到 1.499–1.517 秒**，像素和 PPTX 内容一致，首轮仍需初始化。纯几何示意预览的一次样本为 0.103 秒。

第 50 版把修改前页面的渲染与模型请求并行准备。一次真实文字修改从提交到预览就绪为 **5.11 秒**，其中模型 1.71 秒、修改后渲染 1.09 秒；采纳和自动续接均通过。固定 2 秒模拟模型的对照基准为 4.23–4.66 秒 → 3.28–3.33 秒，所有预览像素和 PPTX 内容一致。[复现方法与计时定义](docs/PERFORMANCE.md)。

这些是具体样本，不是通用响应时间承诺。复杂图形仍可能需要较长的模型输出；网络素材搜索还会增加一次模型选择调用。三个编号的等价指令为 517 字节，对应完整图形描述 2,626 字节；这不等于所有任务都获得相同比例的提速。

[测量和验证记录](docs/QA-2026-11-28.md) · [完整质量计划](docs/PRODUCT-PLAN.md)

## 数据去向

- **所选模型**：当前页文字、对象属性、最近最多 8 个内容状态；截图默认关闭，启用后发送整页渲染图。
- **素材搜索**：模型生成的关键词发给 Wikimedia Commons，候选图片和来源信息提供给模型。提示词要求避开敏感名称，但不保证自动脱敏。
- **本机**：密钥存钥匙串；已采纳副本缓存最多 12 页、7 天，恢复时核对源文件版本和对象结构，不替你保存原稿。

没有应用分析埋点。[完整安全与数据说明](SECURITY.md)。

## 贡献与维护

欢迎可复现的问题、真实使用反馈和聚焦的改进。请勿在 issue 中上传密钥或私人文稿。

```sh
./Scripts/test-offline.sh
# 可选：使用 LibreOffice 复现渲染性能对比
python3 Scripts/test-fast-preview.py --benchmark
```

[贡献指南](CONTRIBUTING.md) · [问题反馈](https://github.com/genalyu/office-cursor/issues/new/choose) · [路线图](docs/OFFICE-CURSOR-PLAN.md) · [MIT License](LICENSE)
