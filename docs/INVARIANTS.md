# 性能基线与不变量

本文覆盖 Downlink 自有代码中的关键边界，不把 `yt-dlp`、站点网络、macOS Launch Services 或浏览器实现视为已形式化验证的部分。

## 性能基线

在 Apple M4、macOS 15.7.9 上测量：

- Release App 首次启动至主窗口可见：约 906ms；随后两次：约 274ms、234ms。
- 本地 HTTP 视频 metadata 解析：首次约 1.03s，随后约 0.38–0.41s。
- 本地 MP4/MP3/M4A 冒烟链路：约 8s 量级，包含测试视频生成、CLI 启动、下载及音频转码。
- 本地 metadata 热解析时间主要消耗在启动 `yt-dlp` Python 子进程；缓存只能让 30 秒内同一 URL 的重复解析跳过该进程。首次网络解析和 App 启动没有 100 倍优化空间。

## 可验证不变量

| 不变量 | 依据 / 反例 | 自动检查 |
| --- | --- | --- |
| 外部 Deep Link 只接受 `downlink://resolve` 或 `downlink://download`，目标必须是带非空 host 的 HTTP(S) URL | `DeepLinkRequest` 构造时校验 scheme、action、host；旧校验曾接受 `https://` | Swift 生成 URL/拒绝输入属性组；Chrome URL 属性组 |
| 主输入框可以从整段分享文案中提取第一个合法 HTTP(S) URL；支持 `https\://`、JSON 转义、全角冒号、裸域名和尾部标点 | `URLTextExtractor` 先规范化转义，再匹配显式 URL，最后才匹配裸域名；裸域名排除邮箱、share code 和非 HTTP scheme | 16 组 Swift 测试中的分享文案组，包含用户原样文本与 128 组生成文本 |
| URL、quality、download 参数单值；quality 必须属于已知枚举 | 重复或未知值现在明确拒绝，不静默改用默认画质 | Swift Deep Link 拒绝输入组 |
| Deep Link 请求按 FIFO 串行；解析忙时队首不移动 | 队列用单调递增 head 读取，只有空闲时弹出；AppModel 完成当前解析后继续消费 | 512 条生成请求、忙状态与 FIFO 属性组 |
| Deep Link 队列最多保留 32 条；`download` 与 `resolve` 共享同一上限 | 入队统一走 `appendIfRoom`，直接下载不能绕过容量检查 | 容量 1/2/32/64 下交替生成 resolve/download 请求 |
| 同步缓存命中后必须继续排空队列；遇到异步解析才暂停，完成后继续 | `drainDeepLinks` 以 `isResolving` 为循环条件，异步开始时退出、完成回调再次进入 | 8 条生成请求，在第 3 条模拟异步后校验剩余 5 条 |
| 同一 URL 的缓存元数据只在 TTL 内可用 | 当前 App 使用 30 秒单项缓存，URL 必须完全匹配 | 缓存年龄、URL 不匹配、时钟回拨属性组 |
| 持久化任务 ID 唯一且保持首次顺序 | 加载 `jobs.json` 时稳定去重，损坏或手改数据不再让同 ID 操作歧义 | 生成重复 ID 集合属性组 |
| 下载进度分数始终是有限数且落在 `[0, 1]` | 构造时把非有限值归零、其他值夹到边界 | 正负极值、NaN、无穷值属性组 |
| 可用清晰度只包含正数、无重复并按降序排列 | 实现依次过滤、集合去重、降序排序 | 256 组、每组 64 个生成高度 |
| 展示时长转成 `Int` 前必须有限、正数且可表示 | 旧代码会在 `Double.greatestFiniteMagnitude` 上发生转换陷阱 | 极大时长反例回归 |
| Popup 初始化不得抛异常；非 HTTP(S) 页面必须禁用解析、下载和复制 | `popup.js` 曾引用未定义的 `action`，初始化抛 `ReferenceError` 后按钮保持可用 | Node `vm` 启动 popup，覆盖 `chrome://` 与 HTTPS 页面 |
| 工具链状态分别反映 yt-dlp 与 ffmpeg 是否存在，不能把“缺 yt-dlp”误报成“两个都缺” | `ToolStatus` 保存两个独立可选路径；`toolchainReady` 要求两者齐全 | 设置页/引导页读取同一状态；下载 smoke 覆盖实际路径 |
| 重启后加载的 queued 任务只在工具链齐全时自动启动；启动失败必须继续排下一个 | `refreshTools()` 在 ready 时 `pump()`；`start` 的 catch 延后再次 `pump()` | 本地 queued jobs.json 集成回归；失败任务续排待补自动测试 |
| 退出 App 必须取消所有活跃 yt-dlp 进程 | `YtDlpService` 注册活跃 handle；`applicationWillTerminate` 调 `cancelAll()` | 代码审计；退出清理建议加入发布前手工回归 |
| 浏览器 `download` 深链必须尊重“允许浏览器直接下载”开关 | 关闭后只解析，不自动入队 | Deep Link/设置共享状态；建议加入 UI 集成测试 |
| MP3 与 M4A 都必须是仅音频格式，且 M4A 输出 `.m4a` | `isAudioOnly` 对两者为真；下载器按 quality 选择 `mp3`/`m4a` | Swift 生成 Deep Link 覆盖全部 quality；CLI/smoke 可扩展 M4A |
| 切换 cookies 来源必须清空 metadata 缓存 | 不同 cookies 可能看到不同标题/格式；`cookieSource.didSet` 重置 `MediaInfoCache` | 代码审计；待补缓存 key 属性测试 |
| 内置登录导出的 cookies 必须采用 Netscape 格式、去掉过期项、去重，并且文件权限为 `0600` | `NetscapeCookieWriter` 校验控制字符、domain/path/name、过期时间和 session expiry=0；`LoginSessionStore` 负责私有目录 | Swift cookie 序列化/权限属性组 |
| 页面直链兜底必须保留页面 URL 作为任务来源，直链只作为下载目标；直链来源必须带 Referer 和 UA，并能 Codable 持久化 | `MediaInfo.directMedia` 与 `DownloadJob.directMedia` 分离于 `webpageURL`；`YtDlpService` 只在下载参数中替换目标 URL | Swift direct media request 属性组 |
| 页面把音视频拆成独立流时，必须同时保存音频直链；视频下载用 ffmpeg 合并 `0:v:0 + 1:a:0`，MP3/M4A 优先使用音频流 | `DirectMediaSource.audioURL` 可 Codable 持久化；`downloadDirectStreams` 用同一组 Referer/UA 打开视频和音频输入；旧 jobs.json 缺字段时按 nil 解码 | 26:53 抖音长视频 MP4 输出 h264+aac；MP3 输出仅音频；旧 directMedia JSON 兼容组 |
| 抖音页面兜底不得只看 `<video>`/当前播放 URL，必须从详情接口的清晰度列表中按分辨率和码率选择最高档 | `BrowserMediaResolver` 在 document-start 包装 fetch/XHR 捕获 `/aweme/v1/web/aweme/detail/`，提取 `video.bit_rate` 与 `bit_rate_audio`；当前网页播放器常见为 576p，接口可返回 720p/1080p/1440p/2160p | 4K 源视频深链实测输出 3840×2160 HEVC + AAC；`StructuredMediaSelector` 覆盖混合高度、同高度码率、muxed 优先和独立音轨属性组 |
| 页面直链提取必须主动轮询，不能只依赖 `didFinish`；加载开始、`didCommit` 与 `didFinish` 都会调度提取，截止时间为 30 秒 | `BrowserMediaResolver.start` 在 `load` 后立即排第一次提取；重试间隔 1.5 秒；`timeoutTask` 独立兜底 | 抖音端到端连续三次实际下载；超时路径代码审计 |
| 页面标题缺失时允许最多约 7 秒的元数据宽限，并从 `h1` / Open Graph 标题补全；宽限结束仍无标题才使用兜底名 | `BrowserMediaResolver` 在直链已找到但标题为空时暂存结果并继续轮询，`attempt >= 4` 或超过 7 秒后收尾 | 抖音标题从“未命名视频”回归为 `#杨超越 小小水手带你去远航` |
| HTML 兜底脚本不得因页面内容变化抛异常 | JS 在 `evaluateJavaScript` 错误时重试；页面标题、媒体候选和 body 文本均使用防御式取值 | 抖音页面含大量 HTML/JSON 时连续提取成功 |
| 解析用隐藏 WebView 不得播放声音，也不得打开外部 URL Scheme | 注入 document-start 静音脚本，并在导航策略中只允许 HTTP(S)/about/data/blob | 代码审计；抖音下载前后未出现外部协议弹窗 |
| 登录浏览器不得自动启动外部 App | `LoginBrowserModel` 对外部 scheme 直接取消，不再调用 `NSWorkspace.open`；target=_blank 只接受 HTTP(S) | 代码审计 |
| App 必须保持单主窗口；多次启动或 Dock 重开不得堆叠同名窗口 | `WindowGroup` 关闭 New Window 命令；启动和重开时保留一个 `title == "Downlink"` 的主窗口并关闭其余窗口 | `agent-desktop` 连续 3 次强制退出/启动均为 1 个窗口；连续 `open -a` 不新增窗口 |
| 字幕只在 ffmpeg 可用时启用，并转换为 SRT | `enqueueDownload` 传 `downloadSubtitles && hasFFmpeg`；下载器只在 ffmpeg 存在时加字幕参数 | 代码审计；需补充带字幕站点回归 |
| 损坏的 jobs.json 不得静默丢失 | 解码失败时移动到 `jobs.corrupt-<timestamp>.json`，返回空历史并提示 | 代码审计；建议加入 JobStore 故障注入测试 |
| 下载并发数在 1–4 之间；启动任务先同步标成 downloading | `maxConcurrent` 初始化/变更时夹值；主线程 `pump()` 在启动下一个任务前检查活动数 | 当前依赖 @MainActor 串行调度；未做独立状态机模型检查 |

纯计算性质由 16 组确定种子的生成/穷举测试覆盖。FIFO 的证明依据是：每次追加只写入尾部，每次成功弹出只增加 head，且不会重排 `head..<count` 中的元素；忙状态下返回前置条件失败，不改动 head。并发上限的推理依赖 AppModel 的所有状态变更都在 MainActor 上执行。

## 已修复反例

- `https://` 曾被非空性不足的检查接受；现在拒绝空 host。
- `Double.greatestFiniteMagnitude` 曾在时长格式化时转 `Int` 发生陷阱；现在返回空时长。
- NaN/无穷/越界进度曾可显示为非数字或超出 0–100%；现在统一归一化。
- 媒体右键菜单标为“下载”却只发送解析动作；现在可下载 HTTP(S) 媒体，`blob:` 则退回解析页面。
- 解析进行中收到的后续 Deep Link 曾因 `isResolving` 直接丢弃；现在进入有界 FIFO 队列。
- 未知清晰度曾静默回退默认值；现在作为无效 Deep Link 显示错误。
- `download` 深链曾绕过 32 条队列上限；现在所有动作统一限额，并有容量属性组。
- 缓存命中路径曾不继续消费队列，后续请求会停住；现在同步命中循环排空，异步解析完成后恢复。
- Popup 初始化曾引用未定义的 `action`，导致异常被吞后按钮状态错误；现在由 VM 启动测试覆盖。
- 内置登录 cookies 曾只存在于 WebKit 数据区，无法被 `yt-dlp` 读取；现在导出为私有 Netscape cookie jar，并保留普通浏览器 cookies 作为备用。
- 隐藏的页面直链解析窗口曾在关闭时发生 `EXC_BAD_ACCESS`；现在窗口设置为非自动释放，并在解析完成后异步关闭。
- 抖音页面曾因 `yt-dlp` 被 `ArgusSecurityPlugin` 拦截而无法仅靠 cookies 解析；现在在内置 WebKit 会话中提取播放器直链作为通用兜底。
- 页面 HTML 兜底脚本曾引用未定义的 `candidates`，导致提取脚本抛错并一直重试到超时；现在修正为 `fallbackCandidates`，并在加载早期主动轮询。
- 隐藏窗口偶尔不触发 `didFinish`，只依赖该回调会 30 秒超时；现在从 `start`/`didCommit`/`didFinish` 三处调度提取并持续重试。
- 抖音页面 `document.title` 为空，直链提前命中时曾把文件保存成“未命名视频”；现在从 `h1` / OG 标题补全，并给标题约 7 秒宽限。
- 登录浏览器曾对外部 URL Scheme 调用 `NSWorkspace.open`，网页可借此拉起本机 App；现在只允许浏览器内导航协议。
- 分享文案中的 `https\://`、标题和 share code 曾让整个输入被判为无效链接；现在先提取 URL，再交给解析链路，并保留裸域名支持。
- 多次启动曾恢复出 5 个同名 `Downlink` 窗口；现在移除 New Window 命令，并在启动/重开时收敛为一个主窗口。
- 抖音长视频的页面直链曾只取到 `media-video-avc1`，下载出的 MP4 没有音频；现在同时提取 `media-audio-und-mp4a`，用 ffmpeg 合并后再交付。

## 尚未证明的假设

- 下载历史保存失败仍会被吞掉；加载失败会备份损坏文件，但历史不是强持久化存储。
- 通知、cookies、字幕和退出清理依赖 macOS/浏览器/外部工具行为，未做端到端形式化证明。
- 页面直链兜底依赖目标站点的 DOM/播放器结构和 WebKit 媒体加载行为；不是对第三方站点长期稳定性的证明。
- 网站解析结果和下载可用性随网络、站点策略、登录状态及 `yt-dlp` 版本变化；本项目不证明外部站点行为。

这份清单是对仓库中主要状态边界的审计，不等价于对整个 SwiftUI 应用、浏览器扩展或外部进程的形式化证明。
