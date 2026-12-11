# 开发探针

`probe-douyin.swift` 用于捕获抖音页面详情接口，帮助验证结构化清晰度选择。它不是 App 的一部分，也不会打包进 DMG。

```bash
swiftc -O scripts/dev/probe-douyin.swift \
  -framework AppKit -framework WebKit \
  -o /tmp/douyin-probe

DOUYIN_URL='https://www.douyin.com/video/...' \
DOUYIN_OUT='/tmp/probe.json' \
/tmp/douyin-probe
```

探针会读取 App 已导出的 `login-cookies.txt`，只在本机运行。不要把捕获的 JSON 上传到公开仓库。
