# Downlink

一个只做 macOS 的视频下载器 MVP。当前版本用原生 SwiftUI + AppKit 做界面，用系统安装的 `yt-dlp` 做站点解析和下载，用 `ffmpeg` 做 MP4 合并与 MP3 提取。

> 暂定名 `Downlink`，不是 Downie 的复制品。请只下载你拥有版权或已获得授权的内容；本项目不实现 DRM、付费墙或地域限制绕过。

## 当前功能

- 粘贴或拖拽视频链接
- 用 `yt-dlp` 解析标题、作者、时长、封面、可用清晰度
- 最佳画质 / 4K / 1080P / 720P / 480P / 仅音频 MP3
- 下载队列、并发数设置、进度、暂停/继续、取消
- 完成/失败状态、在 Finder 中定位、下载历史持久化
- 自定义下载目录
- `downlink://` URL Scheme 与 Chrome/Edge/Brave 扩展
- 本地 `.app` 打包脚本

## 环境要求

- macOS 13+
- Swift 6 Command Line Tools（完整 Xcode 更好）
- `yt-dlp` 和 `ffmpeg`

```bash
brew install yt-dlp ffmpeg
```

## 运行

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

生成包含源码、测试、扩展和已签名 `.app` 的交付 zip：

```bash
chmod +x scripts/package.sh
OUTPUT_DIR=outputs ./scripts/package.sh
```

## CLI 核心验证

先不用 UI，验证解析和下载链路：

```bash
swift run downlink-cli resolve "https://example.com/video"
swift run downlink-cli download "https://example.com/video" best ~/Downloads
```

`quality` 可选：`best`、`p2160`、`p1080`、`p720`、`p480`、`audioMP3`。

不依赖外部站点、自动生成本地测试视频的冒烟测试：

```bash
./scripts/smoke-test.sh
```

属性测试覆盖 Deep Link 编码与校验、32 条有界串行队列、同步/异步排空、进度边界、清晰度列表、元数据缓存、浏览器菜单动作和 popup 初始化（10 组 Swift + 5 个 Node 测试）：

```bash
./scripts/test-properties.sh
```

## 工程结构

```text
Sources/
  DownlinkCore/      # 与 UI 无关的解析、下载、模型
  Downlink/          # SwiftUI + AppKit 应用
  DownlinkCLI/       # 命令行验证工具
scripts/
  build-app.sh       # 打成本地 .app
  package.sh         # 生成交付 zip
  smoke-test.sh      # 本地视频端到端验证
```

核心边界：

```text
URL → Extractor → MediaInfo → DownloadRequest → yt-dlp/ffmpeg → 文件
```

当前 `YtDlpService` 直接调用系统 `yt-dlp`，并通过 `--progress-template` 解析进度。正式版建议把“解析”和“下载”进一步拆开，增加原生直链/HLS 下载器，并把站点规则更新与 App 更新解耦。

## 已知限制

- 开发版依赖用户自己安装 `yt-dlp` 和 `ffmpeg`，没有打包依赖。
- Safari 目前使用 bookmarklet，尚无原生 Safari Web Extension。
- 没有字幕下载、批量下载、Cookie/登录支持。
- 暂停/继续通过终止并重启 `yt-dlp` 实现，依赖 `.part` 文件续传。
- 没有 DRM、付费墙、地区限制绕过能力。
- 目前是本地 ad-hoc 签名，不是 Developer ID 签名/公证版本。

## 性能与不变量

短时间内重复解析同一链接会复用 30 秒内的元数据；来自浏览器的请求按 32 条上限串行处理。首次解析仍需启动 `yt-dlp` 并访问站点。性能基线和当前不变量、已发现反例见 `docs/INVARIANTS.md`。

## 商业化前必须处理

1. `yt-dlp` 官方 macOS 二进制是 GPLv3+，闭源商业 App 不要直接捆绑；需审计许可证或改成独立 helper/自研解析。
2. `ffmpeg` 的 LGPL/GPL 构建选项、H.264/AAC 专利许可需要单独确认。
3. 官网直发、Developer ID 签名、notarization、Sparkle 2 自动更新、崩溃上报和授权系统。
4. EULA、隐私政策、侵权投诉渠道；不要用“全网视频下载”等高风险宣传。
