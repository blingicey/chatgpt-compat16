# s11 推送兼容性与设备日志

## 结论

从 `3ab0270` 的导入表、选择器清单和负责人提供的静态复核，未定位到会阻止普通 APNs 注册或提醒投递的缺失 API。s11 设备日志中 00:17:18.451 开始的最后一次启动没有推送观测点，不能判断注册是否发生。该段最后的 SwiftUI 析构崩溃也不能证明有推送错误。新增 `shim/Push16.m` 只记录事件及只读状态，保留应用自己的授权、注册、注销、展示和完成回调决策。

## 调用与绑定

根据 `tools/objc_gap.py` 的 FNV-1a 64 位规则核对 `data/objc_app_objc.tsv`。标志 c 表示静态发现选择器加载或调用，d 表示在应用或其依赖中发现方法定义。共享选择器不唯一确定接收类，缺少 c 也不能排除动态调用。`data/genuine_*.tsv`、`relocated_*.tsv` 只列出需特殊处理的符号，不能当作全部应用导入。

| 接口 | 发现及兼容层处理 |
|---|---|
| UIApplication | 注册、注销和读取 `applicationIconBadgeNumber` 有 c。成功、失败及带 fetch completion 的远程通知回调有 d。交接复核确认主程序应用代理直接实现三者。交给系统处理。未找到应用直接调用 `isRegisteredForRemoteNotifications` 的静态标志，探针单独读取该状态。 |
| UNUserNotificationCenter | current、请求授权、读取设置、设置分类、添加请求、按标识删除待投递请求、读取及按标识删除已投递通知有 c。willPresent、didReceiveResponse、openSettings 有 d。保留原始 delegate 和 completion。 |
| 角标 | 真实选择器为 `setBadgeCount:withCompletionHandler:`，iOS 16 已提供。未找到 `setBadgeCount:completionHandler:` 或应用设置 `applicationIconBadgeNumber` 的直接证据。`UITab.badgeValue` 和 `UIBarButtonItem.Badge` 是控件标记，与 APNs 注册无关。 |
| 通知设置和选项 | `authorizationStatus`、`soundSetting`、`alertSetting`、`lockScreenSetting`、`alertStyle` 有 c。授权、展示和操作的选项是位掩码，不能从选择器还原每次传入的位。没有发现需替换的选项符号。原样保留系统调用与展示回调。 |
| UN 类 | CGF 强导入中心、可变内容、通知、操作、操作图标、附件、分类、请求、响应、设置、文本输入操作及响应，共 12 类。`data/objc_candidates.tsv` 中仅有信息项 `UNNotificationAttachment -userInfo`，同名选择器有多种接收者。未发现需回填的必须项。 |
| PushKit | CGF 强导入 `PKPushRegistry`，设置推送类型有 c，凭证更新、失效和接收回调有 d。VoIP 通道单独工作，探针不采集其凭证。 |
| ActivityKit | MAIN、CGF 链接系统框架。交接复核记录 `Activity.request`、`activityStateUpdates`、`pushTokenUpdates`，未见新式 push-to-start token 入口需要补齐。Live Activity token 不能代替 UIApplication 的 APNs token。CGF 唯一 ActivityKit 缺项是 `ActivityState.pending` 枚举标签（genuine 第 324 行、report 第 64 行）。负责人复核的唯一引用在 0x2ebb6f8 读地址后用 cbz 跳到 0x2ebb720，NULL 时跳过该分支。保留弱 NULL。 |
| AppIntents | `LiveActivityIntent` 协议描述符及其 SystemIntent 基础一致性由 `shim/G_AppIntents.swift` 与 `tools/aliases.py` 提供。它们不执行注册。AlarmKit、WidgetKit 的新接口也不构成普通推送的注册接口。 |

### 层内排查

- `tools/patch_bin.py` 将待补数据改为弱绑定，函数走兼容实现或陷阱。五份 `report_*.txt` 中没有 UserNotifications、PushKit、UIApplication 注册或 ActivityKit token 的函数陷阱目标。没有依据把系统方法替换成总是成功的实现。
- `shim/SwiftUIScene.swift` 的观察器修复宿主内容。`shim/ObsLifecycle.m` 和 `ChartGuard.c` 观察生命周期。均未替换推送代理、拦截完成回调或注销推送。`T_SceneCycle.swift` 的授权弹窗仅限已有模拟器专项。`SafetyNet.m` 优先保留原快速转发和有签名的消息，未覆盖正常实现的选择器。
- `shim/KeychainCompat.c` 先按原组调用，只在 `errSecMissingEntitlement` 时尝试移除访问组。最后一次启动的首次调用返回 0，未见该段降级记录。不能由此推断运行时拥有 APNs 权限或应用已上报 token。
- `tools/make_ipa.ps1:25` 移除 PlugIns 和 Extensions，`tools/compat_plist.py` 不改远程通知后台模式。按交接复核，原 NotificationServiceExtension 要求 iOS 18，承担媒体、通信样式和本地化处理。缺失会损失这些能力，部分文案取决于原始 alert。系统可直接展示有效的普通 alert。Widgets 缺失影响 Live Activity 界面。未恢复不兼容扩展，也未关闭 Live Activities 或修改签名、权限、plist。

## 一次设备运行的读法

以 `Documents/GPTCompat16.log` 中最后一个 `launch build=` 为起点，按时间看 `push:` 行。

| 记录 | 判断边界 |
|---|---|
| `app hooks`、`center hooks`、`adaptor hooks` | 1 表示能观察相应入口，不代表回调已经到达。只包装实际存在的方法，按 Method 去重，快速转发保留原目标。若 UIKit 代理缺少回调，在启动完成后再查本版主程序的代理类，以覆盖完整消息转发。类名变动或其他代理在之后替换实现会影响覆盖。 |
| `aps-environment` | 仅查询当前进程的该项，区分 production、development、absent、unavailable、unreadable、other。查询不可用或失败时不能判断权限丢失。 |
| `authorization` | notDetermined、denied、authorized、provisional、ephemeral 分别对应未决定、拒绝、已授权、临时静默授权和短期授权。alert、lock、center、sound、badge 的 0 / 1 / 2 分别表示不支持、关闭、开启。展示权限与设备注册分开判断。 |
| `registerForRemoteNotifications`、`unregisterForRemoteNotifications` | 记录实际进入系统方法的顺序。启动约 8 秒的 `system registered` 是系统当前值。此前已注册与本次主动请求可以不同。 |
| `token length`、`failure domain=… code=…` | 分别为注册成功和失败回调。长度不作固定值假设。成功不证明服务端已接受或使用该 token。无回调时结合代理观测覆盖与时间窗口判断。 |
| `remote foreground`、`remote fetch`、`remote legacy` | 已进入相应应用回调。展示和后台处理结果由应用决定。local 为本地通知。 |
| `remote response`、`remote launch` | 表示通知交互或带远程通知选项的启动，可能涉及此前已投递的消息。通过场景连接选项单独传递的交互未必进入这些入口。 |
| `delivered total=… remote=…` | 查询时通知中心仍保留的数量。包含先前启动之前的通知，已清除的不计。后台仅展示提醒可不唤醒进程，零条无法证明未投递。 |
| `summary` | 本进程截至采样时的调用次数，约启动后 8 秒及进入后台各记录一次。remote 统计进入应用的远程接收回调次数，不对消息去重，也不计入点击响应。之后到达的事件仍逐行记录。 |

设备日志不记录 token 内容、通知正文、标识符、用户信息、错误描述或账户信息。模拟器的独立宿主只验证系统接口和合成调用，无法证明真机 APNs、后端登记或端到端下发。
