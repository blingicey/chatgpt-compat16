# Claude 1.261223.19 · iOS 16.0 兼容交接

## JOB L · c5

从 aa580b5 的 c4 出发。请由 lead 按 [c5 打包说明](gpt/claude_package.md) 从原件重打，三库取自 **cm027_build · 52124291763 · fe9131e**，主清单 **MinimumOSVersion 16.0**。本轮未合入 wip/int。以下是离线兼容性证据，未制作 IPA、执行登录、联系提供方或验证真机安装。

### 嵌入式返回和模态窗口

- **R5-M1 已复核。** c4 的 action 确实可以在允许加载前启动 5 秒倒计时。c5 在首次匹配不完整顶层结果时只设前台总上限 **120 秒**，不计此前的操作时间。当前 WKNavigation 完成后仍有候选才开始 **5 秒**静置等待。新顶层 action、开始临时导航、重定向或响应会撤下短期限。同一文档的实际修正按新值重计，重复值和子帧不续时。场景失活或入后台暂停，激活后按剩余时间继续，断开则取消。到期在主队列下轮复查。主线程 KVO 直接使用该次新值，完整返回先占用唯一的 completion 再取消导航，即使决策回调重入也不能改写结果。到达兼容层前的网络事件没有顺序保证。
- **R5-M2 已复核。** c4 未分类路径确有跨分量否决和提前交付。c5 在能确认业务调用点时沿用查询或片段的专属解析，回调对象只携带分类枚举。查询需要唯一非空 code 与 state，片段按 MAIN 的处理将编码片段赋给 query 后读取。已分类的明确拒绝仍按本格式交还。无分类时各自判断，第一个完整格式优先，另一个分量缺项、空值或重复项不否决它。没有完整格式时继续等待，只有拒绝信号时在静置期满后交还，其他歧义到期按有原因的取消处理。始终交付原值，不拼接、不判断业务状态是否匹配。无分类而两种格式均完整时，先到的值仍可能不符合实际调用方要求。
- **调用点。** 原 MAIN 与重打 MAIN 的 +2d6bb6c、+2d6bc3c、+1e1c0f8 指向 +295b464。Window 四处 +2c43e8c、+2e13e2c、+2c419a0、+2e03e48 分别保存 +2f1d1bc、+2f2316c、+2f2603c、+2f271e0，前两项走查询，后两项走片段。工厂未识别时，在会话初始化再查 Window 返回点 +1e1c174 及 SwiftUI 的两处续体 +2d6bc80 → +2f20bdc、+2d6bbb0 → +2f2076c。分类器核对调用指令和续体写入，排除共享 +285d54。原有首请求同源单字段限制保留。探针经过真实适配器、Window 和 Swift 见证以及 MAIN 的查询查找函数，使用离线固定样本和指定的父帧，未运行账号业务续体，无法证明设备上的栈展开深度。
- **R5-m1 已复核。** c4 的两秒兜底可能在交互仍进行时回复。c5 用两秒开始检查，核对原面板已分离且展示者空闲后才回复。手势反转后移除原面板，场景断开或 **30 秒**回收上限结束等待，保留最先取得的结果。超过上限或 UIKit 状态异常时，仍不能保证重试瞬间窗口空闲。正常注册协调器和省略协调器回调两条路径均以真实 UIKit 交互保持超过 2.5 秒再反转，首个恢复机会在同一展示者重试。
- **R5-m7 已复核。** 宿主按实际调用时间排程，认证报告完成后才启动预览，预览窗口清理并写完报告后才启动 claudegap。模态测试逐项等回复和拆除，每次展示独立限时。内存页提交 30 秒，首次导航决策 90 秒、后续 45 秒，回复和清理各 15 秒。分别记载展示、提交、决策、关闭、回复、释放时刻。预览分列启动、挂载、观察、空闲、加载进度和内容高度，最多轮询 375 次，间隔 80 ms，另设 120 秒墙钟上限。测试未以增加重试次数替代判断。

### 主线程停顿和中间结果

采样只在模拟器运行。Claude 宿主和欢迎页在主线程用 0.5 秒心跳，后台从约 1.5 秒开始取同进程主线程代码栈，每次停顿最多三次。栈位置是采样瞬间的证据，不能把全段时长都算给该帧。下列短名均指本树 .ci/results，行号从 1 起算。

- **cl021_runs164** 的 welcome/GPTCompat16.log 第 46–48 行记录 41,469 ms 的单轮峰值，原 sample 在该段之后才开始，无法倒推当时的栈。旧 ck028 的 welcome/sample.txt 第 41–46 行曾取到观察计时器 → dyld_sim dlsym → trieWalk。c4 加采样的 cm001（52087713878）欢迎页峰值 5,633 ms，cm010（52096465777）为 1,026 ms。cm002（52087731519）认证阶段见 28,316 ms 长轮次，单独 sample 没取到该段有效主栈，拒绝后重试与 SVG、HTML 预览失败。cm003（52088070696）隔离认证、预览后分别通过 93、9 项。
- **定位到两处兼容层开销。** dc1e6c1 的 cm005 由 cm009 取回（52089782522），sim-result/claude/GPTCompat16.log 第 21–23 行及 stderr.txt 第 39–73 行有 41,539 ms 长轮次，栈为 __ccPushStart_block_invoke_2 → UIApplication.isRegisteredForRemoteNotifications → PushKit → NSXPCConnection → mach_msg2_trap。已移除启动后 8 秒的主动同步查询，保留实际回调统计。main_watch.txt 第 22–36 行另有 _cc_obs_report → resolve_symbols → dyld_sim dlsym → trieWalk。ObsLifecycle 的定时诊断改成后台一次解析，Observation 的冷启动报告在后台初始化并复用日志函数，主线程读取计数。实际观察操作仍可以触发自身的首次初始化。
- **还观察到系统和测试初始化。** cm009 的 stderr.txt 第 393–425 行及 cm013（52099508533）第 409–490 行包含 ASWebAuthenticationSession 初始化 → AppSSO → SOConfigurationClient → 同步 XPC 等待。cm013 的 76,262 ms 长轮次有 UITextField 尺寸查询 → protocol_getMethodDescription → libobjc 方法表和选择器处理。cm014 由 cm018 取回（52100170843），83,074 ms 长轮次在 claudekit 测试的 UIKit 窗口初始化及 libobjc 方法查找。不能据此断言 c4 每次 10–61 秒停顿同源，也没有手机首屏耗时数据。
- **早期失败及处理。** dc1e6c1 的 cm004（52089672784）16.2 探针 268 项、cm006（52091082553）16.0 及 cm005 的 16.2 八组通过。cm007 由 cm011 取回（52091244232），16.4 的认证和预览通过，OCR 在共用 25 秒预算下超时，16,473 ms 长轮次的采样涉及测试图绘制、类型元数据和颜色转换。已把制图和各次识别分阶段计时，保留 7 项检查。cm008（52095770319）16.1 仅 settledRefusal.unknown 失败，耗时 8,130 ms，心跳间隔 6,569 ms，未记到到期和清理的精确顺序。测试在清理前记录 watchdog 时刻并给主队列多 250 ms 处理已排队的事件。4dc1dc8 的 cm013、cm014 及 ebd7888 的 cm015（52101368576）、cm017（52105520559）各通过八组。
- **两次模拟器测试超时。** ebd7888 的 cm016（52105502431）16.0 内存页在 12,470 ms 提交，59,290 ms 清理时尚无导航决策。期间 32,607 ms 长轮次有 WebKit IPC 派发，外部 sample 历时 36,908 ms 且时间重叠，无法据此认定采样致因。已拆分时限并移除独立宿主的外部采样。7eb7486 的 cm022（52112778717）16.0 八组 721 项通过。cm019（52106744783）16.2 认证 93 项通过，预览 8/9。SVG 在 66,906 ms 仍非空闲，进度和高度条件均未满足。预览开始十秒后 claudegap 已启动，stderr.txt 第 617–715 行的 57,337 ms 长轮次三次取样均在 cc_la_test_native，末次为 LAContext 初始化等待同步 XPC。fe9131e 已按预览完成信号排程。cm021（52111461073）为中间版 16.4 启动对照，欢迎页峰值 2,322 ms。cm012（52097946387）、cm020（52111291677）是中间库，不用于打包。

### 设备库和兼容下限

- **cm027** 三库分别导出 6,362、65、41 个名称。1,221 个目标全部有实现，缺失导出 0，陷阱桩 0。四映像 MAIN、GMAPS、BRIDGE、LINK 的 F/A 分别为 855、20、28、2，均无缺失或陷阱。对照 cl015、ck029 等 40 份既往构件（含 5 份工作流未通过但保留三库和桩表的构件）及 cm012、cm020，共 126 次逐库比较，删除导出和旧实现转陷阱均为 0。未检出应用探针、主线程采样或模态测试的专用标记。
- compat.jsonl.gz 与实库扫描一致。以 os004_scan 四份清单、下表四轮 os/libsystem.tsv 和 16.4 基线运行 tools/os16_floor.py，共 **17,301** 个独立导入。16.0（20A360）、16.1（20B72）、16.2（20C52）、16.4（20E247）各版未解析强绑定 / 缺失强加载均为 **0 / 0**。新增强缺口和意外 NULL 均为 0。相对基线缺少弱符号 63、60、43、0 个，四版各有 7 项弱加载缺失，26 个保留描述符与两个默认实现仍为空。
- 已执行打包说明至生成 IPA 前，核对三库和四映像的 SHA-256、四份报告、28 项参数包引用、JSONDecoder 覆写及 1,361 个必需绑定。与 c4 相比，四个重打映像和 Synchronization 相同，变更的是主库和 Observation。MAIN **145 条命令、16,344 / 16,384 字节**，未增加加载命令，余 40 字节。主程序、两个桥接框架、LinkKit 的 minos 和内存中清单下限依次为 16.0、16.0、16.0、15.0，三库 minos 均为 16.0。隔离目录 Python 单元测试 **79/79**。

### 最终离线矩阵

所有运行均为 **fe9131e**。每版首次按 claude、layout、os、c、d、g、h、profile 顺序执行，单次运行八组全部通过。cm023–cm026 的中继等待均超时，cm123–cm126 只按原编号取回结果，未重新运行。已核对 schedule.tsv、启动与存活 PID、各组 fixture_checks 和完成报告。

| iOS | 宿主请求 / 取回 | 运行号 | 八组合计 | 应用内十探针 | 欢迎页、场景切换、裸跑 |
|---|---|---|---:|---|---|
| 16.0 | cm025 / cm125 | 52118369408 | 721 | cm028 · 52126195200 | cm032 · 52131426119 |
| 16.1 | cm026 / cm126 | 52120383079 | 723 | cm029 · 52126553847 | cm033 · 52133216961 |
| 16.2 | cm023 / cm123 | 52113414423 | 723 | cm030 · 52129193180 | cm034 · 52134392019 |
| 16.4 | cm024 / cm124 | 52117437782 | 723 | cm031 · 52129215603 | cm035 · 52138478239 |

- 八组共 **2,890 项**。每版 c、d、g、h、profile 合计 435 项，os 82 项。16.0 的 claude、layout 为 202、2 项，另三版为 203、3 项。每版宿主有 8 条 Unbalanced calls，分布为 claude 1、os 1、g 6。os 组另外各 216 个固定 URL 样本零差异。16.2 和 16.4 在末尾另跑 144 项独立原生对照，url_pairs.tsv、url_summary.txt 与 cl010、cl012 分别逐字节相同。原生正常一致 62、140 项，原生陷阱后按预期降级 82、4 项，差异及其他错误 0。未把对照加入八组总数。
- 每版认证 **93 项**，其中策略 **51 项**，预览 **9 项**。逐份核对认证 DONE 先于预览 start，预览 DONE 先于 claudegap start。下表取自各版 claude/selftest_claudeauth.txt，单位为毫秒，重定向和修正列是进展 / 完成，手势列是注册协调器 / 省略协调器。两种手势均验证原结果、反转、唯一回复、窗口空闲及立即重试。前后台由模拟场景通知驱动，慢落地由手动导航事件和真实时钟驱动。无进展的查询及片段分别在静置约五秒后取消。单独的总上限测试只在模拟器把 120 秒缩为 6 秒，并在第 4 秒发起不结束的第二次导航，未实等 120 秒。

| iOS | 二次重定向 | 同文档修正 | 慢落地完成 | 跨后台完成 | 等待中取消 | 总上限 | 交互保持 |
|---|---:|---:|---:|---:|---:|---:|---:|
| 16.0 | 4902 / 5421 | 3085 / 5250 | 8246 | 5932 | 208 | 6006 | 2510 / 2509 |
| 16.1 | 4902 / 5421 | 3011 / 5279 | 8189 | 5999 | 207 | 6003 | 2513 / 2555 |
| 16.2 | 4901 / 5247 | 3014 / 5235 | 8261 | 5963 | 208 | 6005 | 2515 / 2567 |
| 16.4 | 4902 / 5233 | 3129 / 5247 | 8263 | 5873 | 211 | 6006 | 2549 / 2549 |

- 最终 Claude 宿主仍有慢轮次。16.0 的内存页从提交到决策 **58,825 ms**，但该组单轮峰值仅 4,277 ms。16.1 的 57,956 ms 长轮次在 claudeui 测试内取到 SwiftUI 类型解析、字符串查找和 UIWindow 挂接，另有 23,176 ms 长轮次三次都取到 ASWebAuthenticationSession → AppSSO → SOConfigurationClient._reloadConfig → 同步 XPC（cm126 的 stderr.txt 第 184–284、320–397 行）。16.2 的 44,180 ms 长轮次三次样本在 ASWebAuthenticationSession 初始化进入 AppSSO，含 _sl_dlopen → map_images → __sel_registerName（cm123 第 328–371 行）。16.4 峰值 31,996 ms，在计时器迟到的认证段也取到相同的系统软加载路径（cm124 第 305–324、368 行）。主循环单轮在休眠前才结算，峰值有时在下一条计时报告显示。上述时长不能直接代表真机首屏耗时。

### 应用内探针和启动

- 40 个应用内独立进程各有离线与完成标记。每版 chat、load、empty、query、plot、values、views、web、rows、cursor 分别通过 53、7、59、2、26、4、9、104、2、2 项，合计每版 268 项，四版 **1,072 项**。web 的 104 个测试名四版相同，含布局 1、父帧分类 8、Swift 槽 24 和 32 分别 28、22 项，Window 槽 24 和 32 分别 23、22 项。原先跳过的相反格式现在经过响应决策和交付，校验真实见证返回值及释放。未分类的 Window 槽 24 覆盖先有片段拒绝再来完整查询、查询先到、片段先到、查询缺 state、空片段值、另一分量有重复项及单独拒绝。
- 四版的欢迎页、场景切换、裸跑共 **12 次启动**，逐项核对离线标记、checks.txt、PID 和终态截图，全部停在未登录欢迎页，未见崩溃报告。四次场景切换前后 PID 一致，scene 各 3 项、claudechat 各 7 项通过。应用内探针和启动的 warning_counts.tsv 各项均为 0，12 次启动仍各有两条针对设置和语音效果的 Metal 3.2 诊断。 cm032 已下载文件且 jobs.txt 为成功，但更新状态时出现 PermissionError，status.json 停在 running。cm132 重新取回原运行 52131426119 的成功回执，81 份文件 SHA-256 逐一相同。
- 欢迎页主循环单轮最大值按 16.0、16.1、16.2、16.4 顺序为 **1,512、46,396、1,581、83,337 ms**。16.1 cm033 的 welcome/GPTCompat16.log 第 35 行记录了这次长轮次。stderr.txt 第 194–227 行为心跳延迟 1,505 ms 时的栈，经过应用内 Sentry 的主队列封装、SwiftUI、swift_dynamicCastObjCProtocolConditional、lookUpImpOrForward 和 getMethodNoSuper_nolock。核对 MAIN 的 Objective-C 方法表与调用点，+3284bb8 调 getWindows，+3285ffc 位于 SentryDispatchQueueWrapper 的 `dispatchSyncOnMainQueue:`，+324d0c8 位于 _SentryDispatchQueueWrapperInternal 的 `dispatchSyncOnMainQueue:timeout:`，+32ebeb0 调 `respondsToSelector:`，参数为 window。相关四段代码与原 MAIN 一致。此次栈未见兼容层报告函数，独立 sample.txt 的主线程 1,229 个样本中 1,218 个在等待 Mach 消息。仅凭该次栈不能确认整个停顿的耗时分布，也不能解释 cl021 的历史记录。
- **16.4 仍需关注。** cm035 的 welcome/GPTCompat16.log 第 41–42 行由 +110.151 秒跳到 +193.555 秒，单轮 83,337 ms。该轮发生在终态截图之后，sample.txt 的开始时间是 +98.455 秒。stderr.txt 第 177–197 行，进程内后台观察器首次捕获该段时心跳已经延迟 83,145 ms。主栈为 __CFRunLoopDoObservers → MAIN +1eb578 → +143130 → +f4d34 → +22f8d4 → +2aec2c → +1ea6e4 → +74678。确认 +1ea6e0 的分支直达 +74678，七处附近指令与原件一致。更早的 main_watch.txt 第 55–59 行也见 +1eb578 → +143124 → Date.init()，那一栈不在本次长轮次内。此次采样没有落在兼容层的 Observation 计时器里，不能从末尾的一次采样判定前 83 秒由应用、系统或模拟器调度中的哪一方消耗。该版切换及裸跑峰值为 2,040、1,307 ms。

### 仍需注意

- **R5-m3、m5 暂留。** 已查 shim/ClaudeMedia.swift 及 genuine_MAIN.tsv 第 1505–1507 行。兼容入口返回具体 Button 和 Toggle，动作为空或绑定为常量。加 disabled 会改变返回类型，入口也没有预览父视图可修改。控件若挂载仍可能看似可操作。第 1379 行的 ASSettingsHelper 是点按后的调用，shim/ClaudeServices.m 在 16.x 回 NSFeatureUnsupportedError，没有菜单标题或可见性入口。订阅管理仍不预选分组。未扩大到通用 UI 拦截。
- 保留外部回跳、PRF、样式和着色器等已知限制。替换映像后原签名不能用于验证新文件，须由 lead 核验最终签名、权限、共享组、关联域与回跳分发。没有真实凭据、真实登录、登录后会话或 16.1.1、16.6.1 真机验证。测试仅用进程内离线协议、内存页和保留测试域，未进行独立抓包。结果不能保证首次登录成功。

## JOB K · c4

基线 acfff98。设备库 **cl015_build · 52076259960 · d9ada89**。请由 lead 按 [c4 打包说明](gpt/claude_package.md) 从原件重打，取同一构建的三库，保留主清单 **MinimumOSVersion 16.0**。本轮没有引入 wip/int 后续内容。以下证据仅覆盖本地检查、离线模拟器和构建，未制作 IPA、未登录、未验证真机安装或签名。

### 评审 4 的修正

- **R4-M1**。回调工厂保留已经确认的调用者枚举。Window 共用槽不能仅凭 +285d54 推断业务父帧，移除了模拟器特判。已知调用仍按各自的查询或片段解析。未识别的调用允许打开限定的起始页，在严格匹配的顶层 HTTPS 终点接受两种明确格式，原值交还应用。已知 Window 但父帧未知时仍保留其展示失败语义。首请求仅允许原来的同源单字段交接，已知 SSO 不带字段。带字段的终态先取消导航再本地交付，其他目的地不得携带字段。未验证 WebKit 内部不可见的请求。
- **父帧实据**。在原 MAIN 和本次补丁 MAIN 各核对 16 条解析指令、5 个分支、两个字段名及四处父帧设置。工厂调用点 +2d6bb6c、+2d6bc3c、+1e1c0f8 均指向 +295b464。web 探针从 MAIN 的 +2c43e8c、+2e13e2c、+2c419a0、+2e03e48 解出 +2f1d1bc、+2f2316c、+2f2603c、+2f271e0，分别把两个 SSO、Apple、槽位委托和无上层标记的帧交给设备共用分类器。直接调用 Window 槽 24 时另查两种终态和子帧拒绝。没有运行真实业务续体，不能证明真机能展开到哪个父帧。
- **R4-M2**。+2cf12bc 取查询项，+2cf12dc、+2cf12f4 调 +1fcd980 依次查 code、state。首个同名项即决定结果。+2cf12e8、+2cf1300 检查可选值，缺项到 +2cf1308。唯一非空的一对值可伴随单个空值或无值的 error。仅含明确非空 error 且无 code 的拒绝立即按原值交付。Apple 保留编码片段写进 query 的做法。重复、冲突或不完整值从首次匹配开始等 **5 秒**，再次通知不重置。到期以带原因的 AS 取消交付，应用见证验证为 tag 0，避免把可能被首项查找接受的歧义值交给业务。5 秒是本轮选择的兼容等待期，不能保证更晚的更新赶上。实际比较状态仍由应用负责。
- **R4-m1 和 M3**。取消和返回由主线程上的面板在取走 completion 时定先后。先接受返回后取消，CCWebCall 保留原结果。先取消则抛 CancellationError。两秒兜底检查原面板，若反转后仍在展示则无动画移除。若手势仍在进行，先释放回复，只保留对原面板的弱引用继续检查。cl004_unit162（52064602473）独立认证宿主 60/60。完整组也检查了无后续更新的拒绝、同窗口立即重试、0.8 秒延迟更新、同轮快速更新、3 秒再给冲突值后仍按原期限结束。反转试验用 UIKit 百分比交互驱动，刻意不注册协调器回调。确认发生反转、兜底后展示窗口空闲且仅一次回复。仍在进行的极慢手势不保证回复时窗口已空闲。
- **R4-m2**。只改真实 InlineCodeChips.Mark 标记段。16.1 至 16.3 由 Text.fontDesign 选等宽，16.4 起沿用原生 monospaced。16.0 保留等宽 body 降级，可能改变字号或字重。未改语音效果和背景。

### 设备与下限

- cl015 的主库、Observation、Synchronization 各含 6,362、65、41 个导出。相对 ck029 只新增 _cc_web_cancel_task。通过 gpt/claude_floor.py 逐库对照本树 cb 至 ck 的 29 份历史构件、int 和 jf 的 8 份及 os016_finalbuild，含 ck029、cj009、jf042。共 114 次比较无导出删除，也无旧实现变为陷阱桩。38 份构件含 5 份工作流未通过但保留三库与桩表的历史结果。1,221 个函数及异步目标全部有实现，missing_exports.txt 为空，桩为 0。MAIN / GMAPS / BRIDGE / LINK 的 F/A 分别为 855 / 20 / 28 / 2，缺失和陷阱各为 0。应用专用模拟器试验标记（cc_web_test_parent、CCWebInteraction、CCClaudeOffline 等）未在主库检出。
- 设备清单 compat.jsonl.gz 与实库扫描一致。tools/os16_floor.py 使用 os004_scan 四份清单及 cl013、cl009、cl010、cl012 的 os/libsystem.tsv，16.4 为基线。共 17,283 个独立导入，比 c3 多主库的 SwiftUI Font.Design.monospaced。16.0（20A360）、16.1（20B72）、16.2（20C52）、16.4（20E247）各版未解析强绑定 / 缺失强加载均为 **0 / 0**，新增强缺口和意外 NULL 均为 0。弱符号相对基线分别少 63、60、43、0 个，各有 7 项弱加载缺失。每版 26 个保留描述符和两个默认实现仍为空。
- 打包文档的 PowerShell 7 命令执行至生成 IPA 之前。三库和四映像的 SHA-256、四个报告、28 个参数包引用、JSONDecoder 覆写及 1,361 个必需绑定通过。四个补丁映像与 c3 逐字节相同，MAIN 145 条命令，占 **16,344 / 16,384 字节**，剩余 40 字节。主程序、两个桥接框架和 LinkKit 的 minos 与内存中变更后的清单下限依次为 16.0、16.0、16.0、15.0。三库 minos 均为 16.0。隔离目录按 gpt 包名加载 79 个 Python 测试全部通过。首次直接使用 unittest discover 时 test_backfill 相对导入失败，已按模块名重跑。

### 模拟器证据

宿主按组核对 schedule.tsv、进程、fixture_checks 和完成标记。下表两个宿主列分别为 c、d、g、h、profile 五组及 os、claude、layout 三组。重复运行只计一次。共 **2,758 项**，16.0 的 layout16 有 2 项，其他系统有 3 项。16.0 的 claudesystem 另少 activity.empty。每版选取的八组宿主均有 8 条 Unbalanced calls 警告，与 c3 的计数相同。各版 os 组另有 216 个兼容 URL 固定样本，差异均为 0。

| iOS | 五组宿主 | 三组宿主 | 合计 |
|---|---|---|---|
| 16.0 | cl007 · 52065917014 | cl013 · 52074592206 | 688 |
| 16.1 | cl009 · 52069927156 | cl009 · 同左 | 690 |
| 16.2 | cl006 · 52064641438 | cl010 · 52071041132 | 690 |
| 16.4 | cl008 · 52066274000，由 cl011 取回 | cl012 · 52073355326 | 690 |

- cl001、cl002 因交互测试委托缺 using 标签编译失败，44bed04 修正。cl003 是修正前的设备库，勿用于 c4。44bed04 与 d9ada89 仅工作状态文件不同。后续交接和打包文档不影响构建。
- **保留失败记录**。cl006、cl007、cl008 首轮均为 claude 组失败，其他七组退出码为 0。16.2 的内存导航、两项重试、取消优先面板和 HTML 预览失败。16.0 的 SVG 与 HTML 预览失败。16.4 的拒绝后重试和取消优先面板失败，首次中继等待超时，后由 cl011 取得原运行。cl010、cl013、cl012 按 c3 顺序先运行 os 再运行 claude，在相同断言和超时下通过。16.1 以该顺序一次通过。部分首跑及通过的运行中，认证与预览用例时间重叠，未确定失败根因。三版结果来自相同代码的分组复验，未取得各自单次八组全绿的结果。
- **独立原生 URL 对照**。cl010 与 cl012 每版各 144 项。16.2 正常一致 62 项，原生 SIGTRAP 后预期降级 82 项。16.4 正常一致 140 项，4 项 path 中断后预期降级。合计 202 项正常一致、86 项符合降级，差异和其他错误均为 0。使用合并后代码，区分原生调用和上述固定样本。方法见 [URL 组件核对](gpt/claude_url_j.md)。

### 应用内探针和启动

| iOS | 十个应用内独立进程 | 欢迎页、前后台切换、裸跑 |
|---|---|---|
| 16.0 | cl017 · 52076837343 | cl016 · 52076525087 |
| 16.1 | cl018 · 52076852974 | cl019 · 52078225485 |
| 16.2 | cl005 · 52064618463 | cl020 · 52078613179 |
| 16.4 | cl014 · 52075070142 | cl021 · 52079917484 |

- 四版各 234 项，chat、load、empty、query、plot、values、views、web、rows、cursor 分别 53、7、59、2、26、4、9、70、2、2 项。40 个进程共 936 项通过，逐个确认离线和完成标记。16.1、16.2、16.4 上行内代码 13 pt 与 31 pt 的窄字符宽度分别为 65 和 154 像素，31 pt 的宽字符同为 154 像素。相同窄字符的细体和粗体像素 alpha 总和分别为 142,170 与 357,694。16.0 只测标记片段及拼接后的宽度差。
- 共 12 个启动场景，逐份核对 checks.txt、离线标记、进程、终态截图及场景记录。均停在未登录欢迎页，未见崩溃报告。四次切换前后 PID 相同，每次 scene 3 项、claudechat 7 项通过。应用进程及启动的 warning_counts.tsv 所列计数均为 0。2b0583e 与 d9ada89 只差状态和打包文档。
- 测试仅在模拟器使用内存页、保留测试域和 Foundation 离线协议。配置标记不能代替独立抓包。未调用登录业务、输入凭据或连接提供方做验证。设备栈展开、签名权限、外部链接分发、PRF 和已登录会话仍需区分。没有以 16.1 模拟器代替 16.1.1 真机结论，也未在 16.6.1 上运行。

## JOB J · c3

基线 4513a79，设备构建 **ck029_build · 52057230704 · 84bb106**。主清单 **MinimumOSVersion 16.0**。请按 [c3 打包说明](gpt/claude_package.md) 从原件重打四个映像，使用该次构建的三库。下方 JOB I 及更早的下限、库和哈希均为历史记录。尚未制作 IPA，未做真机或登录验证。

### 最终证据

| iOS | 七组宿主 | 应用内十个独立进程 | 欢迎页、前后台、裸跑 |
|---|---|---|---|
| 16.0 | ck023 · 52051313646 · 676 项 | ck026 · 52054374507 · 217 项 | ck025 · 52052710663 · 3 场景 |
| 16.1 | ck019 · 52043528928 · 677 项 | ck024 · 52051447624 · 217 项 | ck021 · 52047015554 · 3 场景 |
| 16.2 | ck020 · 52046633592 · 677 项 | ck030 · 52058911635 · 217 项 | ck027 · 52055819495 · 3 场景 |
| 16.4 | ck022 · 52047792741 · 677 项 | ck031 · 52059673486 · 217 项 | ck028 · 52055983856 · 3 场景 |

- 复核各次 receipt、fixture_checks、进程结束标记和 PID 后，七组宿主共 2,707 项通过。16.0 少的 1 项为 claudesystem 的 activity.empty，受 API 版本保护。另有四版各 216 项共享 URL 固定结果检查，差异 0，不计入宿主项数。独立原生成对测量另见下文。自定义轴标签与刻度各自都有像素，两个方向都验证。首请求字段的完整终态、非终态和子框架独立检查，web.retry 和 web.dismissFallback 均通过。
- 每版 chat、load、empty、query、plot、values、views、web、rows、cursor 共 10 个独立进程，均有离线标记且 fail=0。每版共 217 条 PASS，其中 web 53 条，四个入口的重复项和快速更新均通过。12 次应用启动结果页无失败，检查了每次最终截图，均为未登录欢迎页。场景切换前后 PID 相同，scene 3 项、claudechat 7 项。结果目录未见崩溃报告。进程探针和宿主通过不能证明真实账号流程或真机可用。
- 从 a9ddb58 至上述运行和设备构建，shim、vendor、应用表、库构建与二进制补丁代码相同。早期模拟器只在暂存副本设置 16.0，先完成 16.0 和 16.1 宿主、应用探针、启动与下限复核。84bb106 把设备清单降至 16.0，模拟器改为检查暂存值。之后仅文档及离线分析脚本末尾空行变化。没有从 16.2 包推断 16.0 可装。主清单、两个桥接框架、LinkKit 分别复核为 16.0、16.0、16.0、15.0。
- ck029 的三库导出树含 6,361、65、41 个名称。1,221 个函数及异步目标全部有实现，missing_exports.txt 为空，陷阱 0。与 24 份本树早期设备构建（含 cj009）、8 份 int/JOB F 设备构建（含 jf042）及 os016_finalbuild 共 33 份逐库比较，无导出删除。Claude 的 MAIN / GMAPS / BRIDGE / LINK 各 855 / 20 / 28 / 2 个函数或异步目标均无缺失、无陷阱。79 项离线测试全部通过。按 c3 命令运行至打包前，三库和四个补丁映像的 SHA-256、四份报告、头部预算、28 处参数包、JSONDecoder 和 1,361 个必需绑定均核对通过。
- tools/os16_floor.py 用 ck029 的 compat.jsonl.gz、os004_scan 的 16.4（20E247）基线及 16.0（20A360）、16.1（20B72）、16.2（20C52）清单，配合上表各版 os/libsystem.tsv，覆盖 17,282 项独立导入。四版未解析强绑定 / 缺失强加载均为 0 / 0。相对基线，各版新增强缺口、意外 NULL 均为 0。三个较低版本分别少 63、60、43 个弱绑定，每版另有 7 项弱加载缺失。弱绑定和未触发路径仍是限制。不要把只有 ChatGPT 名称集合的旧 libSystem 探针用于 Claude，它少 11 个名称，会留下 13 个未作答项。

### 浏览器会话

- M1。只处理匹配回调主机和编码路径、无用户信息、端口为缺省或 443 的 HTTPS 顶层终态。先调用 WebKit 的取消决定，再在本地将原值交给应用。携带首请求字段的非终态仍须完全匹配初始地址。弹窗、子框架和跨源目的地都不能借该字段完成回调。可观察的导航决定不能证明 WebKit 内部每次重定向如何传递字段。
- M2、m6。依据[真实消费端](gpt/claude_parser_j.md)区分两个 SwiftUI 入口及两个 Window 入口。SSO 查询需要唯一非空的 code、state，且无冲突 error。Apple 使用编码片段写入 URLComponents.query，要求 code、error 合起来只有一项且有值。每次 KVO 通知捕获当时的值。原应用仍负责状态比对、拒绝分类和业务处理。Window 槽 32 在收到非空字段时仍由应用自行拒绝。没有改写这一行为。
- M3。主线程先清理观察者、WebKit 委托和活动表项，再等待连接场景的面板关闭。场景断开时立即交付，关闭完成回调未到则满两秒兜底，极慢的交互式关闭可能仍在进行。所有路径共用一次性回复。测试在已展示的真实面板中模拟拒绝，在回调内立即从同一窗口展示第二个面板，使用内存页面。未执行应用的业务重试分支。
- M4 保留[外部返回限制](gpt/claude_returns_i.md)。没有接管通用链接、启动系统登录或访问账号。所有者可优先沿用原账号的 Google SDK、原生 Apple 面板或应用内邮箱验证码。仅支持外部 SSO、依赖邮件链接分发或 PRF 恢复的账户仍有风险。

### 其他复核

- [URL 组件原生对照](gpt/claude_url_j.md)列出旧对照的调用约定问题与新进程的测量方法。只保留 URLParts16.swift 的六个同名导出。16.2 六个方法各有原生陷阱样本，两版原生正常返回的 202 项均匹配。
- [坐标轴、行内代码、辅助功能和 OCR](gpt/claude_views_j.md)说明具体降级与可测范围。OCR 为独立实现，未移植 Encore-Lite 的 Vision 源码。
- Metal 3.2 仍延期。已见 SettingsFeature、VoiceUI 的效果库以 iOS 18 为目标，iOS 16 无法直接加载。手头没有可重编译的着色器源码，不能靠改版本号证明兼容性。保留无着色效果的降级。没有证据表明它会使音频不可用。
- JOB H 的 16.2 ch010 原运行只有 500 项通过，os16ui 8 项已结束，os16intents 没有开始或完成记录，另有 max_ms=77015。单独补跑 ch016 10 项通过。JOB I 把 os 等待从 55 秒调为 138 秒，并增加停顿采样。cj010 的 timing.tsv 在第 41 秒首次记录 os16intents 已开始，第 48 秒首次记录已结束。这解释了新测试怎样观察完整一组，不能反推旧运行停顿的根因。

### 16.0 和 16.1 的集成

在 origin/wip/int 的 3037b8a6c384559eb6a199051541b7455b06482f 首行成为 STATE: DONE 后开始。沙箱拒绝写工作树外的 ORIG_HEAD.lock，无法在此生成双亲提交。按 lead 留言固定在 JOB F 的完成点，不引入后续 s16。以 dbcf775 为共同祖先，对 a922ed1 与 3037b8a 做三方内容合并并处理冲突，relay 以 c69ffeb 记录。若 lead 还需要 Git 双亲关系，须在已核对内容的基础上另行记录。不要重新引入 URLParts.swift 或覆盖 H2 的头部检查。

- 16.0 的 ActivityKit 位于 PrivateFrameworks。MAIN 原加载路径改为 @rpath，增加两个系统目录。对 16.0 缺失的 16 个强符号逐项改绑，ActivityKit 12 个、AppIntents 1 个、SwiftUI 3 个。复打 MAIN 从 143 条 / 16,256 字节变为 145 条 / 16,344 字节，仍按 16,384 字节硬限制。跨 profile 再生 328、342 主程序报告，头部分别为 8,288 和 8,344 字节。
- Activity.content 的 vgTq 只提供键路径身份，读取由 vgTj 实现。MAIN 的 +41de738 键路径模式由 views 探针真实实例化两次并核对类型、相等性和哈希。没有创建活动。AppIntents 的 ParameterSummaryWhenCondition 通过 16.0 独立 Root 泛型重载保留比较操作及两个 builder。Text 和 View 的 fontDesign 在 16.0 保留文字样式，16.1 起转发系统。
- PencilKit 共用一套类与选择逻辑。Vision 的共享几何别名接到 OCR 观察值并在测试图上交叉核对。保留单字任务组布局、两个旧访问器名称和只读按钮常量。ck010/011 因重复定义失败，ck012 有 4 个 Vision 陷阱、2 个旧导出缺失，ck014 的按钮常量不在只读区，ck016 修复后通过。扩大历史对照时另发现 ce024 的实验符号。ck018 起只在导出树中转发 _swift_allocateGenericValueMetadata 至系统 libswiftCore。构建脚本检查此项不能为本地实现，补丁 MAIN 仍直接使用 libswiftCore，不恢复旧版参数改写。
- ck004 的 Window 槽 32 有 8 项失败，ck005 的 web.boundary 失败，原记录没有给出具体失败的 URL 样本。修正共享恢复点判断和原始主机检查后，ck008 的 web 探针通过。设备端还要求已知的上层业务恢复点，未识别的 Window 调用不按 SSO 猜测。解析试验仅调用应用的纯字段查找与拒绝分类，未调用异步登录续体。
- 模拟器中启用 ClaudeOffline.m，Foundation HTTP(S) 请求在 NSURLProtocol 内返回离线错误。每个应用进程都须记录启用标记。该标记不等同于独立网络抓包。没有自动登录、提交用户输入或凭据，也没有制作 IPA。真机签名、账号路径、Apple/Google 服务、已登录界面及真机栈展开均未验证。

## JOB I · c2 · 未登录可测部分的加固

最终代码 **d535cb9**（之后只改文档），设备库 **cj009_build · 52022527275**。设备包在当时以本节和 4513a79 的 gpt/claude_package.md 为准，主 Info.plist 的 `MinimumOSVersion` 为 16.2。基于 86cbbc1，前半由 GPT 完成（至 cf5c70f），后半由 Opus 接手。已合并 wip/claude-hdr（fefdf2a，合并提交 6210b66），MAIN 为 143 条加载命令、16,256 字节，头部检查通过。wip/int 的 `gpt/STATUS_int.md` 首行仍为 `STATE: WORKING`，未合并，16.0/16.1 留待后续构建。没有登录、点按登录按钮、访问供应商服务或制作 IPA。

### 所有者可试的路线

1. 原来用 Google 的账号先点 Google。若应用这次走 Google SDK，使用 iOS 16 系统会话和原注册的反向 scheme 返回，不依赖通用链接。
2. Apple 账号优先系统原生 Apple 面板。应用内网页窗口使用独立临时存储，不共享 Safari 登录状态。
3. 邮箱登录时，若应用出现验证码输入框且邮件给出代码，在应用内输入代码。只有链接时不要依赖邮件链接：TrollStore 安装下系统是否把 HTTPS 链接交给这份安装取决于最终签名的关联域名权限和站点文件，未验证，链接可能停在 Safari，切回应用不会补送事件。
4. 只允许外部 SSO 或依赖 PRF 恢复的账号没有可靠路径。详见[外部返回条件](gpt/claude_returns_i.md)、[邮件与 SSO 切换点](gpt/claude_web_i.md)。不要分享验证码、跳转地址或网页截图。

### 本轮改动

- **GPT 部分（cf5c70f 之前）**：参数包冷进程双顺序、六元素 Destination 独立缓存与具体协议记录（[c2 检查](gpt/claude_c2_checks.md)），真实应用叶子视图 getter 与本地消息行、增量 Markdown、前后台（[聊天实验](gpt/claude_chat_i.md)），八组查询的零行/单行真实解码与 QueryPackCursor 步进（[查询](gpt/claude_query_i.md)），Web 会话按应用消费者等待最终数据、拒绝路线交给应用重试判断、场景断开收尾（[Web](gpt/claude_web_i.md)），受限预览返回禁网占位视图，图表按元素渲染，ClaudeAskCard 意图按钮隐藏，Claude 主清单最低版本 16.2。
- **Opus 部分**：按[审计](.ci/handoff/encore_gap.md)第 4、5、8、12、15 项新增下列设备代码，其中 LAContext、URL 取值与泛型类命名改编自 Encore-Lite af53e2a，文件头及 THIRD_PARTY_NOTICES.md 已列出。Vision OCR 是参考审计思路独立编写的实现。
  - `shim/ClaudeLocalAuth.m`：MAIN +25d1414 以策略 3 调 `canEvaluatePolicy:error:`。16.2 和 16.4 实测系统对策略 3、4 抛出文档所述的未知策略异常（claudegap la.companion 的 native3=2）。仅该异常转为 NO 和 LAErrorBiometryNotAvailable（−6），评估回调在主队列回复一次。策略 1、2 的原生结果不变，其他异常照常抛出。iOS 18 以上不安装。
  - `shim/URLParts16.swift` 与 `apps/claude/data/genuine_MAIN.tsv` 新增六行：MAIN 对 `URL.host/path/user/password/query/fragment(percentEncoded:)` 的六个导入改绑到兼容库（host 11 处调用如 +f7fac，path 5 处如 +85f1c）。经 CoreFoundation 返回 nil 或空路径。Encore-Lite 记录 16.x 系统实现遇缺失部分会终止进程，本项目没有观察到：子进程对照在 16.2 和 16.4 上对六个部分齐全的 URL 也以 SIGSEGV/SIGBUS 结束，换成直接传引用结果相同（cj006–cj008），因此删除了该探针。MAIN +f7fa8、+85f18 的反汇编显示应用以 initializeWithCopy 后的缓冲区地址作为 self，即间接传参。
  - `shim/ClassNames16.c`：iOS 16 的 Swift 运行时为含 `any Collection<Int>` 等扩展存在类型参数的泛型类命名时会出错。16.2 和 16.4 实测原 Swift 命名函数在子进程中以 SIGABRT 结束（claudegap name.child 的 swift-namer=106）。新命名钩子仅对这类类返回 `<类名>_CCGeneric_<地址>`，其他类交回原命名函数。iOS 17 以上不安装。
  - `shim/ClaudeMedia.swift`：RecognizeTextRequest 改用系统 VNRecognizeTextRequest（accurate），保留应用设置的三个选项，转换角点、外框与候选文字。系统无法读取的图像返回空结果，任务取消抛出 CancellationError。
  - `shim/T_ClaudeGap.swift`、`shim/T_ClaudeGapC.c`、`shim/T_ClaudeOCR.swift`：新宿主组 claudegap、claudeocr，已加入 `tools/os16_hosts.sh` 的 claude 组（等待 160 秒）。只在模拟器编译，gpt/verify_claude.py 检查设备库不含这些测试符号且含策略保护。

### 复核意见处置

| 来源 · 意见 | 改动 | 覆盖测试 |
|---|---|---|
| R2 SF1 外部返回停在 Safari | 不接管通用链接分发。静态确认无 SSO 时有本机输入代码页面（+1a8ae7c），给出所有者建议 | 静态，见 claude_returns_i.md、claude_web_i.md。设备行为未验证 |
| R2 SF2 浏览器拒绝压制应用重试 | 无法表示的 HTTPS 路线以 AS canceledLogin 加固定 NSDebugDescriptionErrorKey 交给应用，应用自行映射为 refusedToStart 并决定是否重试。缺窗口和无效展示者仍为 AS 2/3。主机、路径、字段限制不变 | web 探针 swift24/32、window24/32 的 refused、invalid、inactive，claudeauth |
| R2 SF3 首个匹配导航过早结束 | SSO 槽 24 等非空查询，Apple 槽 32 等片段 code/error。处理仅响应、先加载后更新、同文档 URL 变化，接受一个末尾斜杠。场景断开时只结束一次，解除会话与面板的互相持有 | web 探针 response、both、delayed、popup、swipe、task、disconnect、field，共 42 例，含释放与单次回复 |
| R2 SF4 受限预览返回 nil | 工厂返回禁网的空白占位 WKWebView（含真实 scrollView），不回退为不受限内容 | claudepreview 7 项：SVG/HTML × 复制配置前后与观察者 |
| R2 SF5 空图表、空 OCR、意图按钮、Metal | 图表按元素擦除并使用真实坐标轴。OCR 改用 VNRecognizeTextRequest。ClaudeAskCard 按钮隐藏（MAIN +1a0d5c4、+1a0d5d8、+1b20258）。Metal 3.2 库以 iOS 18 为目标，无源码可供重编译，特效保留降级 | plot 探针 26 次断言；claudeocr 5 项与 claudesystem ocr.empty；tools/claude_intents.py 单测与 verify_claude.py |
| R2 SF6 包声明 16.0 | Claude 主清单 MinimumOSVersion 写 16.2 | gpt/test_claude_package.py |
| R2 实验 1 进程内探针与真实视图 | 冷进程空包先/六元素先、四个空索引、28 个名称、两个不透明结果、25 个图表键、值复制/销毁/相等/哈希（含动态一致性查找），八组查询零行与单行，真实叶子视图 body，挂载本地列表与聊天行、增量 Markdown、前后台 | probes chat、empty、values、views、rows、cursor、query、plot；应用 cycle 的 claudechat 7 项 |
| R2 实验 2 Web 离线替身 | 见 SF2、SF3 | web 探针 43 项 |
| R2 实验 3 预览失败 | 见 SF4 | claudepreview |
| R2 实验 4 16.2 单次完整宿主 | 每组记录起止时间 | cj010 · 52022579090 的 schedule.tsv：os 369 秒、claude 242、c 216、d 186、g 204、h 171，六组 rc 均为 0，546/546 |
| R2 实验 5 手机预检 | 无设备，不能离线完成 | 未做 |
| 审计 3 程序头超限 | 合并 wip/claude-hdr | program_header.py 143/16,256；test_hdr |
| 审计 4 LAContext 策略 3 | ClaudeLocalAuth.m | claudegap la.native、la.companion、la.classify、la.evaluate |
| 审计 5 URL 缺失部分与提交顺序 | URLParts16.swift 与六个导入改绑。startOnMainActor 保持入队执行，未改 | claudegap url.parts（10 个地址 × 两种编码）、url.missing（系统实现的终止未能观察）；start.once 记录顺序为 dismiss,submit |
| 审计 8 类名 | ClassNames16.c | claudegap name.child、name.before、name.presented |
| 审计 12 仅在 updateUIView 读取 | 无需改动，现有桥已覆盖 | claudegap rep.delayed、rep.detached、rep.reinsert |
| 审计 13 通用参数包对照 | 未做。没有找到本适配器未覆盖且可达的向量，现有冷进程、身份和值操作探针已对照实际结果 | 无 |
| 审计 14 跳过的 ShapeStyle / checkIsolated | 未改。兼容层的 isCurrentExecutor 不调用 checkIsolated，NULL 默认实现不可达。两个自定义 ShapeStyle 在 16.x 退回存储颜色或 primary，仅影响颜色 | 静态 |
| 审计 15 OCR | 见 SF5 | claudeocr |

`Task.startOnMainActor`（MAIN +17af288、+1124a0）仍把任务排入主执行器，不在调用返回前执行第一段。iOS 17 以上先执行到第一次挂起。16.2 记录的顺序为 dismiss,submit，提交恰好执行一次、在主线程、错误可传回。没有采用 Encore 依赖线程槽位的立即执行方案。若应用依赖提交前同步设置的状态，可能出现差异，未见证据。

### 最终证据

代码 d535cb9，此后的提交只改 HANDOFF_claude.md、gpt/STATUS_claude.md、gpt/claude_package.md。

- **设备库** cj009_build · 52022527275（d535cb9）：三库 SHA-256 见 c2 打包步骤。check_exports failures 0，verify_claude.py --device 缺失 0，libGPTCompat16 导出 6,067 项。对 ch007、ci011、ce030、cb040、os016_finalbuild 的双亲比较均为 removed 0、new traps 0。
- **补丁映像**：本地按打包步骤执行到 make_ipa.ps1 之前（`.ci/local/c2-20261227081302`），四个映像摘要和四份报告一致，`program_header.py` 输出 143 条 / 16,256 字节（上限 16,384）。verify_claude.py --main 通过。
- **下限**：os16_floor.py（16.4 → 16.2，os004_scan 清单，libSystem 表取 cj008/cj007 的 os 组，各 211 行、末行 DONE）17,156 项去重导入，unanswered 0、missing_loads 0、lost_strong 0、unexpected_null 0。缺失的弱加载 7 个，与 c1b 相同。16.4 基线 unanswered 0、missing_loads 0，补测强 265、弱 2。
- **宿主** cj010_hosts162 · 52022579090（d535cb9）与 cj011_hosts164 · 52023161452（06fd39b）均成功，各 546/546。os 21、claude 144（claudesystem 23、claude_runtime 16、claudekit 24、claudeui 12、claudeauth 44、claudepreview 7、claudegap 13、claudeocr 5）、c 60、d 85、g 98、h 138。两版 schedule.tsv 记录六组起止，rc 均为 0，libSystem 各 211 行。
- **进程内探针** cj012_probes162 · 52026316860 与 cj013_probes164 · 52027789985（a6df7f0）均成功：chat、empty、values、views、rows、cursor、query、plot、web、load 十个进程都为 DONE fail=0，共 205 次 PASS，无 FAIL，原应用组保留。
- **应用** cj014_app162 · 52027835435 与 cj015_app164 · 52029544835（a6df7f0）均成功，原应用组保留。welcome 启动后进程存活，截图为欢迎页；cycle 前后台切换前后为同一进程，scene 3/3、claudechat 7/7，最终截图为欢迎页；bare 60 秒进程存活。三例均无崩溃或 trap 记录，0 failed checks。
- **离线**：`python -m unittest gpt.test_*` 62 项，59 项通过，3 项跳过（缺少本地 build 产物或链接别名清单）。

### 仍未验证

没有账号，没有执行真实登录、已登录列表或聊天 body（ChatViewContent、ChatView、ChatListView 需要 AccountSession 和 MembershipStoring 等不可选依赖，见 claude_chat_i.md）、发送、网络流式回复、附件上传、语音、设置或登录状态恢复。系统浏览器、真实重定向链、提供方嵌入策略、TrollStore 安装后的签名权限、关联域名和钥匙串均未验证。模拟器不能证明手机内核的程序头限制或设备共享缓存。

### 先前结果与负结果

- GPT 中间运行：ci001（d4f0266）、ci003（602980a）、ci004（6b11248）的 16.2/16.4 探针失败于 chart-tuple、row-iteration 和 swift24 的 inactive、invalid、popup、refused 等用例。ci006（cb61e5f）的 window24/32.invalid 与 row-iteration 失败，ci008（58892da）的 cursor-step 失败。原因与修正见 claude_web_i.md、claude_query_i.md。cf5c70f 的 ci011–ci017 全部成功：16.2/16.4 宿主各 528/528，探针各 10 个进程 DONE fail=0。
- Opus：cj001/cj002（6980242）编译失败，`withTaskCancellationHandler` 需显式 isolation 参数，测试辅助函数需 MainActor。cj004（8ad6770）三项失败：claudesystem ocr.empty（1×1 图像使 Vision 报错，改为空结果）、claudeocr ocr.rotated（两种四分之一转向都能识别，改为至少一种）、url.system.control 返回 −10（固定路径找不到系统库）。cj006（47edbe9，16.2 claude 组）、cj007（47edbe9，16.4 全宿主，546/547）、cj008（3926e82，16.2 全宿主，546/547）唯一失败都是 url.system.control：按地址传 self 和直接传 NSURL 引用，系统取值函数在子进程中都以 SIGSEGV/SIGBUS 结束（16.2 两种传参的信号序列相同，但两者的 swift_self 标记均被编译器忽略，不能据此排除传参问题），URL 大小为 8 字节。该探针在 d535cb9 删除，url.missing 只检查本库实现。
- `gpt/verify_hdr.py` 逐字节对照 c1，只适用于 c1b。c2 的 MAIN 另有 GPT 在 d4f0266 加入的 0x7580 参数包缓存（tools/claude_packs.py 第 119 行）、ClaudeAskCard 三处补丁和六个 URL 改绑，因此其 layout 检查在 c2 上报 "pack area" 属预期。c2 以 program_header.py、四份报告逐行一致、四个映像摘要和 verify_claude.py --main 为准。

### 合并提示

共享改动会影响同库的 ChatGPT profile：ClaudeLocalAuth.m（iOS 18 以下的 LAContext 保护）、ClassNames16.c（iOS 17 以下的泛型类命名钩子）、URLParts16.swift（库内导出六个 Foundation 同名函数，只有表内改绑的映像使用，库内自身调用也会使用）、ClaudeMedia.swift 新增 Vision 依赖。Claude 专用为 genuine_MAIN.tsv、report_MAIN.txt、gpt/claude_classification.tsv 六行、gpt/verify_claude.py、tools/os16_hosts.sh 的 claude 组。

### 中文小结

现在欢迎页之外已测：真实应用进程内的参数包冷启动双顺序、28 个名称与值操作、八组查询的零行和单行解码、真实叶子视图 body、本地消息行挂载与增量 Markdown、前后台切换；Web 登录窗口 42 种离线替身（拒绝、无效、迟到、仅响应、同文档、弹窗、滑动关闭、场景断开、释放与单次回复）；受限预览占位；图表；系统文字识别；LAContext 策略 3/4；六个 URL 取值的缺失部分；泛型类命名；只在 updateUIView 读取的桥；Task.startOnMainActor 恰好执行一次。16.2 与 16.4 宿主各 546/546，探针各 10 个进程无失败，欢迎页、前后台、裸跑通过。

没有账号仍无法测试：真实登录与回调、登录后的会话列表和聊天页面、发送与流式回复、附件、语音、设置、登录状态恢复，以及 TrollStore 安装后的签名权限、关联域名、钥匙串和真机程序头限制。

登录建议：原来用 Google 的账号先点 Continue with Google；Apple 账号用系统原生 Apple 面板；邮箱登录时在应用内输入邮件里的验证码，不要依赖邮件链接。只能外部 SSO 的账号目前没有可靠路径。c2 最低 16.2，16.0/16.1 等 wip/int 完成后另出构建。

## JOB H · iOS 16 系统认证兼容

设备库 **ch007_device · 51967760093**，验证代码 `627e1a12dc0122edcf4bf072e2f865d043f1a77c`，基于 JOB E 的 e2bf0c4。**设备包请以本节和[构建命令及三库摘要](gpt/claude_package.md)为准。** JOB E 复核第 3 项中直接返回不支持或取消的入口已替换。后续章节保留旧数据和当时的结论。仅验证此版本的离线兼容行为和未登录应用启动。没有生成设备包、签名、实机安装或进行任何登录，无法据此确认提供方接受请求、收到真实授权凭据或进入登录后页面。

### 所有者可试的路线

**优先选择与原账号相同的 Google 登录或原生 Apple 登录。** Google SDK 在这份主程序里使用旧式系统会话，原包的回调 scheme 与客户端标识按点逆序一致。若 Apple 弹出系统原生授权面板，它也不依赖新增网页回调。两者都有 iOS 16 原生入口。Google 另有网页路由，Apple 也有浏览器分支。应用运行时才决定实际采用哪个实现，不能承诺按钮一定进入原生分支。邮箱链接可作为备选，取决于账户是否开放及关联域名是否能把链接交还应用。未证实所有邮件登录都需要打开本次适配的浏览器会话。

- SSO 若采用应用内生产 HTTPS 回调，只有网页允许在内嵌 WebKit 中完成并导航至指定主机和路径时才有望成功。要求系统浏览器、企业指定浏览器、跨应用认证、弹窗或共享 Safari 登录状态的路径不保证可用。提供方拒绝内嵌页面时应按应用提供的其他方式登录。SSO 另有受应用条件控制的第二次会话，回调由响应决定，不能假设它必然发生。
- Apple 的浏览器分支还可能需要同源首个请求的额外字段以及包含片段的回调。若入口为许可范围以外的第三方起始主机，将拒绝启动。尚未证实提供方允许该页面或系统一定保留全部片段。没有修改 User-Agent、放宽信任校验或模拟任何服务响应。
- 系统平台通行密钥和安全密钥的普通断言有对应请求。iOS 16 没有 PRF，依赖 PRF 的保存登录秘密不可用。有排除列表且旧系统不能实施它时，注册也不可用。请使用账号原有的其他方式。重签时需另验原有 Apple 登录、关联域名、钥匙串和应用组配置。没有改动配置文件或增加权限。

### 实现与边界

各处调用地址、静态常量、偏好位、Header、错误标签和结果消费者见[入口审计](gpt/claude_auth_routes.md)。仅对该版本作推断。没有点击登录、读取账号或保存凭据，没有访问提供方进行验证。未针对原应用自身的后台通信抓包。所有真实成功结果都必须由用户和系统提供。

1. 自定义 scheme 的新式 ObjC 初始化器经系统旧初始化器创建原生 ASWebAuthenticationSession。原件已有的旧初始化器调用不改写。SwiftUI 两个重载从当前前台场景选取有效的主窗口，保持临时浏览偏好，缺窗口则返回展示错误。ObjC 调用保留原调用者设置的提供者。系统错误原样传递，用户取消为 canceledLogin，任务取消主动取消底层请求并以 CancellationError 完成。先移出一次性回复，再清委托或处理迟到事件。没有后台模拟成功。具体错误映射见下表。
2. 16.x 的旧式 scheme 参数无法表达 HTTPS 主机和路径。没有将通用 https 或缺省 scheme 当作成功条件，也没有接管应用的通用链接分发。仅为生产应用明确请求的 claude.ai 和 /sso-callback/ios 提供前台非持久 WKWebView。原件的路径不带开头斜杠，构造时补齐。会话展示当前主机并可取消。只认 HTTPS 顶层导航的精确主机、默认端口和逐字编码路径，拒绝用户信息和近似路径。匹配时将原 URL 直接交回应用。iframe 和无关跳转不能单独完成会话。此方式不要求完成通用链接交接，也没有 17.4 系统浏览器提供的域名归属验证。兼容范围由应用身份、审核过的回调、初始地址与同源字段检查限定。页面不共享 Safari 的浏览资料，即使请求共享偏好也使用非持久存储。没有脚本注入、网页内容读取或 Cookie 提取。
3. 原生会话仅在对象实现 setAdditionalHeaderFields: 时转发。无该能力且请求含字段时返回不支持。WebKit 只接受 claude.ai、auth.claude.com、applinks.claude.ai 为起始主机。非空额外字段只接受应用同源初次请求的 X-Claude-Apple-State，不主动加到后续跳转。导航请求中若仍携带该字段且目标跨源则拒绝。未用真实重定向链验证网络栈。无法识别的回调、非法参数或窗口问题走失败分支，具体错误界面由应用决定。
4. SwiftUI AuthorizationController 的单项、多项和可选的请求选项交给系统 ASAuthorizationController。委托按系统返回类区分 password、appleID、passkeyAssertion、passkeyRegistration、securityKeyAssertion、securityKeyRegistration，原对象直接交还。平台 PRF 输入不交给系统，不写入样本秘密。请求过检测且取得注册结果时 isSupported 为 false，普通未请求时 nil。断言输出为 nil。Claude 专用的旧系统排除条件检查仅保存是否阻止请求这一布尔量。原生有 setter 时保留原行为，缺失且列表非空时返回 notHandled。
5. 只读参考了 Encore-Lite af53e2a 的 WebSignIn.swift 中环境值、展示窗口、保活和结果分类的思路。该示例不能让 16.x 的旧初始化器识别 HTTPS 回调。本次会话、委托、取消、验证与测试独立编写。未运行或复制 GPL 源代码。另见[参数包差距与可达性](gpt/claude_pack_review.md)，逐项对照 packs.cpp 和 swift-runtime.md 第 11 节。本版没有新增参数包补丁。

| 条件 | 交给应用的错误或状态 |
|---|---|
| 用户取消 Web 会话 | ASWebAuthenticationSessionError.canceledLogin (1)，保留系统提供的错误详情。 |
| 无合适的 SwiftUI 窗口 / 系统或 WebKit 拒绝启动 | Web 入口分别为 presentationContextNotProvided (2) 和 presentationContextInvalid (3)。直接 ObjC 入口的初始化失败返回 nil，启动失败返回 NO。 |
| 不支持的回调或额外字段、返回地址不匹配 | SwiftUI 在构造或字段设置阶段返回 CocoaError.featureUnsupported。WebKit 若在启动时拒绝初始请求则按上行处理。没有构造应用自己的 refusedToStart 以强行触发重试。 |
| 系统授权被用户取消 / 不支持的结果类型 | 原样传回系统 ASAuthorizationError.canceled (1001) / invalidResponse (1002)。 |
| 空请求、窗口不明确、无法落实排除列表 | ASAuthorizationError.notHandled (1003)。 |
| Swift 任务取消 | CancellationError。未启动的请求不再启动，进行中的请求取消一次。 |

### 构建、导出与系统依赖

- build.yml 的 build 作业成功，inventory 跳过。libGPTCompat16、libswiftObservation、libswiftSynchronization 的导出数为 6,050、65、32，JOB E 的 6,024、65、32 全保留。逐库比较 JOB B 51934464569、JOB C 51933292647、JOB E 51955787969，丢失导出和旧实现变桩均为 0。总计 1,161 个 F/A 目标无桩，缺失导出 0。仍有 350 个空数据目标。Claude 链接检查统计别名 1,106、直接实现 148、见证表 3、绝对符号 1、空数据 208，意外空值 0。MAIN、GMAPS、BRIDGE、LINK 的 F/A 各 842、20、28、2，均无缺失或陷阱。原 328 校验 failures 0。
- 核对 6 个系统结果对应的本地枚举标签、3 个应用引用的标签别名及认证异步入口，验证测试符号与离线主机名未进入设备库。按打包文档运行到 make_ipa.ps1 之前，三库 SHA-256 通过，四份重新生成的补丁报告与仓库逐行一致。核对 28 处包引用、六组类型与一致性、补丁头和 JSONDecoder 覆盖。当前 Python 离线单测 55 项，52 项通过，因缺少本地构建目录和链接器别名清单跳过 3 项。下载的设备库另查 328 的 844 个目标全导出且无桩、__swiftImmortalRefCount 绝对值和 ButtonBorderShape 两个导出的同址关系，均符合预期。
- 取 JOB C 51923721241 系统清单，配本次两个宿主的 os/libsystem.tsv。四个应用映像共 14,562 条，设备三库依次 2,282、174、94 条，跨映像去重共 17,111 条。三库的直接重扫均与本次 compat.jsonl.gz 相同。两版各补测强 265、弱 2 处。16.4 和 16.2 未解析强绑定、缺失强加载均为 0。16.2 仍有 12 个弱加载缺失，兼容层弱空值 504，保留描述符 26、默认实现 2。
- 对照两侧 ObjC 清单与 c 组日志。ForEach、四种 Stack、两项 UIScrollView 私有签名及四种实测规则的布局一致。系统清单两侧未收录 17 个类和 2 个协议，含 ASAuthorizationController、ASWebAuthenticationSession、WKWebView 等。此类记录本身不能证明方法存在或缺失。两项 dlsym 在两侧均为 0，见 JOB E 对应记录。

### 相同代码的运行证据

| 项目 | iOS 16.2 · 20C52 | iOS 16.4 · 20E247 |
|---|---|---|
| 强绑定未解 / 强加载缺口 | 0 / 0 | 0 / 0 |
| 宿主任务 | ch010_hosts162 · 51968564619，原任务失败，ch013_fetch162 取回 | ch011_hosts164 · 51970022987，成功，ch015_fetch164 取回 |
| c / d / g / h | 60 / 85 / 98 / 138 | 60 / 85 / 98 / 138 |
| os | 3 / 8 / 10（单独补测） | 3 / 8 / 10 |
| Claude 原四组 | 16 / 24 / 23 / 12 | 16 / 24 / 23 / 12 |
| claudeauth | 33/33 | 33/33 |
| libSystem | 209/209 | 209/209 |
| 应用进程探针 | ch008_probes162 · 51968109782，40/40 | ch009_probes164 · 51968373650，40/40 |
| 三次独立安装与启动 | ch012_app162 · 51971568583 | ch014_app164 · 51975441362 |
| 欢迎页 63 秒 | PID 9339 | PID 5397 |
| 前后台切换 79 秒 | PID 25660，scene 3/3 | PID 27464，scene 3/3 |
| 裸跑 60 秒 | PID 48432 | PID 51533 |

两版宿主任务都曾超过 relay 的等待期限，取回的是各自原 run。16.4 宿主共 510 项通过。16.2 原任务通过 500 项。os16ui 的 8 项已完成，之后日志有 max_ms=77015，宿主进程仍在，采集中未见 os16intents 启动、结束或逐项结果。不能从该记录确定原因。仅另启缺少的 os16intents，ch016_intents162 · 51976812654（CC_TEST_HOST=1 CC_SELFTEST=os16intents）完成 10/10。16.2 的 510 项按这两次结果合计。

- os 三项为 arc16、os16ui、os16intents。Claude 原四组为 claude_runtime、claudekit、claudesystem、claudeui。另设 claudeauth，逐行比较两版的 33 条认证结果，均一致。10 条是系统授权桥，23 条是 Web 会话。使用宿主中的本地替身，不提交任何账户请求。验证控制器单项、多项、有无 options、取消、重复回复、缺失排除能力、非授权对象和 PRF 缺省值。控制器的成功分支通过静态结果标签与绑定检查，没有生成成功凭据或验证真实成功委托。
- ObjC 两种回调均按实际新初始化器创建对象，以离线回复测试重定向、用户取消、重复回调与释放。SwiftUI 两种回调各验证成功、用户取消、任务中途与预先取消、拒绝启动、错配与空结果。记录确认临时偏好与提供者、任务取消仅向底层传递一次、迟到结果无效、弱引用释放。另核验旧式重载、禁止通配、目标边界和首个请求字段。WebKit 另有独立的真实前台展示，在测试对象上调用 start，移除调用方强引用，由内存 HTML 顶层跳转完成并关闭，拒绝网络访问。两版均记录 web.navigation finished=true。系统浏览器、真实重定向链、真实授权面板与提供方策略不在验证范围内。
- 五个独立应用进程 chat、load、empty、query、plot 分别 10、7、16、2、5 项通过。含新增 authorization-selector，验证精确 MAIN 识别和排除列表 setter 的存在。两个系统的八个查询索引逐一相同，Cards 和内层六项包第 6 至 10 槽的大小与步幅为 1361/1368、920/920、705/712、41/48、289/296，空包全为 0/1。一致性与视图元数据探针没有执行真实对话。
- 16.4 的应用任务也超过 relay 等待期限，ch017_fetchapp164 取回同一 run 的成功结果。两版均保留 1 项原应用组。六次启动未点按，逐一复核 screen.png，均显示插图、标题、Google、Apple 及邮箱入口。启动与末次记录 PID 相同。两次切换按 ready、background、active 记录值 37，重置次数 0。未见崩溃报告或桩命中。两版均报告设置和语音界面各有一项 Metal 3.2 特效不适用于此系统。

### 先前结果与复查

早期 51964959142 编译未通过，之后明确使用 MainActor 隔离。51965584139 在导出检查后未通过 backfill 单测，将私有声明移出受检查的公开补齐文件。51965768383 的 16.2 离线替身完成了当时的 31 项。51966496503 在 16.4 完成 54 项后记录旧组 deadline 失败，缺少内存页结论。随后分离出独立认证组和有界的内存页等待，保留原四组期限。51966650590 是中途通过的设备构建。51967433421 在安装模拟器时报告连接中断 −1005，未执行认证组。最终以表中结果为准。

复核时从工作树根目录用 PowerShell 7 执行。路径指向本工作站的构建及系统清单。应用进程和宿主任务均用 sim.yml、app=claude、taps=none，按表指定 runtime，extra 分别为 `CC_CLAUDE_PROBES=all`、`CC_CLAUDE_RUNS=1`、`CC_TEST_HOST=1 CC_OS_GROUPS=os,claude,c,d,g,h`。

```powershell
$src = 'D:\AI\claudeios\x\Payload\Claude.app'
$o = 'D:\AI\chatgpt\wt_gpto\.ci\results'
$inv = "$o/os004_scan"
$dev = '.ci/results/ch007_device/gptcompat16/iphoneos'
$a = '.ci/results/ch015_fetch164/sim-result'
$b = '.ci/results/ch013_fetch162/sim-result'
python gpt/verify_claude.py --device $dev
python gpt/claude_floor.py --device $dev --parents .ci/results/ce030_device/gptcompat16/iphoneos .ci/results/cb040_device/gptcompat16/iphoneos "$o/os016_finalbuild/gptcompat16/iphoneos"
python tools/os16_floor.py --app claude --bundle $src --compat "$dev/compat.jsonl.gz" --baseline "$inv/os16-16.4/exports.jsonl.gz" --floor "$inv/os16-16.2/exports.jsonl.gz" --libsystem "$a/os/libsystem.tsv" "$b/os/libsystem.tsv"
python tools/os16_floor.py --app claude --bundle $src --compat "$dev/compat.jsonl.gz" --baseline "$inv/os16-16.4/exports.jsonl.gz" --floor "$inv/os16-16.1/exports.jsonl.gz" "$inv/os16-16.0/exports.jsonl.gz"
python tools/os16_objc.py "$inv/os16-16.4/objc.tsv.gz" "$inv/os16-16.2/objc.tsv.gz" $dev --logs "$a/c/stderr.txt" "$b/c/stderr.txt"
```

### 下限与合并后的检查

[逐项差分](gpt/claude_floor_delta.tsv)的 108 行仍与本次 16.0、16.1、16.2 的 lost 行一致。这里仅列相对 16.4 新增的损失。16.0 和 16.1 的清单没有配套使用 libSystem 实测。基线和目标版本都未回答的 265 个宿主转发不算新增损失。

| 系统清单 | Claude 自身新增强符号 / 强加载缺口 | 位置与处理建议 |
|---|---|---|
| 16.1 20B72 | 12 / 0 | 均在 MAIN 的 ActivityKit。包括 Activity.content 的 3 项、end 与 update 的异步指针、request、stale、ActivityContent 初始化、state 的 2 项、Ma 和 Mn。 |
| 16.0 20A360 | 61 / 1 | 均在 MAIN。公开 ActivityKit 路径缺失，57 项符号绑定中 45 项只在其他路径找到。另有 SwiftUI Text.fontDesign、View.fontDesign 和不透明描述符共 3 项，以及 AppIntents.ParameterSummaryWhenCondition 的初始化器。 |

16.0 报表的 lost_strong=62 含 1 个加载项。GMAPS、BRIDGE、LINK 和新增三库均无新丢失的强绑定或加载。16.0 丢失的 46 个弱绑定来自 LINK 2、主兼容库 5 和 Synchronization 39，16.1 与 16.2 为 2、2 和 39。没有将这些弱引用计入强缺口。保持 wip/int 负责的更低版本适配范围不变。合并后需用实际三库及其清单重打补丁、做两侧系统探针与应用回归。这份 16.1 清单不能证明 16.1.1 的设备行为。即使库的 minos 为 16.0，也不要将这个候选包用作 16.1.1 验证版。

### 合并提示

新增 shim/ClaudeAuthorization.m、shim/ClaudeAuthorization.swift、shim/ClaudeWeb.m、shim/ClaudeWeb.swift、shim/ClaudeWebTests.swift。共享文件为 shim/G_Passkey.swift 的可选能力标志、shim/ObjC17.m 的回调构造与初始化安装、shim/T_ObjC.m 的无日志检查，以及 tools/os16_hosts.sh 的附加认证组。原四个 Claude 组及其断言保留。另改 shim/ClaudeFloor.swift、shim/ClaudeServices.swift、shim/ClaudePackTests.h、gpt/verify_claude.py 和 Claude 专项表格与文档。未改系统下限脚本、其他应用的配置、原件、补丁算法、应用资源或打包脚本。

---

以下为 JOB E 和 JOB B 的历史记录。

## 16.2 floor

**JOB E 已完成模拟器和构建核验，可由 lead 制作设备包。** JOB E 基于 395c72d（JOB B 703441b 与 JOB C dbcf775），结果仅适用于 Claude 1.261223.19。末尾保留 JOB B 的构建、P2 和数据缺口数字作历史对照。设备交付以本节和 [打包操作](gpt/claude_package.md) 为准。

### 设备构建与验证范围

设备库来源为 **ce030_device 51955787969**，代码 `fbea98e14aca97ab93c45f2be9c42aba7472c95b`，后续交接文档单独保存。请按[设备包操作](gpt/claude_package.md)核对三库的 SHA-256。未生成 IPA、签名或安装真机。模拟器的系统导出和应用组检查不能证明设备共享缓存、签名权限或容器访问。未操作账户、获取凭据或测试联网功能。用户自行登录、发送消息、打开附件、实际语音和设置工作流均无端到端证据。尤其是使用较新系统授权接口的流程可能直接返回不支持。

| 库 | JOB B 51934464569 | JOB C 51933292647 | JOB E 51955787969 | 双亲丢失导出 | 旧实现变桩 |
|---|---:|---:|---:|---:|---:|
| libGPTCompat16 | 5,345 | 4,750 | 6,024 | 0 | 0 |
| libswiftObservation | 65 | 65 | 65 | 0 | 0 |
| libswiftSynchronization | 22 | 30 | 32 | 0 | 0 |

build.yml 的 build 作业通过，库存扫描作业跳过。合并库 1,161 个函数及异步指针目标全部有实现或降级处理，0 缺失导出，0 陷阱桩。构建日志仍有 350 个数据目标为空。按 Claude 清单另计，1,884 行、1,826 个名称，四份报告的 F/A 数为 842、20、28、2，各自缺失和桩均为 0。链接校验统计为别名 1,106、直接提供 148、见证表 3、绝对符号 1、空数据 208。按应用的弱导入和保留规则检查无意外空值。原 chatgpt328 的 844 个 F/A 均导出且无桩，ButtonBorderShape 的别名与实现同地址。

本地 55 项离线测试中 52 项通过，3 项在缺少 build/iphoneos 时跳过。已直接用下载的设备库独立核对 328 目标、绝对值和别名地址。CI 的构建后单测命令成功，下载资料不含原始 aliases.txt 和逐条单测日志。本地执行打包文档至打包命令前，四份报告与仓库逐行一致。LINK 虽未变更，也使用原件重做并复验。

### 同一代码的运行证据

| 证据 | iOS 16.2 · 20C52 | iOS 16.4 · 20E247 |
|---|---|---|
| c / d / g / h / os | ce032_hosts162 · 51956512537，60 / 85 / 98 / 138 / 21 | ce035_hosts164 · 51960155820，60 / 85 / 98 / 138 / 21 |
| Claude 四组 | 16 / 24 / 23 / 12，宿主总计 477/477 | 16 / 24 / 23 / 12，宿主总计 477/477 |
| libSystem | 209/209 | 209/209 |
| 应用内五组探针 | ce029_conform162 · 51955597878，39/39 | ce031_conform164 · 51956001455，39/39 |
| 三次全新安装 | ce033_app162 · 51956921282，保留原应用组 1 项 | ce034_app164 · 51957328781，保留原应用组 1 项 |
| 欢迎页，63 秒 | PID 11398，末帧完整 | PID 5595，末帧完整 |
| 前后台，79 秒 | PID 29383 不变，scene 3/3 | PID 26396 不变，scene 3/3 |
| 裸跑，60 秒 | PID 53512，末帧完整 | PID 51974，末帧完整 |

三次均无点按。欢迎页使用 cb039 的启动条件，切换使用 cb035 的场景测试，裸跑只设 CC_BARE 与 CC_QUICK。逐一查看两版六张 screen.png，均有欢迎页插图、标题、Google、Apple 及邮箱入口。各组启动 PID 与末次存活记录一致，未发现崩溃报告或桩命中。两次切换均按顺序记录 ready、background、active，数值均为 37，重置次数均为 0。六次运行均记录两个 Metal 3.2 特效包不适用于当前系统。

- c、d、g、h、os 和四个 Claude 组按 fixture_checks.txt 的 DONE 行分组计数，Claude 的四组按 claude_runtime、claudekit、claudesystem、claudeui 排列。额外核对 libSystem 的 209 个名字、Atomic 的 Bool 存储与见证、画笔选择、关闭的订阅管理弹层、活动空序列结束、空白网页配置读回和一次设置回调。网页检查仅创建空白 WebView。
- 两版均在五个独立应用进程取得 39 条 PASS，chat、empty、load、plot、query 各有 DONE fail=0。Cards 和内层 ChatFeatures 的第 6 至 10 槽大小/步幅依次为 1361/1368、920/920、705/712、41/48、289/296，空包都为 0/1。验证两种 ExactlyOne 重取、两个不透明结果、三个动态一致性、三种 Body 以及条件见证的私有存储。三种 Body 为 ChatViewContent、OrganizationNoticePresentation、FeedPresentations。仅请求真实元数据，未调用需要真实状态的视图 getter。
- ClaudeGoogleMapsBridge、ClaudeLinkKitBridge 和 LinkKit 三个框架均 dlopen 成功。Atomic<Bool> 走过应用的最终释放。查询验证一次直接调用及八个压缩名，参数个数 1、2、1、4、5、4、2、3。图表检查四个索引的两条访问路径同一性。未查询真实数据库、运行地图服务、关联外部账户或绘制真实图表。

### 差分和改动

使用 51923721241 的 20E247、20C52 系统清单，先以 51934464569 的旧三库和旧补丁作对照。16.4 有而 16.2 缺的强绑定为 **137 处、95 个名字**。MAIN 95、GMAPS 16、BRIDGE 26、LINK 0。按来源为 libswiftCore 86、SwiftUI 22、_AuthenticationServices_SwiftUI 21、AppIntents 5、CoreFoundation、Foundation 和 libc++ 各 1。初始强加载缺口 0。此外，旧探针在两侧都无法回答 libSystem 的 11 个新名字、13 处绑定。原强数据转弱后有 49 处意外为空。

- 三份 genuine 表增加合计 141 行，其中包含一个主动改绑的 Swift 入口 swift_getWitnessTable。除 137 项原始缺口外，ActivityKit 的 3 项为实例序列及其元数据、一致性，和缺失的静态入口共用同一空序列。LINK 重打后报告无差异。原弱加载规则、动态库安装路径、单一 profile 的六项包处理保留。ARC 家族在 MAIN、BRIDGE、GMAPS、LINK 分别有 44、26、16、0 处，MAIN、BRIDGE 各含 1 处强数据 __swiftImmortalRefCount，设备库核值为绝对符号 0x80000004ffffffff。
- 旧 49 处数据里，48 处改由真实类型、枚举、协议或一致性等导出提供。最后 1 处是 iOS 16 的 JSONDecoder 基类不存在的配置版方法描述符。对 MAIN 的 TapeJSONDecoder 按原始类名、三个 override、相对地址、两个绑定槽和调用指令逐项校验，压缩掉中间的新版覆盖，保留旧 decode 与 init 以及尾指针。唯一 super 查找 +0x16bbb68 直接使用兼容层已有的强 Tj，不向基类方法表填假槽。子类自定义配置解码不保留。校验只适用于该版本。
- [逐项 P2 审核一](gpt/claude_p2_media.tsv) 与 [逐项 P2 审核二](gpt/claude_p2_services.tsv) 分别覆盖 56、34 个目标，名称并集与 cb040 的 84 个 F 和 6 个 A 完全相同。表中分别列出功能、可用性分支、相对 MAIN 的静态位置和行为。XPC 客户端有 iOS 26 分支，未证明所有回调都受它保护。部分 HPKE 入口在 26 检查的旧系统分支仍有引用。未以 SDK 引入版本替代调用点检查。未能排除调用的项均按可能可达处理，连同上述 XPC 路径一起去掉了陷阱。静态分析无法证明每个业务场景何时调用它们。
- 载入层只核对可见安装路径与导出，不模拟系统设备共享缓存、动态加载、弱定义竞争或任意反射。余下 208 个不同的未导出 D 包含有意保留的空描述符。原始弱导入仍可能被未执行的路径使用。全项目既有 37 个描述符仍为空。不能从启动或导出数量推断所有功能可用。

### 16.2 与更低版本

最终的 `ce030_device` 使用 7 个映像、17,043 条按映像与库去重的符号导入。四份原件共 14,562 条导入，三库依次为 2,214、174、94 条。三库直接扫描与本次 compat.jsonl.gz 完全相同。两侧各有 265 个强绑定和 2 个弱绑定由 libSystem 探针回答。16.4 和 16.2 都没有未解析的强绑定或强加载缺口。下表更低版本只以两边都不加宿主探针时的 `lost_strong` 比较，排除两边共同缺少的 265 处宿主转发。未在 16.0 或 16.1 运行应用。

| 相对 16.4 | 新缺强符号绑定 | 新缺强加载 | 缺失项 |
|---|---:|---:|---|
| 16.2 (20C52) | 0 | 0 | unexpected_null 0。保留可空描述符 26 处、默认实现 2 处。 |
| 16.1 (20B72) | 12 | 0 | ActivityKit 的 Activity.content 三项、end 和 update 异步指针、request、stale、ActivityContent 初始化、state 两项及 Ma、Mn。 |
| 16.0 (20A360) | 61 | 1 | 公开 ActivityKit 路径缺失，57 处符号绑定中 45 项只在别处找到。另有 SwiftUI 的 Text 与 View 的 fontDesign 和不透明描述符共 3 项，以及 AppIntents.ParameterSummaryWhenCondition 初始化器。 |

[逐项差分](gpt/claude_floor_delta.tsv)列出相对 16.4 新丢失的强、弱绑定和加载项。S 和 W 表示强和弱，absent 表示未在原路径或其他导出中找到，relocated 表示仅在其他路径发现同名导出，不能据此判定原绑定成功。短横线表示此列未新增缺口。直接复算时对照同一构建的 compat.jsonl.gz 与 51923721241 中各系统的 exports.jsonl.gz，取 tools/os16_floor.py 输出 change 为 lost 的行。下限验证另传两版宿主 os/libsystem.tsv。

16.2 的 lost_weak 为 43。主兼容库 2 处为周期构造与安全区 getter，Synchronization 39 处含 SwiftUI 的原生等宽字体，均有相应可用性分支。LINK 2 处是 presentationBackground 及其不透明描述符。在 LINK +0x2f730 有平台 2 的 16.4.0 检查，+0x2f734 不满足时跳 +0x2faf4，跨过 +0x2f8a8 的调用、+0x2f914 的描述符辅助函数调用与已查四个名称的取址。辅助函数 +0x2fe04 中 +0x2fe54 读取描述符。没有证明所有反射访问都有守卫。其余空弱导入按绑定分别有 504 处兼容库和 43 处其他库，弱加载缺口 12。

### 运行时结构与 ObjC

- Swift 参数包、运行时见证和额外探针见[专项记录](gpt/claude_runtime.md)和下文独立复核表。离线校验 28 处名称、六组具体类型及其一致性、两个 AppWiring 槽、五个关联类型槽、两个不透明结果、泛型头部、条件表和两个新增访问器、四份隔离的泛型描述符和空参数包的一致性。没有为未知应用或新版本提供通用解码器。
- 宿主核对任务组与引用容器单字布局、执行器两字布局、同步和取消、RunSlice 布局、LayoutKey 见证及界面值类型。SwiftUI 的间接输入仍通过反射按字段核实。任务执行器偏好、优先级升级和非复制泛型无法等同较新运行时。二进制只支持实测的参数形状和调用形式。字形布局查询仍为空，绘制沿用系统。系统 ViewDebug 私有遍历继续关闭。
- 参照 [系统探针](docs/os16_objc.md)，直接读取四份原件，539 个类导入、20,401 个不同选择器。两版都枚举到其中 398 个类，另 141 个未在这两次运行时枚举中出现。16.4 和 16.2 分别匹配 5,042、5,041 个选择器，按具体类和父类链分别有 73,332、73,328 个方法组合。四项差异是 JSContext.setInspectable:、LAContext.observers 和 setObservers:、NSURL.fileName。setInspectable: 在 MAIN +0x29b80b8、+0x29b8664 及 LINK +0x6eb04 有引用，WKWebView 和 JSContext 缺少时保留禁止检查的旧默认。其余三项在应用自身的 SentryScope、SentryFrame 等类型中也有同名实现，未证明接收者是系统类，未向系统私有类型全局添加这些选择器。
- 全局仅基线见到的 9 个选择器还包括 all、breadcrumbs、setBreadcrumbs:、pending、pendingPromise、setPendingPromise:、initWithGroupID: 和 credentialID。前七个可在应用自带类型上查到同名实现。credentialID 仅在基线的两个 AKFido 类型中被系统清单命中，未证明应用向它们发送消息。两次系统枚举都未覆盖 WKWebViewConfiguration，不能据此肯定或排除 WebKit 的 SPI。

- 最终三库对照有 71 个类、9 个协议和 755 个选择器候选，无只在 16.2 缺失的同类方法或编码差异。六个类在两侧系统枚举都未出现，包括 HKUnit 和 WKWebView，导入另按符号表核对。两版 25 项 dlsym 探针都缺诊断用 AGGraphCurrentAttributeWasModified 和由兼容层补的 ButtonBorderShape 一致性。两个私有 UIScrollView 方法编码及 ForEach、四类栈布局一致。两次 c 组均选 DynamicBody 的 _container@0、CanvasDisplayList 的 _view@4、PlatformViewChild 与 TimelineView 的 _view@0。未由此推断未执行的规则也一致。

### 已知降级

- 订阅管理使用旧的系统弹层，无法预选订阅组。文件号缺失时返回 nil。16.2 的等宽文本用系统 body 等宽字体。外观和手势继续受旧 SwiftUI 限制，部分弹层配置沿用系统默认。手绘保留笔和标识，工具面板由 iOS 16 管理，上传取消不提供续传数据。
- 图片文字识别返回空数组，两个已查续体有空结果分支。健康授权和统计返回不支持，样本、路线和远程活动更新流为空。努力值仅有配置用无量纲占位，不产生任何读数。未知的健康指标标识仍可能返回 nil。相机硬件事件、可交互小组件、XPC 辅助服务等不可用。扩展及手表不随包发布。
- 系统网页授权和新版授权请求在缺失接口处抛出不支持或取消，PRF 返回不可用。HPKE 相关构造及操作明确失败，不执行密码学操作。由于成套绑定，部分降级也影响 16.4 和较新 16.x。可能影响用户自行使用的授权和受保护数据功能。没有登录、访问凭据、构造身份或验证登录后业务。限定预览存储的 WebKit 兼容只核对配置，不证明实际加载、隔离效果或真机行为。

### 复查入口

从仓库根目录用 PowerShell 7 运行。下方命令使用本工作站的只读清单路径和已回传的构建，不需要访问外部服务。逐个原件的补丁生成与报告比较见[设备包操作](gpt/claude_package.md)。

~~~powershell
$bundle = 'D:/AI/claudeios/x/Payload/Claude.app'
$r = '.ci/results'
$other = 'D:/AI/chatgpt/wt_gpto/.ci/results'
$inv = "$other/os004_scan"
$dev = "$r/ce030_device/gptcompat16/iphoneos"
$a = "$r/ce035_hosts164/sim-result"
$b = "$r/ce032_hosts162/sim-result"
python gpt/claude_floor.py --device $dev --parents "$r/cb040_device/gptcompat16/iphoneos" "$other/os016_finalbuild/gptcompat16/iphoneos"
python tools/os16_floor.py --app claude --bundle $bundle --compat "$dev/compat.jsonl.gz" --baseline "$inv/os16-16.4/exports.jsonl.gz" --floor "$inv/os16-16.2/exports.jsonl.gz" --libsystem "$a/os/libsystem.tsv" "$b/os/libsystem.tsv"
python tools/os16_floor.py --app claude --bundle $bundle --compat "$dev/compat.jsonl.gz" --baseline "$inv/os16-16.4/exports.jsonl.gz" --floor "$inv/os16-16.1/exports.jsonl.gz" "$inv/os16-16.0/exports.jsonl.gz"
python tools/os16_objc.py "$inv/os16-16.4/objc.tsv.gz" "$inv/os16-16.2/objc.tsv.gz" $dev --logs "$a/c/stderr.txt" "$b/c/stderr.txt"
python gpt/claude_floor.py --bundle $bundle --objc "$inv/os16-16.4/objc.tsv.gz" "$inv/os16-16.2/objc.tsv.gz"
~~~

### 构建过程与合并提示

- ce001_union 51936840478 / 9452449 的必要导出检查通过，旧 Claude 主库的 PurchaseIntent.g16_offer getter 和属性描述符却未保留。已恢复这两个导出。ce002_abi 51937261103、ce003_link 51937486687 和 ce004_probe162 51937510976 在编译阶段失败。ce003 指明 _StoreKit_SwiftUI 引入了另一个 Never._IdentifiedView。将原生订阅界面转发放到 Synchronization 后，ce005_device 51937729761 / be09b9b 通过，三库保留双亲全部导出。后续另加 16.4 原生等宽字体转发。
- 共享文件改动为 .github/workflows/build.yml 增加 Claude 单测与设备核验，tools/aliases.py 引入 tools/claude_aliases.py 的补充别名，tools/build.sh 编译单独的一致性，tools/patch_bin.py 在指定配置表下处理解码、参数包和名称池，tools/os16_floor.py 按 profile 排除不打包的框架，tools/os16_hosts.sh 增加 claude 组，tools/os16_libsystem.txt 增补 11 名，shim/G_StoreKit.swift 恢复旧扩展，vendor/Synchronization/SystemPresentation.swift 增加系统转发。合并时保留各方探针、测试和别名的并集。tools/sim_run.sh 新增仅在 Claude 显式传 CC_CLAUDE_RUNS=1 时生效的三次全新安装，前一项失败即停。CC_CLAUDE_PROBES=all 分进程检查五组应用元数据与加载。另核对模拟器原件与重签后组列表，日志只写数量。shim/T_SceneCycle.swift 延长观察至实际恢复并读回状态，shim/runtime.s 分派两个 opaque 入口，shim/Metal16.m 识别顶层 Claude 资源，shim/ObjC17.m 对无法表达的回调返回不支持。未改其他应用的报告、sim.yml、sim_bundle.sh、make_ipa.ps1、compat_plist.py 或 symkind.py。
- 设备库构建采用 Swift 5 语言模式，仍有 Job 过时、Never 的 ShapeStyle 可用性及跨模块一致性警告。UUID 和 Never 的一致性只针对旧运行时，未验证更高系统的重复声明处理。

### 独立复核处置

复核针对 703441b 与 51934464569。对照原件、旧桩及本次补丁后映像，以下编号与 review_claude 对应。相对地址默认属于 MAIN。已证实的是指令、导出和类型布局。未运行登录后场景，不能把静态风险写成已观测到的设备崩溃。

| 编号 | 复核结果与改动 | 仍有限制 |
|---|---|---|
| 1 | +0x5a6964 在 Optional 构造之前向 Cards 取槽 7。内层五个带 Qp 的槽存在，改为按特化创建 Item、两种 TupleView、Action、Destination 并配套三个一致性。分别处理两个不透明结果。详见[布局和地址](gpt/claude_runtime.md)。 | 只解析类型，不伪造 ChatModel 调用实例 getter，未渲染聊天。 |
| 2 | 复现 95+16+26 个强导入差异，另补齐 libSystem 探针。四份报告由原件重新生成。 | 导出清单针对模拟器。设备 dyld 和签名仍需另验。 |
| 3 | 两个异步调用最终使用同一函数与 Tu，旧版均为桩。已换成明确的系统不支持错误。旧 ObjC 入口不再以空 scheme 代替 HTTPS 约束，+0x1e1c1bc 有 start 失败分支。 | **浏览器授权可能不可用**。未实现登录、模拟身份或验证任何入口。 |
| 4 | 修正 +0x425ef50、+0x4233dfc、+0x425f138 和两条条件一致性，重定位 1+4 个见证与两个类覆盖。查询的第 24 字为父类所需的输出，第 25、26 字保留数组，第 27 字存计数。对 8 条查询名称改用标量或元组。 | 观测参数数量为 1–5。未读写应用数据库，未验证分页请求或实际行。 |
| 5 | 两个 Body 引用及关联不透明底层共用的名称确含空包。两处原位名称与四条索引记录调用独立的零项特化，保留六项实例。 | 未操作组织切换器、项目详情或图库。 |
| 6 | +0x29964d0 工厂涉及四桩，HTML、SVG 与本地预览可进入。对有此限制的非持久数据存储设空网络主机集合，创建前和创建后均读取配置。无法确认限制时拒绝创建。 | 未加载页面或发起网络请求。无法确认所有设备的 SPI 或上层是否能处理创建失败。 |
| 7 | +0x259eaec 要求分配型 tcfC。除修复旧桩和缺失类外，查出 ce009 误配实例 tcfc。现有独立分配入口及设备导出断言。保留系统 PKToolPicker 与旧式画笔。 | 未实际涂写或上传。 |
| 8 | +0x1bcdf38 早于 +0x1bcdf5c 的绑定读取。管理弹层及 FQOMQ 均指向旧版无组实现。 | 不能预选组，未打开商店。 |
| 9 | +0x57e4c4 获取更新序列，不要求已有活动。静态和实例入口都提供无事件的结束序列。 | 未验证账户调度器，不支持远程启动。 |
| 10 | +0x16616cc 取的第 3 字原为字段偏移。AtomicVMn 现为受约束的 CCAtomicStorage，头部为 1/1/2/0，Bool 按 UInt8 编解码。旧导出继续服务独立的引用布局。 | 不承诺任意不可复制存储类型。 |
| 11 | +0x2dce5d0 缺失类会导致等待。设置辅助类在主队列一次返回 NSFeatureUnsupportedError。 | 不打开系统设置。 |
| 12 | 两个 Claude 顶层着色器包的目标为 iOS 18、Metal 3.2。Metal16 已扫描实际目录，现有普通内容和无特效路径保留。 | 没有修改资源、伪降版本或验证真实音频。语音动画及设置波纹可能消失。 |
| 13 | 旧 CCChartTuple 本身仍含参数包。Claude 的 25 个索引名称及 1 个捕获名使用普通元组参数，原 4 个 BuilderTuple 导出保留，新增 CCPlot 与 3 个无条件一致性。 | 图表标记和轴可为空。未证实普通聊天必经图表。 |
| 14 | 余下 81 项逐个与旧桩比对。Vision 21、HealthKit 21、CryptoKit 13、libswiftXPC 9、WidgetKit 8、AppIntents 3、AuthenticationServices 5、LocalAuthentication 1。另 9 项对应上表 3、6、7、8、9。 | 功能、局部版本检查及替代行为按两份 TSV 列出。不能从局部缺少版本检查推断所有外层调用。 |

另核对压缩名称池 96,924 条，37 条转换，96,887 条原样保留。布局守卫检查输入名称摘要、访问器、绑定槽、形状、覆盖和引用偏移，异常即停止补丁。绝对偏移仅适用本应用版本和薄 arm64 切片。保留的反射字段、捕获名、LINK 的 FinanceKit 谓词以及其他运行时内部解析不在通用保证内。未推断新系统的隔离语义能在旧 Swift 中等价实现。

### 复核期间的对照与失败

- 第一轮应用进程均未点按。16.2 的 ce010_app162 51939958287 / 9f1458f 三次安装 PID 10245、28961、53706，末帧均为完整欢迎页，场景 3/3 及 ready、background、active 均为 37、0 次重置。16.4 的 ce011_app164 51941870107 / f6bea27 首次 PID 9814 显示欢迎页。第二次 PID 30399 切换前后相同，末帧也为欢迎页，场景基础自测 3/3，生命周期文件仅有 ready、background，缺 active，整项失败。该轮未运行第三项。系统日志 11:59:23.390 启动场景测试，12:00:01.739 进入后台，12:00:08.781 恢复 active。没有证据显示测试状态丢失，也未记录此前观察器实际移除时间。旧实现会在 ready 之后固定 38 秒移除观察器。现改为观察到后台及随后激活、延迟 1 秒读回后清理，另有 180 秒兜底。原检查仍要求按序读到 37 且重置为 0。
- ce012_abi 51944161585 / 16ba595 完成 Atomic 约束和画笔分配入口检查。ce013_device 51944824704 / 2bcb8f2 三库保留双亲，合并 1,161 项 F/A 无桩，空包与查询仍在验证。
- ce014_packs162 51944844461 / 2aba0d6、ce015_packs164 51945112262 / 719051f 整体失败。两版 Cards 与 ChatFeatures 五项、两个 opaque、ChatViewContent.Body 以及三个可选映像加载、Atomic 最终释放和四个图表元数据均通过。空包停在 Item 和两个视图的构造阶段。前者查询直接和索引都通过，后者查询没有输出。后续另修正 Tagged 的条件协议要求为 QueryBindable。
- ce017_void162 51946754429、ce018_void164 51946771134 / 4b18045 引入并复现启动回归。+0xd6458 取得空元组，+0xd6470 取布局时有访问 0x340 的 SIGSEGV。对照 +0x27758、+0x27e08，Swift 空元组元数据在符号地址后 8 字节。ce019_shapes162 51948260027 / 295cf8a 用系统返回值确认了地址点。聊天、加载、查询及图表组通过，空包仍失败。all_crashes.txt 显示 +0x425ef50 的零项 Item 在 libswiftCore 的 _swift_getGenericMetadata+1036 访问 0，日志未到完成函数的元组分支。后续撤销对 swift_getTupleTypeMetadata 的全局改绑。
- 复核前宿主 ce007_hosts162 51938060788 和 ce008_hosts164 51938087311 / ad4b622 各 475/475。扩充后的 16.2 ce016_hosts162 51945617803 / 6a6d87a 和 16.4 ce020_hosts164 51948276671 / 295cf8a 各 477/477。相关断言包括真实画笔选择、关闭的订阅修饰器、无事件更新流、空白 WKWebView 配置读回和一次设置错误回调。首轮结果保留作定位依据。
- ce021_cache162 51950185300 和 ce022_cache164 51950202818 / f6b0235 只改空包首键，均在 _swift_getGenericMetadata 访问 0x6。ce023_keys162 51951858266 和 ce025_keys164 51952678901 / 320f00c 同时改变两个长度的键，分配时恢复实参。结果均在启动时 Claude +0x31d5ac 调 swift_checkMetadataState 后访问 0x6。该次 ce024_device 51952496716 虽然保留了全部双亲导出，不能使用。最终撤销 swift_allocateGenericValueMetadata 改绑，缓存和实例都保留原始长度。
- ce027_split162 51953814813 / 3f0eb9f 给零项和六项 Action 独立缓存。聊天、加载、查询、图表通过，空包三项缓存、两个直接名称与索引名称同一性、五项关联类型通过。此时 OrganizationNoticePresentation.Body 仍然中止，报 subject type x does not conform to protocol ChatFeature。此前两组 ExactlyOne 都给出 705/712，分开后 Action 为 705/712，Destination 为 41/48。原来的自检未检查两组是否混用缓存，现增加数组与类型同一性和再次访问的断言。
- ce028_split164 51954245941 / a6c699a 在 16.4 同样通过聊天、加载、查询、图表和空包五项，组织提示的 Body 报同一错误。随后补上空包 ChatFeature 一致性的独立相对记录及登记，探针增加三项动态一致性和两项外层名称检查。
- 320f00c 的 ce026_finalhost162 51952753760 整项失败。c、d、g、h、Claude 合计 456 项通过，libSystem 209/209。os 组未到场景，找不到进程，三个自测无 DONE。日志有 FBSOpenApplicationServiceErrorDomain code 4，没有足够证据确定原因。该轮不计作 os 通过。

---

# JOB B · 历史记录

# Claude 1.261223.19 · iOS 16.6.1 交接

**交付结论**　Claude 1.261223.19 在 iOS 16.4 模拟器全新安装后显示正常未登录欢迎页，另一次启动完成前后台切换。三次正常欢迎页运行均未见崩溃或 trap。设备构建为 `cb040_device`（51934464569，8e78c5e）。[由 lead 执行设备打包](gpt/claude_package.md)。未制作 IPA，未验证 iPhone XS Max 上的 16.6.1、登录、登录后界面及可选功能。

- 与设备构建同源的首屏证据为 `cb039_welcome` 51934448195。前两次为 `cb034_welcome` 51931213359 和 `cb035_welcome_cycle` 51931951190。截图及日志保留在本地 `.ci/results/<请求>/sim-result/`，不进入仓库。
- 同一设备库覆盖本分支 Claude 与 ChatGPT 328 的 9 份报告。Claude 37 项 P0 和 168 项 P1 都有真实导出，仍有 90 个 P2 陷阱和 257 个不同的未导出数据目标。不要由首屏通过推断整个应用可用。合并其他 profile 后需用更新的报告并集重验。
- 交接优先看文末的未登录对照、共享改动与设备交付。以下按阶段记录，旧构建中的缺口与阻塞已保留供复查。

## Phase 1 · 基线记录

分支 `wip/gpt-claude` 从 s13 的 `9a9b704` 起步。第一阶段只运行了独立测试宿主，没有运行 Claude，没有验证首屏、应用进程的 ABI 或 iPhone XS Max。没有处理登录、凭据或设备证明，没有联系厂商服务。后续验证见下文。

- [profile](apps/claude/app.env) 和 [补丁输入及报告](apps/claude/data/) 保留主程序和三个框架。工作副本在本地忽略目录 `.ci/local/`，原件在树外。不要把工作副本、IPA、资源或 CI 二进制放进提交。
- [全应用调查](gpt/claude_survey.md) 包含启动顺序、各缺失库的版本分支、绑定、同名类型和 ABI 检查。[运行时](gpt/claude_runtime.md) 补充见证表与并发，[系统配置与 ObjC](gpt/claude_kit.md) 补充资源、清单和选择器证据。
- [逐符号分类](gpt/claude_classification.tsv) 从 1,724 个原始缺失绑定（1,196 强、528 弱）和 18 个主动改绑得到 1,742 行、1,726 个不同名字。已有支持 762，旧实现待别名 70，新增 P0/P1/P2/P3 分别为 36/168/272/373，留空 54，改走 Darwin 7。MAIN 原始缺失与 s13 导出重合 716，其中 errno、stderr 转为系统重定位，714 仍列 s13。原始另 290 个 relocated 不重复计入。
- 本地用原工具打补丁后复查 14,562 项导入，名称、库序号指向和强弱均符合预期。以 16.5 tbd 离线复查绝对路径导入未见剩余缺口。@rpath、加载命令、系统实际版本差异需另查。报告按名称合并有 733 F、27 A、607 D。

## 一套库中的新增实现

| 文件（均在 shim/） | 做了什么 | 降级或未验证项 |
|---|---|---|
| ClaudeRuntime.swift、.c、.s、ClaudeRuntimeSync.c | Swift 任务与执行器、异步序列、原子引用、地址等待与唤醒 | 仅按实际观察到的布局和调用形式适配。未复现任意非可复制泛型、执行器调度保证或跨进程等待。 |
| ClaudeKit.swift、.m | 配置版 JSON 解码、日期与标量、系统常量、UIKit、无障碍和硬件可用性 | 未验证解码器子类派发，日期边界和帧时序近似。只写日历请求返回不支持。 |
| ClaudeSystem.swift | WidgetCenter 当前配置、空控件、AppIntents 描述与失败路径、选择器模式、相机硬件事件 | 保留普通照片选择器，不触发硬件事件。只在有系统支持的路径查询，远程启动信息返回 nil。 |
| ClaudeUIView.swift、ClaudeUIText.swift、ClaudeUIGraphics.swift | 列表间距和环境、控件样式、图形、文本、日期与呈现 | 文本由系统绘制，自定义布局为空，s13 Run.Element 与 SDK RunSlice 不同。时间取快照，网格渐变退为线性，录屏状态不订阅变化。 |

另附四个 T_Claude*.swift 自测。第一阶段只在 `tools/aliases.py` 末段追加映射，未改原 shim、构建工具、工作流或旧数据。已有 Section 跨库构造、Observation 桥、LazyState、延迟窗口和 onChange 继续共用 s13 实现。没有因为静态出现符号就改动已有路径。

## 已见的 relay 回执

| 请求 | run / commit | 实际结果 |
|---|---|---|
| cb001_build | 51914906746 / c52265e | 首次编译失败，AutomaticControlGroupStyle 的构造器不可见，改为 .automatic。 |
| cb002_host | 51915112798 / b829795 | iOS 16.4 独立宿主初版 44/44。 |
| cb003_build | 51915131363 / 8e01327 | 设备库编译成功。 |
| cb004_host | 51915636237 / 482d57f | 扩充版四份 DONE 合计 53/53，fixture_checks 失败 0。running.txt 为 org.compat16.fixture，截图为 Local component tests。 |
| cb005_build | 51915910972 / 70e8f0c | 同一套源码，和 cb004 之间只改状态。设备库 4,981 个导出，相对 s13 新增 449、丢失 0。构建读取旧 ChatGPT 报告，758 F/A、0 桩、0 缺失导出。missing_data.txt 仍为旧集合 238 项。 |

cb004 的环境为 `CC_TEST_HOST=1` 和 `CC_SELFTEST=claudesystem,claude_runtime,claudekit,claudeui`。四项依次为 7/7、16/16、20/20、10/10。测试直接调用兼容实现。SDK 构建保留 Job 过时和 enqueue 重载等警告。宿主通过不证明链接别名、真实业务流或硬件行为。

### 合并前负结果与复查方法

以下两条命令记录第一阶段时的检查。旧构建缺少 Claude 别名，第二条当时退出 1。后来增加了主动改绑，当前复核请使用文末的最终构建和检查命令。

```text
python gpt/verify_claude.py
python gpt/verify_claude.py --device .ci/results/cb005_build/gptcompat16/iphoneos
```

第一条已通过，核对四套表、报告、分类和 Atomic 路由。第二条实测缺 344 个不同的必要导出，其中 248 F、12 A，另有 84 个属于其余必要项。必要集合取全部 F/A、所有 P0/P1、ALIAS、s13 以及 direct 的并集。当前无关键桩、无意外覆盖 NULL。Phase 2 已扩展检查器，复读实际设备库及别名。D 中允许空的弱地址需要逐项判断，不能按统一函数桩处理。

204 个新增 P0/P1 绑定中，27 个直接命中，165 个仅有本地预配对，1 个 Text.LayoutKey 的 PreferenceKey WP 待由 Mc 解析，6 个数据和 5 个函数或异步入口未被本地解名工具配对。优先看 TaskExecutor、withTaskExecutorPreference、AsyncDropFirstSequence.Iterator.next 和 Tu。P2 有 90 个未配对 F/A，不能把有导出等同于可以执行。P3 的局部检查和同族推断不能证明所有访问都受保护。

## Phase 2 · 联合构建与补丁

Profiles 于 `398fd64` 合并。以下结果取代第一阶段的阻塞和预配对结论。第一阶段原始报告与 cb005 的 344 个缺口只用于对比。

- `c97be4a` 的 tools/patch_bin.py 补入三个缺失的 Swift 库路径。四份原件经同一补丁流程重做，只有 MAIN 的报告多三条弱加载，分别为 libswiftXPC、libswift_math 和 libswift_signal。复读 14,562 个导入和三份随包库，16.5 缓存中没有剩余绝对路径强导入缺口。GMAPS 强加载的 GLKit 未列入该缓存。
- `75ae01e` 用 apps/claude/app.env 的 VERSION 校验原件。tools/app_profile.py 验证可选配置。tools/sim_bundle.sh、tools/sim_run.sh、tools/make_ipa.ps1 和 tools/compat_plist.py 共用剔除、最低版本和隐私文案规则，保留 Claude 的文档共享设置。没有修改其他应用的数据。
- `e8815e8` 的 shim/Tabs18.swift 给 TypographicBounds、DrawingOptions 补 @frozen。保留旧的整数下标导出，实际 Collection 见证改走 ClaudeUIText.swift 的 RunSlice。直接复读 __swift5_assocty，51917579094 在 +0xefb44 仍为 Int 和 Slice<Run>，51917991298 在 +0xf039c 的 Element 和 SubSequence 均为 RunSlice，RunSlice 自身 +0xef6dc 同样正确。保留原生文本绘制和空布局，未实现字形遍历。

### 设备构建证据

| 请求 | run | 结果 |
|---|---|---|
| cb007_build | 51917579094 | 首次合并 9 份报告，1,053 个 F/A 中 963 个真实实现、90 个桩，缺失导出 0。328 基线检查通过。 |
| cb010_build，cb011_fetch | 51917991298 | 中继第一次取件出现 PermissionError。用同一 run 重取确认构建成功，未算作两次。修正 RunSlice 后原有导出丢失 0。 |
| cb009_host | 51917922564 | Swift 6.1.2 对自测 emptySlice 的双重泛型约束报 Malformed rewrite rule。0a96841 分开核对类型，未降低断言。 |

`python gpt/verify_claude.py --device .ci/results/cb011_fetch/gptcompat16/iphoneos` 从 pass0、最终库、compile.txt、stubs.s 及导出清单交叉复查。按映像的 F/A 目标为 MAIN 760、GMAPS 4、BRIDGE 3、LINK 2，缺失均为 0。合并 Claude 同名目标后 934 个别名的源和目标同节同址，83 个 pass0 直出，3 个 WP 缓冲区有 Mc 来源，90 个 P2 桩，257 个 D 保持未导出。21 个有实现的 Tu 记录指向对应函数，帧大小非零。P0/P1、ALIAS 均无缺失、无桩。所列 NULL 无意外导出。另以 `python gpt/check_exports.py` 复核固定 328 基线。

**已知功能边界。** 90 个桩全在 MAIN，含 84 F 与 6 A。按库归属为 HealthKit 和 Vision 各 21，CryptoKit 13，libswiftXPC 9，WidgetKit 8，AuthenticationServices 5，Network 与 _AppIntents_SwiftUI 各 3，_AuthenticationServices_SwiftUI 2，LocalAuthentication、ActivityKit、PencilKit、_StoreKit_SwiftUI、libswiftWebKit 各 1。若调用仍会 trap。另有 49 个原始强数据引用属于 P2 且补丁后留空。XPC 的一条客户端建连路径实测有 26.0 分支，详见[运行时调查](gpt/claude_runtime.md)。未将其他反射或访问一并视为安全。

## Phase 2 · 启动和回归记录

### 六项参数包

1. `cb008_launch` 51917795420 在系统 16.4 成功启动主进程，进入 Claude +0x8010，随后经 +0x3166954 处的调用路径崩溃。虽然栈中有 ClosedRange.Index，复读 +0x3166ad4 对应的导入实际为 Optional.Ma。传入的类型来自 +0x3ed1f52，225 字节，包含六项 ChatFeatures 变长参数包。不能从这个栈推断 ClosedRange 本身有缺陷。
2. `cb016_pack` 51920119231 的日志到了 instantiate feature tuple，在 checkTransitiveCompleteness 读 0x6，x21 指向 +0x425ef04。六项长度正好为 6。推断旧版把第一个键当成元数据指针。调整 tools/patch_bin.py，仅当 genuine 文件旁有同键 pack 表时才检查相应的泛型结构体。apps/claude/data/pack_MAIN.tsv 选 +0x425eed8 的 ChatFeatures，清除 Swift 5.7 会当作额外参数数目的新标志和参数包类型标记。没有删除五个缓存键。
3. `cb020_shape` 51921853923 记录 complete=1 和两次 +0x3ed1f75 resolved=1。随后系统 swift_getAssociatedTypeWitnessSlowImpl 在取 WiredAppScope:AppWiring 的 Root 时中止，日志为 Node kind 205。系统内部查表不经过应用导入的解名入口。
4. `shim/ClaudePack.c` 复用应用的六个元数据访问器、六个一致性和两个 modifier 见证包。向旧运行时传入已经构造好的 CardsChatFeature 类型。相同实参的直接调用经 swift_getGenericMetadata 共用进程期存储。shim/mangled.c 沿用原有的相对地址重定位和缓存，匹配后将完整的 47 字节类型子表达式替换为泛型参数 x，修正删除的十个替换槽。RootScene 的 AN、A2_、A0_、AY 变为 x、AT、AR、AO。另一条 TupleView 名称的 AfP 变为 AFx。程序入口在 +0x8010 先请求 WiredAppScope 元数据，再于 +0x8030 取 AppWiring 见证。此次在二者之间，将模板 +0x4d21398 中两个带标记的原名分别换成刚解析的 Root 和具体 feature 类型，只在原值完全匹配时写入。

该实现绑定 1.261223.19 的具体映像布局。换版本必须重新核对。主程序 28 处同型六项组合可识别，不覆盖空包、所有 Qp 关联类型或其他泛型参数包。没有替换根视图或应用业务逻辑。tools/sim_run.sh 改用批量 replatform，另支持显式 CC_LAUNCH_ONLY=1 跳过完整统一日志及 SwiftUI 反查，仍采集生命周期、进程输出、崩溃报告、截图和兼容层诊断。

### 增量验证

- `cb012_host` 51918345114 已核对独立宿主四份 DONE 和 fixture_checks，claudesystem 8/8、claude_runtime 16/16、claudekit 20/20、claudeui 12/12，总计 56/56。GLKit 在模拟器可加载，RunSlice 的布局断言和 Text.LayoutKey 的 WP 首指针通过。
- `cb017_build` 51921029849 和 `cb021_build` 51922535176 联合构建通过。自 64831ae 起 MAIN 还强制绑定 swift_getGenericMetadata，故以新数字为准。分类 1,743 行、1,727 个名字，新增 P0 合计 37。MAIN 的 F/A 从 760 增到 761，设备库全部 F/A 共 1,054，964 真实、90 个桩。Claude 934 个别名、84 个直出、3 个 WP 来源，90 个桩和 257 个空数据。逐映像缺失导出仍为 0。
- 复核方法为 `python gpt/verify_claude.py --main .ci/local/MAIN.patched --device .ci/results/cb021_build/gptcompat16/iphoneos`。脚本核对描述符、六组一致性、AppWiring 见证及 28 个具体名称，也检查设备库别名地址、空数据、桩和异步记录。

| 独立宿主 | 请求和 run | 结果 |
|---|---|---|
| c | cb014_c 51919550300，cb022_c 51923194748 | 分别 60/60。 |
| d | cb015_d 51919817891，cb023_d 51923212897 | 分别 85/85，含 safety 24 项。 |
| g | cb013_g 51918457845 | 6 项失败。obspressure 仅完成两次慢渲染，快写显示 8/12，burst 末值 170，两套检查超过 8 秒。tabdescriptor 的别名、解析和挂载均通过。 |
| g | cb018_g 51921142487 | 原顺序和阈值 98/98。慢渲染 18 次，快写 12/12，burst 末值 180、held=0。第一次失败的原因未证实。 |
| h | cb019_h 51921262507 | 138/138，obsonce 65、onchange17 27、codexfocus 46。 |

每组均以 `CC_TEST_HOST=1` 运行，按各自 fixture_checks 和 DONE 核对，未跨运行累计。c、d 末次运行在 528044d，g、h 在 85f2451。与 8e78c5e 对照，后续 shim 变更包括 Claude 映像特定处理、模拟器诊断、Metal 性能查询及无障碍参数类型和对应 Claude 自测。没有将不同提交的回执视为同一次最终构建测试。

### 主程序到达未登录界面

- cb024_root 51924047146，提交 351f1cd，iOS 16.4。使用原始声明精简的模拟器签名、CC_BARE=1、CC_QUICK=1、CC_LAUNCH_ONLY=1、无点击。等待参数为 41 秒。stderr 记录 AppWiring root=1 feature=1。running.txt 确认进程存活，checks.txt 为 0 项失败，未发现崩溃摘要或缺少 API 的 trap。最终截图为 Couldn’t load、Try again 和重新登录入口。仅证明可渲染错误页，未据此判定正常欢迎页到达。系统记录首次 Keychain 状态 -34018，单凭这一项不能确定页面原因。
- cb025_build 51924478745，提交 90acc1c。对应 AppWiring 修复的设备构建已用 verify_claude.py 和 check_exports.py 复核。934 个别名、84 个直出、3 个 WP 来源及剩余桩和未导出数据计数同 cb021。MAIN 761、GMAPS 4、BRIDGE 3、LINK 2 个 F/A 均无缺失。

### 未登录页面和诊断对照

| 请求 | run | 观察 |
|---|---|---|
| cb026_groups、cb028_containers | 51925661799、51925721758 | 在模拟器上同时保留原包应用组、钥匙串组，前者还保留应用与团队标识。两次启动均为 Taskgated Invalid Signature，SIGKILL。不能以此归因给某一个键，也不代表设备签名结果。 |
| cb027_retry | 51925679989 | 同轮安排前后台和重试，仅返回一张时间线截图，脚本提前退出。没有证据判定重试已发生或应用崩溃。 |
| cb029_retry | 51928031354 | 未登录错误页的 Try again 记录 activated=1。约 21 秒后，私有 SwiftUI 层级调试开始，随后 AttributeGraph 中止。 |
| cb030_cycle | 51928098273 | 同一进程完成切换，仍为错误页。请求漏设 CC_SELFTEST=scene，未生成 lifecycle.txt，工作流的场景断言失败。 |
| cb031_group_only | 51928661009 | 新模拟器只沿用原包声明的应用组，shot_20.png 首次看到正常欢迎页。随后进入 viewdebug，栈含 AG::swift::metadata::append_description。此轮失败。 |
| cb032_retry | 51929674958 | 与 cb029 同一点击和采样时序，仍未带应用组，关闭私有 SwiftUI 调试。Try again 的 SwiftUI.AccessibilityNode 报 activated=1，最终仍为 Couldn’t load。UIKit 和进程检查通过，无缺失 API 陷阱。 |
| cb033_scene | 51930460983 | 未带原应用组，通过 3/3。cycle.txt 记录前后同一进程，lifecycle.txt 在 ready、background、active 三次均为 value=37 resets=0。最终截图仍为错误页。 |
| cb034_welcome | 51931213359 | 438dc9f，iOS 16.4，全新安装。按 profile 保留原应用组，关闭额外诊断，无点击。shot_10.png 和 screen.png 都是 Claude 标志、插画和 The AI for problem solvers，插画帧不同。启动和结束 PID 一致，checks.txt 失败 0，未见崩溃或 trap。 |
| cb035_welcome_cycle | 51931951190 | 438dc9f，iOS 16.4，启用 UIKit 诊断，无点击。cycle.txt、launch.txt 与 running.txt 确认同一进程，日志有 didEnterBackground、willEnterForeground、didActivate。scene 3/3，最终截图为正常欢迎页，未见崩溃或 trap。 |
| cb039_welcome | 51934448195 | 8e78c5e，iOS 16.4。以 cb034 相同参数复查最终源码。shot_10.png 是启动标志，shot_20.png 和 screen.png 已显示正常欢迎页，插画帧不同。启动与结束 PID 相同，checks.txt 失败 0，未见崩溃或 trap。 |

三次正常欢迎页运行各记录 22 次参数包解析，17 个不同偏移，全部 resolved=1。AppWiring 两个槽均为 1。cb035 的 shot_10.png 是临时测试视图，其 lifecycle.txt 在 ready、background、active 三次均为 value=37 resets=0。这一值只验证测试视图的状态保留。应用本身的界面以移除测试视图后的 screen.png 为准。

复现时用 sim.yml，app=claude，taps=none，不传 ent_keys。cb034 的 wait=63、dump_at=51、extra 为 `CC_BARE=1 CC_QUICK=1 CC_LAUNCH_ONLY=1`。cb035 的 wait=79、dump_at=62、extra 为 `CC_QUICK=1 CC_SCENE_CYCLE=1 CC_SELFTEST=scene`。使用各自独立的 tag。未登录错误页的重试测试来自早期未保留原应用组的提交。

模拟器在全新安装中复用原清单的共享容器声明后页面发生变化。签名组合、界面和进程状态均有直接证据，具体是哪一次容器读取影响界面仍属推断。没有修改应用状态、凭据或证明，没有进入登录流程。欢迎页可见的其余入口为登录、邮箱和外部条款链接，未触碰。该页的测试止于渲染和应用生命周期，未把错误页的重试结果计为正常欢迎页交互。

### ObjC 运行时复查

- cb036_objc 51932867257 用 Claude 的 20,401 个 selector 散列进行 iOS 18.6 和 16.4 盘点。16.4 上缺 11 个强导入类、5 个弱导入类。结果经 tools/objc_gap.py cand 生成 [候选表](apps/claude/data/objc_candidates.tsv)。静态命中类名和 selector 的 114 个 M 候选中，41 个未见于 328 的 M 表。详见[系统配置调查](gpt/claude_kit.md)，候选表不代表每个方法都会被调用或均已实现。
- cb037_device 51933589572，188b811，联合链接和初版导出检查成功。运行时盘点随后证实 NSProcessInfo 的 Metal 性能查询使用有符号整数，旧实现错误地用了对象。8e78c5e 在 shim/ClaudeKit.m 改为 NSInteger，保持“不支持”返回值，同时把无障碍 direct-touch 选项回调改为与 Q 编码一致的 NSUInteger。shim/T_ClaudeKit.swift 对应的宿主检查增加参数类型验证。
- gpt/verify_claude.py 现在检查这两个整数存储位置和数值，即 Metal 查询使用的本地占位常量和无障碍按钮 trait。新检查会拒绝 cb037 和此前的对象常量，文中旧构建记录是各自当时的结果。
- cb038_host 51934430634，8e78c5e。四个 Claude 自测分别为 claude_runtime 16/16、claudekit 20/20、claudesystem 8/8、claudeui 12/12。fixture_checks.txt 为 0 项失败。修订后的类型断言通过，记录 gaming bits=2047，GLKit 加载成功，runSlice 为 48/4。

### 合并时的共享改动补充

- tools/app_profile.py 增加可选 SIM_APP_GROUPS 和 SKIP_SWIFTUI_VIEWDEBUG。tools/sim_run.sh 只对选择前一项的 profile 从原件读取 com.apple.security.application-groups，缺少声明直接报错，不保存组值到代码或请求。未对其他 profile 默认开启。后一项关闭私有图遍历和 SWIFTUI_VIEW_DEBUG，仍可在普通模式收集 UIKit 层级及无障碍点击。shim/CompatObjC.m 仅调整模拟器诊断中的 cc_find_hosts。两条调试路径同时关闭，现有对照不能区分两者各自的影响。
- tools/sim_run.sh 记录 cycle.txt，切后台或回前台失败、进程更换均保留诊断并返回非零。场景状态检查另需 CC_SELFTEST=scene。shim/SimRoute.m 的 CC_ERRORS_ONLY 仅在模拟器显式启用时记录抛错，跳过路由、账户与网络跟踪。正常欢迎页测试不用该开关。
- tools/selcallers.py 在整个 __objc_stubs 均为 adrp x1、ldr x1、b 时识别 12 字节短桩，其余沿用 32 字节。tools/objc_gap.py 跳过配置中明确剔除的框架。用原件重跑，Claude 与此前手工校正的 20,401 条 H 行完全一致，328 与仓库原表的非注释行一致。新增的 apps/claude/data/objc_app_objc.tsv 仅含选择器散列和系统导入信息。

## 设备交付

选用 `cb040_device` 51934464569 的 `.ci/results/cb040_device/gptcompat16/iphoneos/`，源码 8e78c5e。与 438dc9f 相比，兼容库有下文列出的两处 ObjC 参数类型修正。不要混入 pass0 或模拟器库。参见[设备包操作](gpt/claude_package.md)中的 PowerShell 7 命令、加载位置和清单变更。

1. 从原包按 apps/claude/app.env 的 BINARIES 处理 Claude、ClaudeGoogleMapsBridge、ClaudeLinkKitBridge 和 LinkKit，依次使用 MAIN、GMAPS、BRIDGE、LINK 各自的 genuine 和 relocated 两张 TSV。仅 MAIN 读取同目录的 pack_MAIN.tsv。只替换各自原路径的可执行文件。
2. Frameworks 加入同一构建的 libGPTCompat16.dylib、libswiftObservation.dylib、libswiftSynchronization.dylib。去掉 Sentry.framework、Watch、PlugIns 和 Extensions。将失去手表、系统分享、通知扩展、小组件、控件、相关实时活动和 widgetHelper 扩展。
3. 主程序及两个桥的 MinimumOSVersion 设为 16.0，LinkKit 保持 15.0。补旧日历与提醒事项用途键及 37 份本地化。保留原 URL、场景、后台和文件共享设置，写入设备构建标签与 Observation 默认开关。签名检查应保留原应用组。

### 最终产物核验

- 联合构建成功。9 份报告的 1,054 个 F/A 中 964 个真实实现、90 个桩，缺失 0。5,345 个导出包含 s13 全部 4,532 项。ChatGPT 328 的 758 个 F/A 无缺失、无桩，check_exports.py 报 failures 0。原 37 个 NULL 描述符检查通过。compile.txt 仍有 Never 的 ShapeStyle 可用性、Job 过时及 sysroot 等警告，未验证 Swift 6 语言模式。
- Claude 的 MAIN、GMAPS、BRIDGE、LINK 分别为 761、4、3、2 个 F/A，全部覆盖。对 Claude 的 1,368 个不同目标核得同址别名 934、直出 84、有来源的 WP 3、桩 90、未导出 D 257。P0/P1、ALIAS 均无桩。P2 仅原强数据转弱且留空就有 49 条。不要将 0 缺失导出解释为所有数据可读。
- 本地按打包文档复跑至 make_ipa.ps1 之前的补丁校验，四份报告逐行一致，四个补丁的 SHA-256 与前次相同。复读 28 个类型引用、6 对描述符与一致性、AppWiring 模板。对照原始 14,562 项导入和三库，16.5 tbd 缓存未见剩余绝对路径强导入缺失，主兼容库仍有 35 个弱缺失。GMAPS 的 GLKit 加载另见上文。
- 本地 unittest 的 25 项里 23 项通过，另两项需 build/ 下的链接产物而跳过。直接从 cb040 复查 328 基线和 ButtonBorderShape 一致性别名的节号与地址，均匹配。可复验以下两条命令。

```text
python gpt/verify_claude.py --main .ci/local/MAIN.patched --device .ci/results/cb040_device/gptcompat16/iphoneos
python gpt/check_exports.py .ci/results/cb040_device/gptcompat16/iphoneos
```

设备安装需核对原包共享容器声明。包中不带 Watch、PlugIns、Extensions 和空的 Sentry.framework。未制作或部署 IPA。
