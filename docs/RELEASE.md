# Downlink 发布说明

## 当前状态

`0.2.0` 是 **公开测试版（Beta）**，面向愿意安装 Homebrew 工具的 Mac 用户。它具备完整的本地下载闭环，但不是可以直接大规模公开分发的 1.0：

- 依赖用户自行安装 `yt-dlp` 与 `ffmpeg`
- 本地构建是 ad-hoc 签名，`spctl` 会拒绝
- Bundle ID 仍是占位值 `com.example.downlink`
- Safari 仍是 bookmarklet，不是原生 Web Extension

因此当前可交付的是“技术型 Beta 试用包”，不是面向普通消费者的正式发行版。若接收者不愿意打开 Terminal 安装依赖，或系统策略禁止绕过 Gatekeeper，这个包不应作为其唯一下载工具。

## 当前交付物

- `Downlink-0.2.0-Beta.dmg`：App、Applications 快捷方式、安装说明、浏览器扩展和发布文档
- `Downlink-0.2.0-Beta-source.zip`：源码、测试、扩展、脚本和文档
- `SHA256SUMS.txt`：上面两个文件的校验和

DMG 中的 App 是 universal（arm64 + x86_64）、ad-hoc 签名，未公证。分发时必须同时提供校验和和安装说明，避免接收者误以为这是可被 Gatekeeper 直接接受的正式版本。

## 发布前 P0

1. **真实身份**：设置自己的反向域名 `BUNDLE_ID`，不要使用 `com.example.*`。
2. **Developer ID**：使用 Developer ID Application 证书签名，开启 Hardened Runtime。
3. **公证**：提交 Apple notarization，成功后 `stapler staple`，并用 `spctl` 验证。
4. **干净机器**：在没有 Homebrew、`yt-dlp`、`ffmpeg` 的 Mac 上跑首次启动、安装引导、下载、失败恢复。
5. **依赖合规**：若捆绑 `yt-dlp`/`ffmpeg`，处理 GPLv3+/LGPL、源代码提供、许可证与专利问题。
6. **法务材料**：EULA、隐私政策、侵权投诉渠道；不要使用“全网视频下载”等高风险宣传。
7. **更新机制**：至少提供手动更新入口；正式版建议 Sparkle 2 或等价方案。

## 构建

```bash
chmod +x scripts/build-app.sh scripts/package.sh scripts/notarize.sh scripts/release-check.sh

# 本地 Beta（universal，ad-hoc 签名）
./scripts/build-app.sh

# 指定真实 Bundle ID
BUNDLE_ID=com.yourcompany.downlink ./scripts/build-app.sh

# 只构建当前架构
UNIVERSAL=0 ./scripts/build-app.sh
```

## 签名与公证

需要 Apple Developer Program 账号和 Developer ID Application 证书：

```bash
export DEVELOPER_ID_APPLICATION="Developer ID Application: Your Name (TEAMID)"
export BUNDLE_ID="com.yourcompany.downlink"
export APPLE_ID="you@example.com"
export APP_SPECIFIC_PASSWORD="xxxx-xxxx-xxxx-xxxx"
export TEAM_ID="TEAMID"

./scripts/notarize.sh
./scripts/release-check.sh
```

`scripts/notarize.sh` 会构建 universal App、压缩、提交 `notarytool`、staple 并运行 `spctl`。脚本不包含任何证书或密码。

## Beta 测试者安装

未公证的本地 Beta 在其他 Mac 上会被 Gatekeeper 拦截。测试者可以在确认来源可信后执行：

```bash
xattr -dr com.apple.quarantine /Applications/Downlink.app
open /Applications/Downlink.app
```

这不是正式分发方案；公开下载必须完成签名和公证。

## 依赖

当前 App 不捆绑二进制。首次启动会检测：

```bash
brew install yt-dlp ffmpeg
```

没有 Homebrew 的用户需要先安装 Homebrew。App 内的“环境”面板提供复制命令、打开 Terminal 和重新检测。

## 回归矩阵

发布前至少覆盖：

- 首次启动：无工具、只有 yt-dlp、只有 ffmpeg、两者齐全
- 本地 HTTP MP4：解析、MP4 下载、MP3、M4A、字幕
- YouTube / Bilibili / Vimeo / X：解析、最佳画质、1080P、仅音频
- 队列：并发 1/2/4、暂停/继续、取消、失败重试、重启恢复
- 浏览器扩展：popup 解析、popup 直下、页面/链接/媒体右键、`blob:` 回退
- 登录站点：关闭 cookies / 开启 Safari cookies / 权限拒绝
- 关闭窗口、Dock 重开、退出 App 时子进程清理
- 下载目录无权限、磁盘空间不足、网络断开、URL 失效

## 已知限制

- 没有批量/播放列表、UGE 内置浏览器、iCloud 历史、菜单栏模式、后处理脚本、自动更新
- 字幕依赖站点提供或自动字幕；并非所有视频都有
- cookies 读取受浏览器加密、系统权限和站点策略影响
- 站点解析和下载可用性由 `yt-dlp` 与外部站点决定
