# JOB F · 资料库的静态证据

**本次分析未能证明机主设备上闪退的原因。** 机主未指明版本，以下分别检查 1.2026.328 和 1.2026.342。读的是未修改的 arm64 映像。地址均为所在框架的十六进制偏移，CGF 指 ChatGPT.framework，XPLAT 指 OpenAIXPlat.framework。未打开登录后页面，未访问服务或用户数据。真实点击触发哪条路由、哪些功能开关生效以及崩溃栈，仍需设备证据。

## 入口及候选页面

两个版本的简体中文表各有两处精确匹配“资料库”。328 的索引为 1795、6793（共 9,686 条），342 为 1937、7251（共 10,215 条），均从 0 起算。可在未登录首屏运行的 `library_title.txt` 中以 `file_title=1` 核实文件库标题对应的索引。`tools/library_title.py` 仅在内存解压映射，输出索引和比较结果。

两版 CGF 的 `ChatGPTFileLibraryCore.FileLibraryBranding` 包含 `library` 与 `space`。标题函数按参数在 `file_library_title`、`space_browser_title` 两支间选择，第一支的内联英文回退为 Library。侧栏与 ChatGPTSpace 都调用它。`ChatGPTHistory.SidebarItem` 和 `ChatGPTHistoryInterface.HistorySelection` 有 `fileLibrary` 与 `imageLibrary` 两个不同值。文件库是优先排查路径。图片库和独立 Valdi 组件作为补充保留。

| CGF 位置 | 328 | 342 |
|---|---:|---:|
| 文件库键 | b228600 | b8a8080 |
| 标题函数 | 751f780 | 7b03798 |
| History 的两个调用点 | 151de7c、15f8af8 | 16cfbc8、17bcc80 |
| ChatGPTSpace 的调用点 | 27c75d0 | 2ff2d38 |
| HistorySelection 类型描述符 | b3ea55c | ba8c9a0 |
| ChatGPTAppSessionInterface.FileLibraryRoute 描述符 | b4b64d8 | bb42f2c |
| HistoryFileLibraryCell 的 body 见证 | 15f8a1c | 17bcba4 |
| SpaceScreen / SpaceScreenContent / SpaceNavigation | 27cd2d0 / 27cc630 / 27cebe4 | 2ff86f0 / 2ff7af4 / 2ffa284 |
| OverviewCardShelf / SpacesLibraryPagesGrid | 275ed08 / 2b84d74 | 2f8f9ac / 3322e48 |
| DirectoryListContent / NodeList | 2894e58 / 2897afc | 30c6ca8 / 30c990c |
| NodeGrid / NodeMosaicSection | 2896790 / 28a7c98 | 30c852c / 30d5628 |
| LibraryGridVideoThumbnail / CardContextMenu | 289b6b4 / 28aa854 | 30cc518 / 30d6508 |
| ImageLibraryScreen / ImageLibraryGridPart | 1b37568 / 1b307dc | 20f9784 / 20f3b20 |

从 `SpaceNavigation.body` 的见证可直接跟到标题函数。328 的函数入口链为 `27cebe4 → 27cd460 → 27c75ac → 751f780`，342 为 `2ffa284 → 2ff8884 → 2ff2d08 → 7b03798`。这条链将标题与导航视图关联起来，无法确定设备当时传入的分支参数。

`FileLibraryRoute` 的两版字段表均有 `spacesSpace`、`directory`、`home`、`favorites`、`images`、`manageFileStorage`、`manageImageStorage`。两版都有 ChatGPTSpace 的 DataSource、ViewModel 和搜索状态，文件预览、分享、存储管理及图片库视图模型。328 还直接列出 `FileLibrarySearchViewModel` 和 `DefaultFileLibraryStore`。342 同模块类型表不再列出这两个名字，不能据此断定搜索或文件存储被移除。

XPLAT 单独找到 `ChatGPTLibraryRootScreen`、其 Context 和 Props。两版首个类的描述符为 c4b1cc、c213d0，遵循 `ValdiTypedComponent`。CGF 的原始绑定表中没有以此命名的入口。无法确认其是否经动态路由进入，故另计结果，不将它并入文件库视图的直接证据。

## 可复查的调用范围

[逐项清单](library_targets.tsv) 按 `8194b5f` 两版数据表编号。每个版本各有一组列。

- `F/A/D` 的 `line` 指向对应 `apps/chatgpt版本/data/report_CGF.txt` 或 `report_XPLAT.txt` 行，分别表示函数、异步函数指针和数据。`M` 指向 `objc_candidates.tsv` 的必查类与方法候选。各列都为短横线表示该版本未命中。
- `W` 从 SwiftUI 协议见证、Body 关联类型和需求描述符出发。`S` 表示仅在扩大范围后命中，加入标题调用者、元数据访问器、字段类型、其他协议见证、已识别虚表或覆写、相邻代码段。按模块名前缀覆盖 ChatGPTFileLibrary、ChatGPTImageLibrary、ChatGPTSpace（含 SpacesUI 等），另含 History 入口及路由。XPLAT 仅单列上述三类的访问器、调用者和方法。
- `depth` 为最短静态边数，−1 是元数据，0 是入口或扩大扫描区段内的直接引用。`site` 提供一处引用位置，可能是存放描述符的相对指针、取地址指令或共享跳板。对导入函数另经 `__stubs`、GOT、chained fixups 查名。图追踪直接 B/BL、ADR、相邻 ADRP+ADD/LDR、类型缓存和部分静态函数指针，直至无新边。条件分支、闭包地址、共用辅助函数和邻接区间会扩大集合。虚调用、反射、跨框架回调、运行时拼装的选择子和非相邻取址仍可漏检。
- `diff=16.4` 表示原始两级导入在 16.4 可解析且在 16.0、16.1、16.2 三个清单中都缺失。`NULL` 表示 s14 经修补后在 16.4 和 16.2 清单均为空的报告数据项。`selector` 是同名候选，不能单凭名称确认实际接收类。其他命中行的差分列留空，不保证系统原生实现可用。

| 映像 | 候选类型 | SwiftUI 代码入口 | W / 扩大后的函数数 | F / A / D | 报告合计 | M 候选 |
|---|---:|---:|---:|---:|---:|---:|
| 328 CGF | 1,817 | 394 | 41,754 / 83,276 | 207 / 7 / 99 | 313 | 34 |
| 342 CGF | 1,819 | 404 | 39,984 / 81,059 | 200 / 5 / 101 | 306 | 44 |
| 328 XPLAT | 3 | 0 | 0 / 3,135 | 28 / 0 / 1 | 29 | 1 |
| 342 XPLAT | 3 | 0 | 0 / 3,076 | 28 / 0 / 1 | 29 | 1 |

### SwiftUI 与系统差异

以 51923721241 的 16.4 20E247 为基线，分别比较 16.2 20C52、16.1 20B72、16.0 20A360。每个映像在三次对照中命中的原始缺项集合相同，全部已列入兼容报告。此处仅计上表范围内的原始系统符号，按加载路径解析重导出。全应用强导入及加载依赖见主交接。

| 范围 | SwiftUI | Swift ARC | 静态数组引用计数 | libc++ | 合计 |
|---|---:|---:|---:|---:|---:|
| 328 CGF | 29 | 37 | 1 | 0 | 67 |
| 342 CGF | 25 | 37 | 1 | 0 | 63 |
| 两版 XPLAT 各 | 0 | 21 | 1 | 1 | 23 |

- 两版 `DirectoryListContent` 的回弹选择直接使用 `.basedOnSize` 和 `.always`，328 的取值及调用位于 2894570、2894580、28945f0，342 在 30c63cc、30c63dc、30c644c。紧随其后的滚动阶段修饰符调用为 28946c4、30c651c。Body 类型还引用 `SafeAreaPaddingModifier`、`containerRelativeFrame`。16.4 前的回弹经 UIKit 探针绑定滚动视图，嵌套水平架与垂直网格、切换列表、移除和复用是需要验证的具体场景。
- 卡片菜单附近的 `UIHostingController.safeAreaRegions` setter 调用位于 28a9c6c、30d5914。旧实现只能区分完全关闭与保留。两版还触达圆形按钮边框、弹层背景、圆角、紧凑适配、内容和背景交互。328 额外的四项为菜单关闭策略的元数据、enabled、修饰符和不透明类型描述符。
- 其他共同命中包括 `LazyVGrid`、`LazyVStack`、菜单预览、图片及视频缩略图、`ScrollPosition` 和 ID 绑定、目标布局、内容边距、滚动裁剪和可见性、`Group(subviews:transform:)`、`SubviewsCollectionSlice`、`TabView`、`LazyState`、`Bindable`、特征环境、导航目的页和工具栏。不能只凭宿主测试中的缩放转场证明原页面使用该分支。
- 参考 Encore-Lite `docs/RUNTIME.md` 的弱导入和 Section 版本布局风险，重新核对了本项目自己的实现。两版 `ItemGrid` 取 `Section` 元数据的例子为 28a6068、30d3b3c。原 CGF 的强导入已通过 `CCSection` 的四字段布局、描述符和见证一致转发，最终由旧 Section 绘制并保持展开。未采用第三方源码或执行其程序。
- 在本次 CGF 路径里未命中 StoreKit 周期构造、PurchaseIntent、AppIntents 或 PencilKit。没有静态依据将不支持布局时的终止或返回空值的交易相关替代归因为资料库故障。XPLAT 图包含 libc++ 的 `__libcpp_verbose_abort` 调用 157d0、15d78，它本来就是终止路径。仅存在这条边不能证明发生了内部断言。

### ObjC、SPI 和弱导入

CGF 328 / 342 各有 74 / 73 个显式类引用、422 / 421 个不同选择子。XPLAT 各 10 类、48 个选择子。对发现的选择子还用整个对应框架导入的接收类做父类链比对。未见 16.4 有而前三版消失的命中类或全局选择子，或所查继承方法编码改变。四份系统探针的 SPI 查找结果和五项布局值相同。16.3 无清单，未验证每个真实接收者。

- 两版均须留意 `UIControl.performPrimaryAction`（7c2fb9c、7c307ec）、`NSAttributedString.attributedStringWithAttachment:attributes:`（7c2f460、7c30020）及 `UITabBarController.setTabBarHidden:animated:`（2cb4aec、345f934，后续取 tabBar）。均有 `ObjC17.m` 实现。`initWithDelegate:` 的所查现场是 UIEditMenuInteraction，`setPreferredFrameRateRange:` 在 CADisplayLink 建立路径，不能归给同名候选 UIPencilInteraction 和 UIUpdateLink。XPLAT 的 `userInfo` 也未确证发给 UITab。
- 342 的 `setAccessibilityFrameBlock:` 在 3357188，block 入口 33572a0 调用 33ee554。弱对象失效走 33ee594 返回零矩形，有对象时取 bounds 并转屏幕坐标，未见强制解包窗口或父视图。s14 的 `AccessibilityBlocks.m` 在赋值时提前取样，可能得到过期几何，尚无该处引发崩溃的证据。
- 对 s14 设备库 51936974040 的 `floor-16.2.tsv`，两版各 42 个从 16.4 到 16.2 消失的原生弱项均在其他映像。LinkKit 两版 `__text` 一致。17aac 至 17abc 准备并检查平台 2、版本 16.4.0，17ac0 失败跳往 17cdc，越过 17bbc 的 presentationBackground。另一个弱项是其不透明描述符。17ef0 取地址的辅助函数 17ea0 仅找到 17c6c 的直接调用。相关类型缓存 3f85d8、3f85e0 的取址位于同一受保护分支，或其调用的辅助函数 17e58、17ea0。
- libGPTCompat16 的两项为 StoreKit 周期构造和 safeAreaRegions getter。libswiftSynchronization 的 38 项包括安全区 setter 1、滚动回弹 6、弹层适配 8、菜单关闭 6、弹层内容交互 6、背景交互 7、背景及圆角 4。对照 `G_StoreKit.swift`、`OS16Presentation.swift` 和 `SystemPresentation.swift`，原生入口的源码有 16.4 可用性判断。未看到上述 42 项绑定中直接无条件调用缺失函数的证据。
- 16.0 另缺 `_PlatformViewRepresentableLayoutOptions.init(rawValue:)`。两版 MoreMenuButton、ScrollViewInstaller、CardContextMenu 的 `_layoutOptions` 见证都转发到兼容层。328 对应 thunk 为 43af54、1faccc、b82fe4，342 为 4975ec、21ba64、c2e288。原始 CGF 的两个默认实现 stub 只发现经见证 thunk 和跳板抵达，匹配的 UIView 与 UIViewController 见证项 328 为 211 / 75，342 为 223 / 76。两个需求描述符按项目约定保持 NULL，不能据此推定 16.0 实际请求了见证。
- 另查到 CGF 图中两版各 47 项在两端都为空，其中 13 项为报告里的 D。其余包括较新 SDK 的弱函数。328 的 275d574、1b30514 和 342 的 2f8e468、20f387c 均是新 ForEach.create 调用，前方分别有平台 26.0 版本分支。PreferenceKey 的 `_preferenceValuesEqual` 在 TabBarTop / InsertButtonAnchor 见证，DynamicProperty 的 `_propertyStorageSize` 在 MediaMetrics 见证，两者的需求描述符同为空。检查到的 `_swift_coroFrameAlloc` 入口先判空。这些是具体观察，不能推及所有间接调用或缺失的弱函数。

## 资料库的元数据检查

模拟器的 `meta` 组单独启动一个干净的进程。在 `+load` 中检查已载入 CGF 的 `__swift5_proto`，完成后直接退出。检查范围是以上模块内具有直接类型描述符和元数据访问器的非泛型、非条件 `SwiftUI.View` 和 `SwiftUI.ViewModifier`。328 选中 214 个 View 和 12 个 ViewModifier，342 为 216 和 15。排除的泛型记录分别为 40 和 39 条，其中包括 ImageLibraryGridView、CardContextMenu 和 ItemGrid。该过程调用元数据访问器，查询遵循关系并解析 Body 及其见证，不创建视图、不执行 body getter，不能据此断定实际渲染或交互成功。

序号从 0 起算。两版 HistoryFileLibraryCell 为 12077 / 14330，SpaceNavigation 为 20377 / 25397，NodeGrid 为 20985 / 26604，ImageLibraryScreen 为 13328 / 16825。模拟器只使用编译进库的两份序号表，禁止使用通用 survey 的外部选取文件。每版要求一次完整执行，所有选中项均返回 OK，关联类型和关联遵循各解析 226 / 231 次，跳过数为零。`library_metadata.tsv` 只记录序号、固定结果码和阶段。复查命令中的 `--verify-meta --verbose` 可用原始 CGF 将编号对应回类型。

## 复查

在仓库根使用带 NumPy 的 Python 3。将 `$scan` 指向系统清单父目录，`$floor` 传 s14 的原始对照 TSV 以复核当时的弱空结果。脚本只读；省略 `--floor` 也能对照未修补的系统引用。

```powershell
$scan = '../wt_gpto/.ci/results/os004_scan'
foreach ($v in '328','342') {
    $app = "chatgpt$v"
    $src = if ($v -eq '328') { '../new' } else { '../v342' }
    $floor = ".ci/local/$app/floor-16.2.tsv"
    $params = @('--app', $app, '--bundle', "$src/x/Payload/ChatGPT.app",
                '--inventory', $scan, '--floor', $floor, '--verbose')
    python tools/library_calls.py @params
    python tools/library_calls.py @params --xplat
    python tools/library_calls.py @params --verify-meta
}
```

两版 CGF 和 XPLAT 的四次 API 检查已分别对照复跑，逐项核实清单中的报告行和 ObjC 候选行。两版的 S3 序号也已对照原始映像复核。更改数据表后应以 API 名重新定位行号。动态夹具、首屏和最终构建的证据见 [JOB F 交接](../HANDOFF_int.md)。
