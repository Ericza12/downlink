# Safari 临时方案

Safari Web Extension 需要 Xcode 生成并签名承载 App 和 `.appex`，当前工程只有 Command Line Tools。

## 书签脚本

1. 打开 Safari 的「显示」→「显示书签栏」。
2. 新建一个书签，名称写「用 Downlink 下载」。
3. 地址粘贴 `../safari/bookmarklet.txt` 中的完整内容。
4. 在视频页面点击该书签，Safari 会把当前页面交给 Downlink。

Safari 有时会在粘贴书签地址时移除 `javascript:` 前缀，可手动输入前缀后再保存。

## 正式 Safari 扩展

安装 Xcode 后，在项目根目录运行：

```bash
xcrun safari-web-extension-converter BrowserExtension/chrome \
  --project-location BrowserExtension/safari-project
```

生成 Xcode 工程后，使用自己的 Apple Developer Team 签名，并在 Safari 的扩展设置中启用。Chrome 与 Safari 的 `chrome.*` API 兼容性可能有差异，正式版建议把扩展 API 调用改成 `browser.*` Promise 写法或加一层 polyfill。
