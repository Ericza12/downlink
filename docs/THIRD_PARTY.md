# 第三方组件与许可证

Downlink 当前 **不捆绑** `yt-dlp` 或 `ffmpeg`，而是调用用户通过 Homebrew 或其他方式安装的本机可执行文件。

## yt-dlp

- 项目：https://github.com/yt-dlp/yt-dlp
- 许可证：Unlicense 之外的部分包含 GPLv3+ 等第三方代码；官方说明以仓库 README/License 为准
- 当前分发方式：不随 App 打包，由用户自行安装
- 若未来捆绑：必须提供对应源代码、许可证文本和 GPL 义务所需的材料，并重新评估闭源商业分发

## ffmpeg

- 项目：https://ffmpeg.org/
- 许可证：LGPL 2.1+，启用某些可选组件时可能变为 GPL
- 当前分发方式：不随 App 打包，由用户自行安装
- 若未来捆绑：必须确认构建选项、动态/静态链接义务、源代码提供方式，以及 H.264/AAC 相关专利许可

## Apple 框架

SwiftUI、AppKit、UserNotifications 等来自 macOS SDK，按 Apple 平台条款使用。

## 本仓库

当前仓库没有附项目自身 LICENSE 文件。公开分发前需要明确选择许可证；在此之前，不要把它当作可自由再分发的开源项目。
