# ChatGPT 1.2026.342 的 Swift 同名类型与旧修复审计

范围为五件本地补丁的静态绑定、Swift 描述符和部分调用点。地址是各镜像内的十六进制偏移，导入序号从 0 开始。这里的“兼容库”指 libGPTCompat16.dylib。弱绑定只决定找不到定义时的行为，数据地址是否有效仍要看实际产物的导出表和别名。下列计数来自本地审计，不能据此判断界面已显示、焦点正常或设备已通过。

## 绑定和同名类型

| 镜像 | 全部 chained imports | 系统绑定 | 其中 Swift | 系统 Swift 签名含被替换类型 |
|---|---:|---:|---:|---:|
| MAIN | 1,969 | 748 | 585 | 0 |
| CGF | 15,329 | 11,349 | 8,553 | 0 |
| XPLAT | 2,920 | 2,603 | 1,031 | 0 |
| EXP | 741 | 721 | 566 | 0 |
| FIN | 240 | 146 | 79 | 0 |

- 系统绑定共 15,567 条，Swift 去重后 8,899 个。第二个导入表读取器复核了五件的计数，所有系统 Swift 名字都出现在 iOS 16.5 的 tbd 中。非 Swift 的 `_OBJC_EHTYPE_$_NSException` 在 CGF、XPLAT 未被此简易名称解析器识别，需区分 tbd 的异常类型专用字段。
- 以转到兼容库的名义类型描述符、元数据、协议描述符和 Objective-C 类名归并，共 383 种，包含弱空候选。与 16.5 同名的只有 `SwiftUI.ListSectionSpacing`、`SwiftUI.Section`、`SwiftUI.Tab`。以 51898727447 为基准，兼容库绑定且 16.5 也有同名导出的 20 个符号在旧设备库中都有定义。设备构建 51919067458 的 exported.txt 也包含全部 20 项。
- A 组按每件及五件并集扫描系统导入的 demangle 签名，没有命中上述 383 种类型。函数和不透明类型描述符 QOMQ 同时导入但分属两侧的配对为 0。脚本另外列出 7 个未匹配到同名函数的描述符，分别为 AppIntents 两个、AlarmKit、ManagedApp、Tab 各一个及 popover 两个。该结果不覆盖所有间接调用。
- B 组共 237 个不透明返回值函数和 159 个描述符。80 个函数有可内联声明。6 个提示与 s12 相同。`focusable` 与 `payWithApplePayButtonStyle` 各自的函数和描述符均在系统侧，后者没有本地 SDK 声明。两条 popover 描述符在 CGF 的 `+0x523560`、`+0xebe1b0` 做 iOS 18.1 判断，失败时分别跳到 `+0x523578`、`+0xebe1c8`，加载旧四参版本。新 `popoverCore` 的描述符只在通过分支加载。
- C 组 99 个提示与 s12 的差集只有已改绑的 Tab 描述符从清单移除。94 个因同标签重载无法唯一归类。其余 5 个为 `ButtonBorderShape.circle`、`SeparatorShapeStyle` 的 init 和 Mn、`focusable` 的函数和 QOMQ，均有 16.5 的同名导出。SDK 声明匹配统计为精确匹配 6,755，缺模块 933，歧义 779，未找到 191，回退到类型 227，间接一致性 10，跳过 4。
- 从兼容库公开类型和 aliases.py 的替换表反查系统签名，仍见 `Gradient.ColorSpace` 的四个系统符号。CGF 的 `Color.mix` 走兼容库，Batch5.swift 仍未读取该参数。以后如需读取，应先统一类型。名称扫描不能证明布局相同。

## s8 至 s13 逐项核查

| 版本 | 342 的静态证据 | 仍需运行时确认 |
|---|---|---|
| s8 | 按 ChartGuard.c 的直接 View 一致性、非泛型 struct、跳过匿名父上下文及模块名规则，在 CGF 匹配四个目标。LabeledSeriesChartView、ScatterChartView、SiteTrafficAnalyticsChart、StockWidgetChart 的一致性描述符分别为 `+0x9c9de60`、`+0x9c9df00`、`+0x9ec3908`、`+0xa1e3bb0`，均有元数据访问器。Observation 和 Synchronization 的加载路径仍转到随包库，ScrollPosition 等仍由兼容库提供。仍有六个 default.metallib 和 Assets 资源包。六个库均标注 iOS 18.0、Metal 3.2，342 中有一项换成 ChatGPTVoice_ChatGPTVoice.bundle。 | 匹配不能证明四张见证表已被成功改写，也未穷尽新增图表。刷新、滚动、地图、ObjC 兜底及 Metal 渲染仍依赖运行时。metal16 的拒绝计数只针对两个 TibroCore 库，未验证 Voice 特效的调用方降级。 |
| s9 | MAIN、CGF、XPLAT、EXP 仍强绑 `swift_task_isCurrentExecutor` 到兼容库，FIN 已无此导入。两种关联见证查询在 CGF、XPLAT 强绑兼容库。CGF 还保留两个不带 2 后缀的按名查类型入口，`+0x97b5030`、`+0x97b5d7c` 各有调用。 | 动态调用、系统事件和滚动行为需自测。未做会话或权限操作。 |
| s10 | CGF #12232–12235 的 Section init、Ma、Mn、View Mc 及 XPLAT #2311 的 Mn 均转到兼容库。init 有 `+0x5f46710` 的调用。Section Mn 在 CGF 和 XPLAT 的类型引用区分别找到 1,580 和 6 个间接符号引用。 | 布局和见证由 section 自测验证。弱引用的 iOS 26 分支见下。 |
| s11 | 原有库内 Observation、刷新统计和故障日志不靠应用地址识别。按五件报告并集比较，328 的 758 个 F/A 中 751 个仍在 342，减少的 7 个均为 ScrollTarget、ScrollTargetBehavior 或其 Context 接口，另减少同族 5 个 D。双应用构建仍须保留这些旧导出。 | 无法用静态匹配评估主线程时延和背压。 |
| s12 | CGF #11658 的 `View.listSectionSpacing` 强绑兼容库，槽位 `+0xd3c4e40`，直接调用于 `+0x27fc238`、`+0x2c254f4`、`+0x3cec39c`、`+0x878b104`、`+0x878b35c`、`+0x878bae0`。#10378–10381 的 compact、default、Ma、Mn 同侧。MAIN 仍有 Push16 查找的应用代理类。 | 检查 listspacing、tabdescriptor、push、obspressure、logtag。这里没有主动注册推送。 |
| s13 | CGF #11896–11899 的两种 `onChange(of:initial:)` 与各自的 QOMQ 均转到兼容库。旧版两个 Binding 的偏移和相邻的两个 onReceive 在新版 `+0x39e5a1c` 函数中再次出现。读取 `+0x6c`、`+0x70` 的位置为 `+0x39e7114`、`+0x39e71c8`，两次调用为 `+0x39e71b8`、`+0x39e7274`。同函数还调用该重载两次。CodexHomeComposerViewModel、CodexRemoteComposerTextView 及 chatFieldIsFocused 的匹配名仍在。 | 依据相邻 API 与字段偏移推断对应关系。不能据此认定闭包含义、键盘行为或旧版故障原因。 |

### Section 的弱分支

CGF #12231 的 `Section.create` 仍为弱导入。直接分支及单指令跳板共 187 个调用或尾跳位置。展开其中 15 个共用小函数后，在 254 处找到 iOS 26.0 检查。204 处可直接追踪版本判断，另 50 处按寄存器转存、栈槽和编译器提取的小函数复核。局部控制流中把相应 CBZ 或 CBNZ 固定为版本不足时的分支，均跳过调用。含间接分派的一处分支从 case 入口 `+0x2bc3afc` 起算。

例如 CGF `+0x1d349b4` 检查版本，`+0x1d349b8` 失败跳到 `+0x1d34a44`，跳过 `+0x1d34a30` 的调用。XPLAT `+0x946ae8` 调用 `+0xa6f674`，参数为 `(2,26,0,0)`，失败从 `+0x946aec` 跳到 `+0x946bb0`，走另一条路径，避开 `+0x946c70`。局部分析覆盖已识别的直接调用和跳板，未证明任意间接入口都满足这些条件。

### Tab 元数据、协议与 UIKit 数据

- `Tab._identifiedView` 的 QOMQ 为 CGF #11209，弱绑兼容库，槽位 `+0xd3c4030`。在五个类型名字中找到六处间接引用，`+0xab35ddb`、`+0xab35dfb`、`+0xab36995` 涉及 CreatorPromptPreview，`+0xac0eb89`、`+0xac0f574`、`+0xac0f5f7` 涉及 HealthSyncDiagnosticsTab。前者还使用 EmptyView 标签，后者仍使用 DefaultTabLabel。两处都要求构造器、getter 和描述符一致。
- `TabContentTL` 是协议要求基址描述符。CGF `+0x1439db8`、`+0x1439dc0` 取得 TL 和 `_IdentifiedView` 的 PTl，`+0x1439de0`、`+0x1439dfc` 调用 `swift_getAssociatedTypeWitness`。`+0x1439ee8` 和 `+0x1439f00` 取得 TabValue 的 Hashable 一致性 Tn 和 TL，`+0x1439f08` 调用 `swift_getAssociatedConformanceWitness`，`+0x1439f20` 构造元组。这三个 D 项均须别名到 CCTabContent 的真实描述符。
- `Swift.IterableTL` 和 `Swift.BorrowingIteratorProtocolTL` 原本即弱导入。修正 TL 数据分类后，报告另外列出这两个 D 项。CGF `+0x96197f4` 检查 `(2,27,0,0)`，`+0x96197f8` 失败跳至 `+0x961986c`，跳过 `+0x9619844` 至 `+0x96dc668`、`+0x96dbc1c` 的调用链。另见 `+0x9619c30` 的 skip 见证，其所属协议本身是 16 不具备的弱引用。此处保留 NULL，不为这些新协议伪造见证。
- `UIAccessibilityTraitToggleButton` 是 XPLAT #586 从 UIKit 导入的位掩码。槽位 `+0xe2a2f0` 在 `+0x267b60` 与 `+0x267c70` 取址后再次加载 64 位值，并用 ORR 合并。因此以 D 分类，Data342.m 提供可读的 64 位掩码，初始化为已有的 UIAccessibilityTraitButton。iOS 16 上只表达普通按钮语义。

## 本地复核方法

1. 在工作树根目录，使用 Python 3 对 apps/chatgpt342/app.env 列出的五件分别运行 tools/patch_bin.py，使用该配置的 genuine 和 relocated 表。输出只放在 .ci/local/chatgpt342/K.patched，将重新生成的报告与配置内报告比较。
2. 使用 s12 的本地 split 审计脚本副本，输出目录为 .ci/local/split342。设置 OUT 为以上补丁目录，把 splittypes.py 中的 EXPORTED 指向 51898727447 的 iphoneos/exported.txt。此项只标注旧库已能提供哪些名字。保留本地 SDK 18.5 接口、16.5 tbd 和 demangler 的路径配置。用新的缓存目录执行 `python -B .ci/local/split342/run_all.py`。检查 imports_K.tsv、split_types.tsv、groupA.tsv、groupA_pairs.tsv、groupB.tsv、groupC.tsv 和 shadowed.tsv。
3. 用 s12 的 splitverify/v2、v3、v4 副本指向相同导入表、补丁、当前源码及导出基准，独立核对类型可用性、tbd 名称和反向映射。扫描 rel32 时从 Swift 类型引用区开头逐条解析，跨过符号引用载荷，按完整目标地址反查 GOT。对照 `tools/triage.py` 的调用点时一并跟踪单指令尾跳岛，避免漏计。
4. 本次本地明细包括 .ci/local/split342/actual.log、v2.log 至 v4.log、evidence.log、section_confirmed.tsv、recheck.log、finger.log 和 xplat.log。原始包、补丁、专用本地脚本和中间表不随文档发布。部署前仍须以最终构建的 exported.txt、aliases.txt、missing_data.txt 及自测输出复核。
