# 参与贡献

Downlink 是 macOS 13+ 的独立开源项目。提交代码前请先确认改动符合以下边界：

- 只支持 macOS，不引入跨平台 UI 或服务端组件。
- 不实现哔哩哔哩专用逻辑。
- 内置登录浏览器必须使用 App 自己的 WebKit 数据区，不读取、不共享 Safari/Chrome cookies。
- 不实现 DRM、付费墙、地区限制或强制人机验证绕过。
- 不复制 Downie 或其他闭源产品的代码、图标、文案或品牌资源。

## 开发环境

```bash
brew install yt-dlp ffmpeg
swift --version
```

## 本地验证

```bash
swift build -c release
./scripts/test-properties.sh
./scripts/smoke-test.sh
UNIVERSAL=0 ./scripts/build-app.sh
codesign --verify --deep --strict build/Downlink.app
```

涉及浏览器扩展时还要运行：

```bash
node --test BrowserExtension/chrome/tests/deep-link.test.cjs
```

## 提交要求

- 保持改动聚焦，不顺手重构无关模块。
- 新增状态边界时，优先在 `Tests/InvariantPropertyTests.swift` 补属性/反例测试。
- 新增站点兜底逻辑时，说明它依赖的页面接口、登录态和失效条件。
- 更新用户可见行为时同步更新 `README.md`、`docs/RELEASE.md` 和 `CHANGELOG.md`。
- 不提交 `build/`、`.build*/`、下载产物、cookies、测试视频或个人下载历史。

## 许可证

提交即表示你同意以本仓库的 MIT 许可证发布你的贡献。
