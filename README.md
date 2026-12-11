# Downlink

Downlink 是一个 **macOS 13+、原生 SwiftUI + AppKit** 的视频下载器公开测试版（Beta）。它把 `yt-dlp` 的站点解析能力包装成更接近普通 Mac App 的体验：粘贴或拖拽链接、解析视频信息、选择清晰度、排队下载、暂停/继续、历史记录和浏览器扩展。

> 当前是 Beta，不是 1.0 正式版。普通用户仍需自行安装 `yt-dlp` 与 `ffmpeg`；公开分发前还需要 Developer ID 签名、Hardened Runtime、公证和依赖许可证处理。请只下载你拥有版权或已获得授权的内容；本项目不实现 DRM、付费墙或地域限制绕过。

## 当前功能

- 粘贴、拖拽、剪贴板解析视频链接
- `yt-dlp` 解析标题、作者、时长、封面、站点和可用清晰度
- 最佳画质 / 4K / 1080P / 720P / 480P / 仅音频 MP3 / 仅音频 M4A
- 下载队列、并发数设置、进度、速度、剩余时间、暂停/继续/取消
- 完成/失败系统通知、在 Finder 中定位、历史持久化
- 自定义下载目录
- 可选同时下载字幕并转 SRT
- 可选从 Safari/Chrome/Edge/Brave/Firefox 读取登录 cookies
- `downlink://` URL Scheme，以及 Chrome/Edge/Brave/Arc 扩展的 popup、页面/链接/媒体右键菜单
- Safari 临时使用 bookmarklet
- Universal `.app`（Apple Silicon + Intel）打包脚本

## 环境要求

- macOS 13+
- Swift 6 Command Line Tools（完整 Xcode 更好，用于 universal 构建）
- `yt-dlp` 和 `ffmpeg`

```bash
brew install yt-dlp ffmpeg
```

App 首次启动会检测这两个工具；缺少时会显示安装引导，安装完成后点“重新检测”即可继续排队任务。

## 安装与运行

开发时直接运行：

```bash
swift run Downlink
```

打包成本地 `.app`：

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
open build/Downlink.app
```

默认产出 universal 二进制（arm64 + x86_64）。只构建当前架构：

```bash
UNIVERSAL=0 ./scripts/build-app.sh
```

生成面向用户的 DMG 安装盘和独立源码包：

```bash
chmod +x scripts/package.sh
OUTPUT_DIR=outputs ./scripts/package.sh
```

产物为 `Downlink-0.2.0-Beta.dmg`、`Downlink-0.2.0-Beta-source.zip` 和
`SHA256SUMS.txt`。DMG 内包含 App、Applications 快捷方式、安装说明、浏览器
扩展和发布文档；源码包包含完整源码、测试、扩展与构建脚本。

## 浏览器扩展

1. 先打开一次 `Downlink.app`，确保 macOS 已注册 `downlink://`。
2. 打开 `chrome://extensions`，开启开发者模式。
3. 选择“加载已解压的扩展程序”，指向 `BrowserExtension/chrome`。
4. 在视频页面点击工具栏图标，或在页面/链接/媒体上右键。

扩展只把当前页面、链接或媒体地址通过 `downlink://` 发给本机 App，不经过服务器。首次调用时浏览器可能询问是否打开 Downlink，允许即可。

Safari 目前使用 `BrowserExtension/safari/bookmarklet.txt`；原生 Safari Web Extension 需要完整 Xcode 生成并签名 `.appex`。

## CLI 验证

```bash
swift run downlink-cli resolve "https://example.com/video"
swift run downlink-cli download "https://example.com/video" best ~/Downloads
```

`quality` 可选：`best`、`p2160`、`p1080`、`p720`、`p480`、`audioMP3`、`audioM4A`。

本地端到端冒烟测试（不需要外部站点）：

```bash
./scripts/smoke-test.sh
```

属性/边界测试覆盖 Deep Link 编码与校验、32 条有界串行队列、同步/异步排空、进度边界、清晰度列表、元数据缓存、浏览器菜单动作和 popup 初始化：

```bash
./scripts/test-properties.sh
```

## 发布状态

已完成：

- 原生 macOS UI、队列、历史、MP4/MP3/M4A、字幕、cookies、浏览器扩展
- Universal arm64 + x86_64 构建
- Developer ID 签名和 notarization 脚本模板
- 首次启动依赖检测、安装命令引导、重新检测、诊断信息复制
- 本地下载、URL Scheme、扩展共享逻辑和 Core 属性测试

公开发布前仍必须完成：

- 用真实 `BUNDLE_ID` + Developer ID Application 证书签名，开启 Hardened Runtime 并公证、staple
- 解决普通用户的依赖安装：捆绑 `yt-dlp`/`ffmpeg` 并处理 GPLv3+/LGPL 合规，或提供受控安装器
- 在干净的、没有 Homebrew/yt-dlp/ffmpeg 的 Mac 上做首次启动回归
- 主流站点回归矩阵（YouTube/Bilibili/Vimeo/X 等）
- 自动更新、崩溃上报、EULA、隐私政策和侵权投诉渠道

详见 `docs/RELEASE.md`、`docs/PRIVACY.md`、`docs/THIRD_PARTY.md`。

## 工程结构

```text
Sources/
  DownlinkCore/      # 与 UI 无关的解析、下载、模型
  Downlink/          # SwiftUI + AppKit 应用
  DownlinkCLI/       # 命令行验证工具
Tests/               # Core 属性/边界测试
BrowserExtension/    # Chrome MV3 扩展与 Safari bookmarklet
scripts/
  build-app.sh       # 打成本地 .app（默认 universal）
  package.sh         # 生成交付 zip
  smoke-test.sh      # 本地视频端到端验证
  test-properties.sh # Swift + Node 属性测试
  notarize.sh        # Developer ID 签名/公证模板
  release-check.sh   # 签名、架构、Gatekeeper、工具链检查
```

核心边界：

```text
URL → Extractor → MediaInfo → DownloadRequest → yt-dlp/ffmpeg → 文件
```

## 已知限制

- Beta 依赖用户自己安装 `yt-dlp` 和 `ffmpeg`，没有打包依赖。
- Safari 目前使用 bookmarklet，尚无原生 Safari Web Extension。
- 没有批量/播放列表、UGE 内置浏览器、iCloud 历史、菜单栏模式、后处理脚本或自动更新。
- 暂停/继续通过终止并重启 `yt-dlp` 实现，依赖 `.part` 文件续传。
- 读取浏览器 cookies 可能需要 macOS 权限；仅在需要登录的站点启用。
- 没有 DRM、付费墙、地区限制绕过能力。
- 当前本地构建是 ad-hoc 签名；`spctl` 会拒绝，公开下载必须走 Developer ID + notarization。

## 性能与不变量

短时间内重复解析同一链接会复用 30 秒内的元数据；来自浏览器的请求按 32 条上限串行处理。首次解析仍需启动 `yt-dlp` 并访问站点。性能基线和当前不变量、已发现反例见 `docs/INVARIANTS.md`。
