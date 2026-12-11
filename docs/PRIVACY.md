# Downlink 隐私说明（Beta）

Downlink 不上传下载历史，不包含账号系统、分析 SDK 或云端中转服务。

## 本机数据

- 下载历史保存在 `~/Library/Application Support/Downlink/jobs.json`（权限 `0600`）
- 设置保存在 macOS `UserDefaults`（Bundle ID 对应域）
- 下载文件保存在用户选择的下载目录
- 通知由 macOS 本地通知中心处理

## 网络访问

- 用户触发解析或下载时，App 启动本机 `yt-dlp`，由它访问目标站点
- 页面标题、缩略图、格式和下载内容由目标站点返回
- 缩略图由 SwiftUI `AsyncImage` 从站点提供的 URL 加载
- 浏览器扩展不经过服务器，只通过 `downlink://` 把 URL 交给本机 App

## 浏览器 cookies

默认不使用 cookies。用户在设置中选择 Safari/Chrome/Edge/Brave/Firefox 后，`yt-dlp` 会尝试读取该浏览器的本地登录信息，用于访问需要登录的站点。该读取在本机完成，可能触发 macOS 权限提示；关闭该选项后不再传递 cookies。

## 内置登录浏览器

用户主动打开“网站登录”窗口并登录站点时，Downlink 使用 App 自己的 WebKit 数据区保存 cookies、本地存储和缓存，不读取、也不修改 Safari/Chrome 的登录状态。为了让 `yt-dlp` 使用登录态，Downlink 会把 cookies 导出到：

```text
~/Library/Application Support/Downlink/login-cookies.txt
```

该文件权限为 `0600`，只包含本机 cookies，不包含密码；它是登录凭据，请勿分享。用户可以在 App 的“网站数据”面板按站点移除数据，或清除全部内置浏览器数据。内置登录只导出 HTTP cookies，依赖 localStorage、IndexedDB、动态签名或设备指纹的站点不保证能复用登录态。

当 `yt-dlp` 被站点验证拦截时，Downlink 会在同一个内置 WebKit 数据区中打开页面，读取播放器已加载的临时媒体直链。该直链只用于本机下载；下载历史 `jobs.json` 可能包含标题、页面 URL 和短时有效的媒体直链，文件权限为 `0600`。Downlink 不会把 cookies、直链或页面内容上传到服务器，也不会写入诊断报告。

## 诊断信息

“复制诊断信息”只在用户主动点击时生成本机报告（版本、系统、架构、工具路径和版本、下载目录、任务数量），不会自动发送。用户自行决定是否粘贴给开发者。

## 第三方

`yt-dlp` 和 `ffmpeg` 是独立第三方程序，其网络行为和数据处理受各自实现与目标站点条款约束。参见 `THIRD_PARTY.md`。

## 删除数据

退出 App 后可删除：

```bash
rm ~/Library/Application\ Support/Downlink/jobs.json
```

也可以在 App 内逐条移除历史。删除下载文件需要用户在 Finder 中自行操作。
