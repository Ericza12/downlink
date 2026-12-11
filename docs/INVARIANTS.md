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
| 字幕只在 ffmpeg 可用时启用，并转换为 SRT | `enqueueDownload` 传 `downloadSubtitles && hasFFmpeg`；下载器只在 ffmpeg 存在时加字幕参数 | 代码审计；需补充带字幕站点回归 |
| 损坏的 jobs.json 不得静默丢失 | 解码失败时移动到 `jobs.corrupt-<timestamp>.json`，返回空历史并提示 | 代码审计；建议加入 JobStore 故障注入测试 |
| 下载并发数在 1–4 之间；启动任务先同步标成 downloading | `maxConcurrent` 初始化/变更时夹值；主线程 `pump()` 在启动下一个任务前检查活动数 | 当前依赖 @MainActor 串行调度；未做独立状态机模型检查 |

纯计算性质由 11 组确定种子的生成/穷举测试覆盖。FIFO 的证明依据是：每次追加只写入尾部，每次成功弹出只增加 head，且不会重排 `head..<count` 中的元素；忙状态下返回前置条件失败，不改动 head。并发上限的推理依赖 AppModel 的所有状态变更都在 MainActor 上执行。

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

## 尚未证明的假设

- 下载历史保存失败仍会被吞掉；加载失败会备份损坏文件，但历史不是强持久化存储。
- 通知、cookies、字幕和退出清理依赖 macOS/浏览器/外部工具行为，未做端到端形式化证明。
- 网站解析结果和下载可用性随网络、站点策略、登录状态及 `yt-dlp` 版本变化；本项目不证明外部站点行为。

这份清单是对仓库中主要状态边界的审计，不等价于对整个 SwiftUI 应用、浏览器扩展或外部进程的形式化证明。
