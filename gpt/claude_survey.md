# Claude 1.261223.19 在 iOS 16 上的静态兼容性调查

目标为 iPhone XS Max 上的 iOS 16.6.1。以下「核验」表示直接读到的二进制、清单、SDK、源码或产物证据，注明具体来源。「推断」用于行为判断、优先级和仍需动态检查的路径。每个小节或表格的标记覆盖其中各行。偏移从对应映像的 __TEXT 起算，MAIN 的首地址为 0x100000000。以下导入、加载命令及分类按 Phase 2 最终配置统计。标明 s13 或 Phase 1 的检查保留原基线，应用进程结果见下段与[交接](../HANDOFF_claude.md)。

## Phase 2 复查

**核验。** 合并后 3 个遗漏的 LC_LOAD_DYLIB 均已减弱，四个映像重新生成补丁。宿主 51918345114 在 16.4 实际加载了 GLKit，未在设备上验证。51917795420 的主进程已进入 WiredAppScope 的元数据初始化，再经 +0x3166950 调 +0x3166aa0。+0x3166ac8 所调用的解析器传入 +0x3ed1f52，长度 225，内含六项包。+0x3166ad4 调 Optional.Ma。51920119231 进入了六项包的实例化，Swift 运行时在 checkTransitiveCompleteness 读地址 0x6 失败，x21 指向 +0x425ef04。

**核验。** MAIN 新增一条主动绑定 swift_getGenericMetadata，现为 1,622 genuine、297 relocated、734 F、27 A、561 D。最新分类表为 1,743 行、1,727 个名字，NEW P0 增至 37，其余计数不变。联合构建 51921029849 的 Claude 目标中 934 个同址别名、84 个直出、3 个 WP 来源、90 个 P2 桩、257 个空数据。tools/patch_bin.py 在有 pack_MAIN.tsv 的配置中额外校验 ChatFeatures 描述符，保留 5 个缓存键。gpt/verify_claude.py 的 --main 复读了 28 个类型引用、6 对类型和一致性及新描述符头。

**推断。** iOS 16 将长度 6 当作第一个泛型类型指针。调整参数标记以避免将长度作为类型遍历。该实现仅适用此版 MAIN 的一组六项实参，不代表支持通用参数包、嵌套关联类型或应用内全部功能。

**CI 核验。** 16.4 主程序 51931213359 在保留源应用组后显示未登录欢迎页。截图有完整标志、插画和 The AI for problem solvers。AppWiring 的 root 和 feature 均为 1，六项参数包 22 次解析覆盖 17 个不同偏移，均为 resolved=1。最终源码 8e78c5e 的 51934448195 从启动标志进入相同欢迎页，22 次解析同样全部成功。该结果不证明其他类型引用可解析。

## 核验 · 保留的 Mach-O

| profile 键 | 原始 min / SDK | imports | 原始强缺 / 弱缺 | 原始 relocated | 最终 genuine / relocated | report F / A / D |
|---|---|---:|---:|---:|---:|---:|
| MAIN | 18.0 / 27.3 | 11,882 | 1,192 / 424 | 290 | 1,622 / 297 | 734 / 27 / 561 |
| GMAPS | 18.0 / 27.3 | 1,202 | 1 / 0 | 0 | 4 / 0 | 4 / 0 / 0 |
| BRIDGE | 18.0 / 27.3 | 303 | 3 / 0 | 0 | 4 / 0 | 3 / 0 / 0 |
| LINK | 15.0 / 18.1 | 1,175 | 0 / 104 | 0 | 106 / 0 | 2 / 0 / 48 |

- 四个文件均为 thin arm64，CPU subtype 0。原始导入逐项对照旁边的 imports.txt。离线执行 missing3.py 的导出与重导出匹配逻辑，缓存缺项直接返回缺失，禁用下载和写缓存。MAIN、GMAPS、LINK 与外部三组 TSV 相同。BRIDGE 的 178 个 @rpath 导入来自 LinkKit，其余 125 个中系统可解 122 个。
- MAIN 对两个桥没有直接 LC_LOAD。+0x3149358、+0x3153ee8 引用对应框架名，两条路径在 +0x3149378、+0x3153f10 都调用 +0x25bb890，后者取 privateFrameworksPath。BRIDGE 强加载 @rpath/LinkKit.framework/LinkKit。
- Sentry 为 35,536 字节的 MH_DYLIB。LC_BUILD_VERSION 和 plist 均标 100.0，__text 长度为 0，LC_SYMTAB.nsyms 为 0，chained imports 数为 0。除自身 ID 外只加载 libSystem。MAIN 含 SentrySDK 名字，未找到 Sentry.framework 路径，四个保留映像都没有对它的加载命令。
- 五个 appex 都要求 18.0，Watch 应用要求 26.0。Extensions/Claude.appexpt 是 646 字节 XML，声明不显示 UI 的 widgetHelper 扩展点。四个保留映像以外的这些组件都不进当前 profile。

**推断。** 两个桥为按需加载，保留并补丁处理。Sentry 为占位映像，建议删去其独立框架，不能据此推断主程序内无 Sentry 实现。删除 PlugIns、Watch、Extensions 会失去两套 widget、对应扩展提供的实时活动或控件、系统分享面板入口、通知内容展示与服务扩展处理、手表应用及 widgetHelper 扩展注册。普通通知投递、主应用分享按钮和系统服务的实际表现未验证。

## 核验 · 导入决策与工具边界

- MAIN 的自动 genuine 中有 7 项在 libswiftDarwin.tbd 命中。POSIXErrorCode 的 Mn、rawValue 初始化器和 getter、errno getter、stderr getter、log10、SIG_IGN 均改到 /usr/lib/swift/libswiftDarwin.dylib。missing3.py 遇到整个源库不存在时不选择替代库，故需手工处理。
- MAIN 手工加 13 项。SwiftUI.Section 的 Mn、Ma、View Mc、init(header:content:)；Tab 的 Mn；ListSectionSpacing 的 Mn、Ma。另有两个旧版 swift_getTypeByMangledNameInContext 入口、swift_getAssociatedTypeWitness、swift_getAssociatedConformanceWitness、swift_task_isCurrentExecutor、swift_getGenericMetadata。GMAPS 加两个旧解析入口和 executor 检查，BRIDGE 只加 executor 检查，LINK 只加两个旧解析入口。带 2 的新版解析入口由原始缺失表覆盖。没有为未导入的 Tab.Ma 或 _identifiedView 添加虚行。
- Observation 17 项中 9 项由随包库同名导出，另 8 项 Observations 为弱。Synchronization 11 项中 4 项由随包库导出。7 个 Atomic 相关项在 genuine 的来源列用原始完整绝对路径，以区别于 patch_bin.py 的短名 SKIP_LIBS。补丁复读确认仅这 7 项重定向到 libGPTCompat16。不要批量转回短名。
- 四个映像均为 chained imports format 1，清除了 __DATA_CONST 的 SG_READ_ONLY。追加命令后至首节还分别余 16,192、8,464、12,056、8,816 字节。三个 18.0 映像降为 16.0，LINK 保持 15.0。MAIN 和 BRIDGE 各一处 __StaticArrayStorage 改为 __EmptyArrayStorage。MAIN 新增 CoreGraphics、Network、PhotosUI、UIKit 四个 Swift overlay 加载命令。四个映像都新增 @rpath/libGPTCompat16.dylib。
- MAIN 的 __swift5_proto 中，GRDB.DispatchQueueExecutor 两个一致性、DecodingExecutor 的 Executor 一致性、ScriptThread 两个一致性，共改 5 个 enqueue 见证。另有 DecodingExecutor 的 TaskExecutor 一致性 +0x4154448，不匹配原工具的两个协议名。MAIN 无 LC_FUNCTION_STARTS，不能套用按最近函数起点划分调用者的分析。__lc_records 也有一致性记录，例如 +0x4022748 的 RootApp。没有按 16 字节定步长把整节当作见证表。
- 4 份报告的目标按名称去重后 F=734、A=27、D=607。未列入报告的项仍要检查，包括弱函数、两条仅供新协议使用的默认实现、随包库导入和原位更名项。symkind.py 把 ShapeViewTL、AtomicRepresentableTL 和 17 个 ObjC/C 常量计入 F。前两个须生成真实描述符别名。早期设备构建 51915910972 中 16 个 NSString 常量在 __DATA_CONST.__const，UIAccessibilityTraitToggleButton 在 __TEXT.__const。运行时盘点确认其中的游戏性能配置键应是整数，最终库 51934464569 已修正。
- 复读全部 14,562 条补丁后导入，逐条核对名称、库和强弱。再以 16.5 缓存扫描，四个映像的绝对路径导入未检出剩余 genuine 或 relocated。第一阶段与最终设备库三件套绝对路径强导入缺失均为 0，libGPTCompat16 的弱缺失从 37 项变为 35 项。此检查不包含 @rpath 目标的最终链接，也不证明所有 LC 能装载。

## 核验 · 加载命令与可用性

每行只证明列出的局部分支。版本比较函数 +0x39149f0 接收平台 2 和版本三元组，+0x3914a60 调 __availability_version_check。部分 BL 经 B 链到 +0x86bd68，读取调用指令的低 17 位并按 4 字节索引 +0x86bd7c。+0xc0b8d0、+0xc0b8e4、+0xa0ecd0 分别装入 26.0、26.4、27.0，w16=1856，经 +0x8c4d7c 到 +0x8c54c8 后进入同一版本函数。表内「无条件」指该加载命令或入口本身没有更高系统门槛。

| MAIN 库或特别注明的映像 | 原加载 → 补丁后 | 导入用途及核对位置 |
|---|---|---|
| AlarmKit | 弱 → 弱 | 66 个弱导入，闹钟配置、更新和状态。+0x3b08c0 查 26.0，失败 +0x3b0988，成功逐项检查 alarmUpdates 等地址。 |
| DeclaredAgeRange | 弱 → 弱 | 16 个弱导入。+0xdf0ac4 查 26.0，失败 +0xdf0acc 跳过，成功 +0xdf0ad8 取 Action、+0xdf0aec 读环境属性。仅核验版本，不更改判断或返回值。 |
| FoundationModels | 弱 → 弱 | 8 个弱导入。+0x18b7740 查 26.0，失败 +0x18b7808，成功 +0x18b774c 至 +0x18b77c8 检查系统模型可用性。 |
| Symbols | 强 → 弱 | 符号替换、过渡和效果，强导入转兼容实现。未发现需要依赖原库的最低版本判断。 |
| libswiftObservation | 强 → @rpath 强 | Registrar 可直接执行。+0x3c8d34 查 26.0，旧系统退出该段，新系统经 +0x3c8da0 进入 Observations 迭代构造。 |
| libswiftSynchronization | 强 → @rpath 强 | Mutex 走随包库。AtomicLazyReference 的 +0x858c4、+0x3abbcc 等调用需要真实替身。 |
| libswiftXPC | 强 → 弱 | 15 个强导入，XPCDictionary、XPCPeerHandler 和 XPCSession。+0x4158e48 为 WidgetHelperService.Handler 一致性，+0x2b55eb8 创建会话。其他三个映像原本即弱加载。 |
| libswift_math、libswift_signal | 强 → 弱 | 各一项强导入，log10、SIG_IGN 已搬至 Darwin。 |
| libswift_errno、libswift_stdio | 强 → 弱 | 共 5 项强导入，已搬至 Darwin，无需执行新库代码。 |
| LINK 的 FinanceKit | 弱 → 弱 | 账户和交易，LINK +0x2c9ac 查 17.4，失败 +0x2cc58，成功 +0x2c9b8、+0x2c9c0 取 FinanceStore。另有 Predicate 泛型元数据，不能靠单个判断证明全部安全。 |
| ExtensionFoundation | 弱 → 弱 | 缓存有库但缺 16 个弱导入。+0x2cfd864 取 AppExtensionPoint，+0x2e4af5c 进入异步进程构造。已在 WidgetHelper 客户端的 +0x2b05f24 核实 26.0 比较，其他入口按 P2 跟踪。 |

**核验。** XPC、_math、_signal 在 16.5 缓存中缺失，原工具没有匹配这三个强加载路径。profiles 合并后将路径加入 ABSENT_LIBS，重打 MAIN 后 report_MAIN.txt 显示三者均为弱加载。GMAPS 强加载 GLKit，缓存无对应 tbd，映像没有指向该库的导入。16.4 模拟器的独立宿主加载 GLKit 成功。

**推断。** 上述加载结果不能保证设备端按需加载 GMAPS 成功。即使扩展已移除，主程序中 XPC 元数据或其他调用仍有风险。

## 核验 · 启动和 Swift 元数据

- LC_MAIN +0x8000，+0x8010 取 ClaudeAppMain.WiredAppScope 元数据。+0x803c 进 +0x31aafc。+0x31abac 取关联类型见证，+0x31abc0 取 ClaudeAppNavigation.RootApp，+0x31abc8 载入其 App 一致性，+0x31abe0 调 SwiftUI.App.main。RootApp 字段为 UIApplicationDelegateAdaptor<WiredAppDelegate>。
- RootScene 的 Scene 一致性 +0x39da524，Body 名 +0x3e52e50 是在 ClaudeScene 上加 commands。+0x334760 把 +0x22c4464 作为内容闭包，+0x334788 唯一一次直接调用 WindowGroup(id:title:lazyContent:)，+0x33484c 调 Scene.commands。ClaudeScene 字段含 AppScope、AppModel 和内容工厂。
- AppRootView 字段表 +0x4496884 包含 AppModel、内容工厂、LazyState<Bool>、LazyState<LaunchLogo> 与 Environment<ScenePhase>。AppModel 字段表 +0x44a83a4 有 Phase、Operation、AppEnvironment 与路由状态。应用代码 +0x31c6ac 取 mainBundle，+0x31c6bc 取 preferredLocalizations，+0x31c744 取 standardUserDefaults。WiredAppScope 有配置、前后台、默认值、时钟、推送和根场景等懒字段。字段存在不证明一次启动全部求值。
- __swift5_typeref 按符号引用长度跳过相对或绝对载荷。MAIN 有 37 个 0x0c，例 +0x3e2d030、+0x3e2d038、+0x3e2d040，三个框架为 0。MAIN 的 0x01 / 0x02 分别 47,974 / 49,498 次。直接指向兼容库且 s13 尚未导出的名称有 MAIN 25、LINK 15、另两者 0。MAIN +0x3e7e09e 为年龄范围 Action，+0x3e7e18e 为 XPCDictionary，+0x3e8c41e 为 ControlInfo 数组存储，+0x3e98ec5 是含 OpenURLIntent 的 IntentResultContainer。
- +0x80a1c 查 26.4，成功 +0x80a40 用 _TaskModifier2.Ma，失败 +0x80a28 用旧 _TaskModifier.Ma。两个新版任务修饰符的 Mn 仍有 2、16 个类型名引用。+0xf549a8 查 26.0，失败 +0xf549b0，成功经 +0xf54a20 到 +0xf54a5c 的 Section.create。
- 运行时细节、参数包、typed throws、非可复制泛型、Span、Int128、隔离一致性和执行器见 [运行时调查](claude_runtime.md)。[清单、签名、ObjC 与资源](claude_kit.md) 逐项记录用途说明、scheme、后台模式、类、selector 和模板版本。9 个资源目录共 138 条符号，模板 1 / 3 / 4 分别为 105 / 9 / 24，未见模板 7。

**推断。** 首屏预计由 LaunchScreen 过渡到带 LaunchLogo 的 SwiftUI 根视图，再由 AppModel.Phase 决定显示内容。需验证延迟闭包、Observation 订阅、LazyState 身份、scenePhase 和首次 onChange。静态证据不能确定首屏文字、出现顺序、是否空白或是否稳定。0x0c 走现有 mangled.c 的解析改写，不能借此修复其他缺失的类型或 Swift 参数包。对未实际触发的聊天类型不替换整个功能。

## 核验 · 同名类型与内联布局

沿用 scratch_p/s12/split 的 A/B/C 扫描方法，对四个补丁副本用 s13 导出、16.5 tbd 和本地 iOS 18.5 接口匹配。没有使用旧应用差分，也没有伪造 MAIN 的函数起点。

| 检查 | 实测 |
|---|---|
| 系统绑定总数 / 其中 Swift | MAIN 10,253 / 7,819，GMAPS 1,187 / 51，BRIDGE 122 / 38，LINK 1,067 / 701。 |
| A | 287 个重定向类型中 123 个在 s13 至少有一种类型导出。16.5 同名的只有 Section、Tab、ListSectionSpacing。补丁后系统签名点名分裂类型为 0。四个 QOMQ 没有对应的直接函数导入，未见一对已导入的函数和描述符分属两侧。 |
| B | 系统绑定的 236 个 Qr 函数中 81 个在接口内联，156 个 QOMQ 中一个为内联候选。两项需看源码，popover(item:…) 的描述符和 Capsule.inset(by:)。前者 SDK 含 18.0 / 18.1 分支，后者命中内部 _makeInset 字样。 |
| C | 7,853 个唯一系统 Swift 名中 6,305 个找到声明，643 个歧义，148 个未找到，542 个缺模块，203 个回退到类型，8 个隐式一致性，4 个跳过。63 个候选中 62 个为重载歧义，唯一明确的新声明是 ButtonBorderShape.circle，16.5 已有同名导出。 |

**推断与限制。** B、C 中没有足够证据再改绑这三个候选。SDK 27.3 的内联实现可能与手头接口不同。ListSectionSpacing 的 CGFloat 重载、环境访问与 TraitKey 本来就在缺失表。替身按 trait 再 environment 的顺序构造。Section 使用 s13 的跨库真实 Section 构造，避免别名递归。MeshGradient 的枚举存储和 5 个 SIMD2<Float> 的 BezierPoint 对照 SwiftUICore.swiftinterface，颜色表示保留 4 个线性 Float。宿主布局检查不覆盖所有应用调用点。

## 核验与推断 · 缺失项分类

[逐符号清单](claude_classification.tsv) 以 binary 和 symbol 为键。bind 和 library 是原始导入，report 为实际 F/A/D 或无记录。origin=missing 取原始 missing3 集，forced 为增补。preview 为设备产物的预查，decision 和 priority 为工程处置。local_check 给出反汇编命中的局部证据；同族推断只列在 evidence_or_limit。其余说明按源码和调用位置估计用途。P2 也包含版本或可达性尚未确定、需要单独验证的可选路径，不表示全部位于某个已验证的界面之后。

| 处置 | 行数 | 含义 |
|---|---:|---|
| PROVIDED | 762 | s13 同名 747，随包库 13，原位更名 2。包含 18 条主动改绑。 |
| ALIAS | 70 | 旧 pass0 有候选，证据列给出源名。 |
| NEW P0 | 37 | 启动和基础运行时，含 1 条参数包主动改绑、Swift 任务、Atomic、os_sync、配置解码、trait 和 widget 枚举。 |
| NEW P1 | 168 | 常用界面、异步处理、输入、图形、选择器和意图显示。 |
| NEW P2 | 272 | 专用功能或未证明门槛的路径。有 90 个 F/A 在本机预配对未命中，集中在 Vision、HealthKit、CryptoKit、XPC 等。 |
| NEW P3 | 373 | 有版本检查的分支或相同功能族的推断。其余调用点仍待验证。 |
| NULL | 54 | 旧协议无对应槽，或代码明确检查弱地址并有旧路径。 |
| RELOCATED | 7 | 原始缺失中实际在 Darwin 找到的 7 项。另 290 条原始 relocated 直接见 profile。 |

**核验。** 共 1,743 行，1,727 个不同符号，其中主动改绑 19 行。原始 1,724 行为 MAIN 1,616、GMAPS 1、BRIDGE 3、LINK 104。附带局部分支证据的 MAIN 有 171 项，LINK 有 6 项，包含两个已有替身的 FinanceKit 符号。用相邻 ADRP 与加载或直接调用，分别从版本分支两端有限遍历，保留新路径可达而未在旧路径中检出的示例。不是全程序支配性证明。

**Phase 1 的推断。** 以设备构建 51915910972 的 pass0、IDA Swift demangler 和未改算法的 aliases.py 做签名预配对。P0/P1 中 direct 27、pair? 165、wp? 1。Text.LayoutKey 的 PreferenceKey WP 需要由 Mc 在加载时填充。尚余 6 个 weak 数据、5 个 unpaired F/A，涉及 TaskExecutor、withTaskExecutorPreference、AsyncDropFirstSequence.Iterator.next。IDA 未解 Sch 或 YK，编译产物含候选实现。preview 列保留了该阶段判断，Phase 2 新增的 swift_getGenericMetadata 另计一项 direct。weak 是预估结果。

**Phase 2 核验。** 全量报告联合构建后检查导出、stubs.s、别名地址和异步记录，P0/P1 均有对应符号且无桩。独立宿主核对了 Text.LayoutKey 的 WP。此结论不涵盖所有调用点或二进制布局。
