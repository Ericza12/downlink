# Changelog

## 0.4.0 (8) - 2026-12-11

### 新增

- Chrome MV3 扩展 popup、页面/链接/媒体右键菜单，可直接解析或下载。
- `downlink://resolve` 与 `downlink://download` URL Scheme，支持清晰度参数。
- Safari bookmarklet 备用方案。
- 内置独立网站登录浏览器，默认打开百度首页，不与 Safari/Chrome 共享登录状态。
- 抖音详情接口结构化清晰度提取，可选择 720p、1080p、1440p、2160p 等完整档位。
- MP3 与 M4A 仅音频下载，以及分离音视频流的 ffmpeg 合并。

### 修复

- 抖音下载固定落到网页播放器 576p 流的问题。
- 分享文案、转义链接和带标题/口令文本无法识别的问题。
- 音视频分离时长视频下载缺少音频的问题。
- 多次启动产生重复主窗口的问题。
- 深链队列、进度边界、cookies 文件权限等若干边界问题。

### 已知限制

- 公开构建使用 ad-hoc 签名，未公证，需要 Gatekeeper 绕过步骤。
- 依赖用户自行安装 `yt-dlp` 与 `ffmpeg`。
- Safari 仍使用 bookmarklet，原生 Web Extension 需要完整 Xcode 构建。
- 不实现 DRM、付费墙或地区限制绕过。
