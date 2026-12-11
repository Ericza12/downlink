# Downlink Browser Extension

浏览器扩展只做一件事：把当前页面、链接或媒体地址通过 `downlink://` URL Scheme 发给 macOS 版 Downlink。不经过服务器，不上传浏览记录。

## Chrome / Edge / Brave / Arc

1. 先打开一次 `Downlink.app`，确保 macOS 已注册 `downlink://`。
2. 打开 `chrome://extensions`，开启「开发者模式」。
3. 点击「加载已解压的扩展程序」，选择 `BrowserExtension/chrome`。
4. 打开一个视频页面，点击工具栏的 Downlink 图标：
   - 「解析此页面」：App 中显示视频信息和清晰度选择。
   - 「按所选画质直接下载」：App 用指定清晰度解析并直接加入队列。
5. 也可以在页面、链接或视频上右键，使用 Downlink 右键菜单；媒体菜单分为“解析此页面”和“下载此媒体”。

首次调用时，Chrome 可能弹出「是否打开 Downlink」的系统确认，允许即可。

扩展属性测试（需要 Node.js）：

```bash
node --test BrowserExtension/chrome/tests/deep-link.test.cjs
```

## Deep Link 协议

```text
downlink://resolve?url=<percent-encoded-url>
downlink://download?url=<percent-encoded-url>&quality=best
```

`quality` 可选：`best`、`p2160`、`p1080`、`p720`、`p480`、`audioMP3`、`audioM4A`。

## Safari

当前机器没有完整 Xcode，无法构建 Safari Web Extension 的 `.appex` 容器。两条临时路径：

1. 使用 `BrowserExtension/safari/bookmarklet.txt` 创建 Safari 书签。
2. 安装 Xcode 后，在项目根目录运行：

```bash
xcrun safari-web-extension-converter BrowserExtension/chrome \
  --project-location BrowserExtension/safari-project
```

然后用 Xcode 打开生成的项目，完成签名并在 Safari 设置中启用扩展。

## 分发限制

- Chrome 网上应用店对视频下载类扩展审核很严格，可能需要官网分发或企业内部分发。
- 请不要把扩展改成批量抓取、去水印或破解付费内容的工具。
