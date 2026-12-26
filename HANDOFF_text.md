# JOB G · iOS 16 助手正文缺失

**独立宿主已复现并修复流式消息末块没有更新的问题。真机只剩编号的具体原因未证实。** 复现中可见文字在最后一项中途停止，未得到与原图完全一致的画面。原图有停止按钮，用户气泡换行正常，两个编号基线相距约 128 像素。单图无法证明设备、历史构建、停止流式输出或重新打开后的状态。

## 交付与合并

- 分支 `wip/int-text`，基线 `5132864`。已验证代码 `555041a67b3e9cba347a606dd9130009027acd65`。请合并该分支最终快照，避免逐个采用中间实验提交。
- 共享文件仅 `vendor/Observation/obs_support.c` 的 is_hosting 和 `shim/UnitCurve.swift` 的 value(at:)。新增 `shim/Markdown16.m`、`shim/T_Reply.swift`、`shim/T_TextKit.swift`、`gpt/STATUS_text.md` 和本文件。没有改 CI、打包脚本、其他交接或状态文件。
- 设备库构建 **51967826046**（txt011_build）在本分支基线上适用。合并 JOB F 时要用合并后的代码重新跑 build.yml，取同源三库。主库和 Observation 库都必须更新，单换一件不能交付全部修复。本轮 libswiftSynchronization 与 JOB D 同哈希。仅 JOB G 对 JOB D 没有更改 apps/、报告、原应用导入或资源，不需要因 G 重新打应用二进制补丁。若从 s12 / s13 直接升级，仍需按 JOB D 和最终合并配置重打；JOB F 的数据变化另计。设备包由 lead 制作。
- 设备库 compile.txt 为 904/904 实现、0 桩、0 缺失导出。与 JOB D 的 **51936974040** 比对 exported.txt，原 5,050 项全部保留，新增 18 个 CCMarkdownStats 相关符号，合计 5,068。missing_data.txt 的 304 行逐字节相同。没有设备自测入口。未制作 IPA，未验证设备签名和 iOS 16.6.1。

## 复现和修复

Observation 兼容桥原先仅对类名包含 `_UIHostingView` 的宿主发出合批 `setNeedsLayout`。UIHostingConfiguration 的单元格有独立的 SwiftUI 宿主。外层行的 body 可以读到最后的值，但变更未被提交到内部 UIViewRepresentable 和回调。下一次外部布局可能让旧内容突然追上。现在同一轮遍历也匹配 SwiftUI 泛型类名前缀 `_TtGC7SwiftUI` 和 `20UIHostingContentView`，保持类缓存、每帧一次的合批和背压。不主动调用 layoutIfNeeded，不重置列表，不重写正文或关闭动画。私有类名匹配只在所测系统核实。

另一个独立问题是 UnitCurve 对端点也二分。旧 easeIn 的 0 和 1 得到 2.4815418376575784e-24 和 0.9999999999999999。应用会与 1 精确比较，现对端点直接返回夹紧值。没有证据表明一单位末位误差会造成可见空白。修正端点后的负对照仍会漏刷新。

### 独立宿主证据

`sim.yml`，`CC_TEST_HOST=1`，无原应用。用 UIHostingConfiguration 的自适应 UICollectionView 单元格、Bindable / Observation、Group(subviews:)、VStack / ForEach、LazyState、单参几何回调、trait 注册、原生 sizeThatFits、TextKit 2 自绘、带双制表位的段落和 CADisplayLink。按 24 Hz 每次追加最多五个字符。两种 onChange 取值路径对照，测试回调消费参数。测试包含长 CJK 段落、英文编号标题和中英文两项列表。按 358 pt 可用宽度测 frame、祖先可见性、换行、独立完整排版的高度、内容交付和末行。暗色背景下读取合成测试视图的图层，与无覆盖色的新布局比较红通道逐行总和，另测透明到全显的 alpha。这组前后对照的截图只来自模拟器合成内容。

这是组件复现。单元格采用估计高度的 compositional layout，未还原应用解析器、流式切块决策、自定义滚动锚点、所有尺寸缓存或运行时开关。没有登录，也没有测试真实会话。

| 请求及 run | 观察 |
|---|---|
| txt001_frag164 **51961607991**、txt002_frag162 **51961626336** | 直接绘制各 8/8。无布局失效时透明、半透明、恢复后的总量分别为 0 / 288879 / 575458 和 0 / 289049 / 575796，均回到原值。 |
| txt003_reply164 **51962057312**、txt004_reply162 **51963433213** | 修前两种回调各 11/18。末块应为 61 pt，16.4 实为 41 / 21 pt，16.2 为 21 / 21 pt。无结束回调。每组还包括四项端点失败。早期像素参考图限于实测高度，不能据其总量认定未裁剪。 |
| txt006_cell164 **51964787113** | 扩大宿主遍历的模拟器实验，52/52。记录到 UIHostingContentView 位于 PlatformViewHost 和 UICollectionViewCell 之间。这个宽泛匹配没有保留。 |
| txt007_controls **51964821751** | 旧宿主规则下去掉 Group 仍为 15/18，原对照 16/18。换原生 State 或主动通知 cell.contentView 尺寸与布局，均为 18/18。 |
| txt008_before **51965651565** → txt009_after164 **51966191101** | `167a509` 到 `407b673` 只有 is_hosting 改动。同一套严格测试，参考图包含完整高度。修前新回调组行 body 48 次、finalRow=true，末视图只更新两次，收尾回调未到，高度 21 pt，末行 0/371625。旧回调组只出现三块，同期有 3310 ms 主线程长停顿。修后 23/23 + 23/23 + 16/16，末行均 371625/371625。每轮命中宿主数由约 2 变为 3。 |
| txt010_after162 **51966459327**、txt012_final164 **51968908114** | `555041a` 调整日志后各 62/62。两种回调均显示 [false, true]，末项为 3 行、61 pt，参考高度 60.861328125 pt。每组四块高度 61 / 48 / 41 / 61 pt，逐行像素差均为零，末块总量为 5215456/5215456，末行 371625/371625。两系统均有 cellHost=1、inCell=1、last=remove、pending=0。 |

结合对照，已复现的问题跨两种回调，不支持将其归为 s13 独有回归。未复验历史二进制的全部差异。最有区分力的证据是行已经读到终值、下层接收次数仍少且末行没有像素。真机也可能另有上色、裁剪或特殊内容分支问题。

## 两个版本的正文路径

依据为原始 ChatGPT.framework 的 Swift 关联类型与字段、ObjC 方法、导入和 arm64 调用点。下表均为 CGF 映像内十六进制偏移，左为 328，右为 342。类型能证明存在此分支，不能证明截图中的运行时选项。没有运行应用内的会话页面。

| 环节 | 328 / 342 | 证据 |
|---|---|---|
| 消息列表 | ac99960 / b1ffc38，b44af18 / bad99c8 | MessagesView → MessagesViewRepresentable → MessagesViewController。ChatCollectionViewController 有 diffable data source、ChatCompositionalLayout、cellSizeCalculator、top/bottom anchor、pendingVisibleItemAnchor 与 enforcePinnedBottomDuringLayout。 |
| 消息行 | ac9e004 / b205c3e，aca2a8a / b2093ae，aca2be0 / b209546 | UICollectionView.CellRegistration 与 UIHostingConfiguration<MessageRow…>，包括 fixedSize、CGSize 几何回调与弹性 frame 的变体。另有 UIHostingController 变体。MessageRowContent 经 ZStack、padding、VStack、Group(subviews:) 和 ForEach。 |
| 助手分支 | b8271c8 / bec02f4，b8281c0 / bec1334 | AssistantContentStackPart.Body 包含 MarkdownBlockStack、FreeThinkingPreviewRenderCompletionModifier、MessageLoadingIndicatorModifier、Bool 的 onChange。LoadingIndicator 在整块外施加 opacity 和浮层。MessageRowViewModel（b451800 / bae4324）存有 streaming 状态、TextFadeAnimator 配置和 TextFadeAnimationState。用户气泡另有分支。 |
| Markdown 块 | b83edb0 / bed4b4c，b83ed78 / bed4b14 | VStack → ForEachWithStableRoot 按 Int 标识 MarkdownResult.Item。文字分支为 MarkdownTextBlock，外有 padding、flexible frame、padding。栈回写 blockWidth。稳定根可用 UnaryViewAdaptor 或原生 AnyLayout 的 _LayoutRoot。UIViewRepresentable 对应 MarkdownTextBlockView。 |
| 段落、标题 | 881dcb8 / 8c87924，8822528 / 8c8c178 | paragraph 和 header 形成带字体、段落样式的 attributed text，走相同的正文视图。 |
| 有序列表 | 882adf0 / 8c94a0c，882b488 / 8c950a4 | 普通序号由 Int.description 加点（882afd4 / 8c94bf0），两侧有 tab，拼入富文本（882b0d8 / 8c94cf0）。tabStops、headIndent 在 882a2a8、882a2c4 / 8c93ec4、8c93ee0。标号和正文能在同一段里有不同的渲染属性。另有附件和分段分支。 |
| 测量 | 7c96c04 / 7ffe8b4，7cb19ec / 80197c4 | 原生 UIViewRepresentable.sizeThatFits 取 proposal.width，零宽可返回 nil，有限宽减左右 inset，按像素量化宽度缓存。可按内容收宽。高度来自 TextKit 2 布局与上下 inset，不是 proposal.height。NSTextContainer 的 lineFragmentPadding 为零。ensureLayout 和 usageBounds 参与计算。 |
| 流式显示 | 7cacd24 / 8014b04，7cae890 / 8016670 | ClosureDisplayLink 驱动主线程 common modes 的 CADisplayLink。drawRect 内也更新。进度和分段标志决定是设置前景色及下划线等 rendering attributes（7caeb30 / 8016910），还是移除前景覆盖（7caeb44 / 8016924）。后者没有显式失效布局。 |
| 绘制 | 7c9b498 / 80031ac，7c85098 / 7fec678 | 自定义 UIView 的 drawRect: 进入应用自有 MarkdownTextRenderer。7c8592c / 7fecf14 枚举 NSTextLayoutFragment，按 layoutFragmentFrame 和 renderingSurfaceBounds 与脏矩形相交，7cff558 / 8066f6c 调 drawAtPoint:inContext:。 |

### 兼容层实际参与的部分

- `SwiftUIObs.swift`、`ObsDyn.swift`、`vendor/Observation` 实现 Bindable、Observation 更新和 LazyState。读者按图属性登记，动态 body 经间接容器与 pump 刷新，昂贵重绘可引起背压。这无法保证每次追加单独绘制或保留原事务。宽度的 LazyState（7c9d5d4 / 8005330）借用 iOS 16 State 的位置与关联对象。原生单参 `onGeometryChange` 在调用端内联，结果类型为 `_GeometryActionModifier<CGFloat>`。此处不经兼容层双参数 `CCGeometryWatch`。
- `Containers17.swift` 的 Group(subviews:) 经 _VariadicView.Children 产生 CCSubview，沿用 iOS 16 子项身份与 trait 能力，不能保证新系统所有容器值和动态身份语义。此处未发现 ForEach(subviews:) 的静态拆分降级。聊天锚点由应用的 collection view 管理，未见主消息列表依赖兼容 ScrollPosition 或 defaultScrollAnchor。
- `SwiftUIView.swift` 的 `onChange(of:initial:)` 用旧系统回调接收新值和对应闭包，初始回调由 onAppear 和 started 模拟。可合并更新，不能保证重挂载顺序等同 iOS 17。反馈原因、Readiness、Bool、ParagenOptionRenderContext? 的变化都可能触发行级事件。没有证据显示它们逐字设置前景色。
- `UIKitTraits.swift` 处理 registerForTraitChanges(userInterfaceStyle)（7c999ec / 8001674）。依靠 traitCollectionDidChange: 和显式样式变更，子类跳过 super 时可能漏报。正文使用原生 UITextInteraction、layer.bounds KVO、TextKit 2 和 CADisplayLink。未见 UITextSelectionDisplayInteraction 替身或 UIUpdateLink 替身负责正文布局及淡入。
- `UnitCurve.swift` 的 easeIn / easeInOut（7cae528、7cae6ec / 8016308、80164cc）用二分法估算。部分强调色分支经 `Batch5.swift` 的 Color.mix（7caef28 / 8016d08）。两个 UIColor 已分别乘透明度，混色退化为动态 RGB 插值，不能精确复现 perceptual 色彩空间。

### 核对过但没有接入该正文分支的替代实现

- `Tabs18.swift` 中的 SwiftUI.TextRenderer 保留系统 Text，不调用自定义 draw。TextProxy 以补全提议代替真实测量，Text.Layout 没有实际行，GraphicsContext 对相关片段不绘制。`UI342.swift` 的 Text.LayoutKey 不产生真实布局偏好。328 没有此 Key 的导入，342 的 AnchoredLayout.layout 直接调用在 49f0a34 和 49f0da0，相关类型见 TibroMessagesSendCard。另有 LinkUnderlineTextRenderer 和 342 的 ActivityWave。两版未发现 SwiftUI.TextAttribute / customAttribute 的正文导入。应用自身的 MarkdownTextRenderer 与该协议分开。
- `containerRelativeFrame` 保持自然尺寸。双参数几何回调使用后台 GeometryReader 与旧 onChange。visualEffect 通过偏好值后置应用，scrollTransition 使用 identity。若调用这些替身，不能保证相对容器宽度、同步几何或逐帧相位。未见它们决定上表正文列宽。
- `Animation17.swift` 的 withAnimation completion / addAnimationCompletion 按是否有动画等待 0.4 秒或下一轮主队列，不跟踪真实事务完成或移除。numericText(value:) 忽略具体数值。`Keyframes17.swift` 按 TimelineView 时间采样，phase 用固定 0.45 秒。未见这些 API、contentTransition 或 TimelineView 负责上述文字前景色更新。

### s12 与 s13

`git diff 61bc6c1 3e94771` 的设备差异仅在 `SwiftUIView.swift`、`FocusDiag.m`、`ObservationRegistrar.swift`、`obs_support.c`。s12 回调拿变化前的捕获，s13 转交变化后的闭包。焦点记录限于事件、响应者、键盘和指定输入模型的 Bool，队列命中占用返回值另一位，设备 use_once 仍为 1。未发现直接改动 TextKit 绘制或刷新背压。测试仅替换两种回调实现，没有声称运行两份历史设备包。

## 最终回归

以下为同一套代码的结果。设备库、独立宿主与新增测试在 `555041a` 验证。应用进程的 `6717ef5` 和 `aec1845` 相对该提交只改本任务的交接或状态文件。最终 3,348 次断言通过，按运行次数统计，包含跨组和跨系统重复用例，不计上面的对照实验。

| 独立宿主 iOS | 流式与直接绘制 62/62 | 既有六组 456/456 |
|---|---|---|
| 16.2 | 51966459327 | 51968217325 |
| 16.4 | 51968908114 | 51968534612 |

每套系统 c 60、d 85、g 98、h 138、os 21、profile 54，核对各组的 fixture_checks.txt。复验用 `sim.yml`，每次独立 tag，`app=chatgpt342`、`runtime=16.2` 或 `16.4`、`taps=none`。新增组用 `wait=98`、`dump_at=95`、`extra="CC_TEST_HOST=1 CC_SELFTEST=reply12,reply13,fragment"`。既有六组用 `extra="CC_TEST_HOST=1 CC_OS_GROUPS=profile,os,c,d,g,h"`。

| 未登录应用 | iOS | a 183/183 | b 256/256 | f 139/139 |
|---|---|---|---|---|
| 1.2026.328 | 16.2 | 51973007400 | 51981085554 | 51984071134 |
| 1.2026.328 | 16.4 | 51978934762 | 51981712779 | 51985942799 |
| 1.2026.342 | 16.2 | 51972985778 | 51978952495 | 51983611610 |
| 1.2026.342 | 16.4 | 51973950933 | 51981537146 | 51985873117 |

- txt015–026 沿用 JOB D 的应用分组，全部 `taps=none`。a 含 scene cycle，b 含 safety。各组 wait / dump_at 分别为 236 / 230、260 / 251、200 / 194 秒。txt017 首次等待超时，用 txt017_recheck1 取回同一 run 51973950933。未另跑或重复计数。
- 12 次均核对系统、版本、launch 和 running 的 PID、主库及 Observation 版本、解析标志、checks.txt 和原始自测 DONE。每个应用与系统组合 578/578，未见 crash_summary 或 missing 报告。
- 两版均记录 `text: hooks=1`。328 的未登录界面触发了实际 Markdown 采样，例如 51978934762 中 box=342.0x40.0、width=342.0、lines=2、paint=1、cellHost=0、inCell=0。342 的这些运行未见 `text: v=`。不能据此判断登录后的消息行是否绘制。交接时未收到补充的真机日志或版本确认。

## 真机一次导出的判读

建议在新包冷启动后尽早复现。同一进程内观察流式阶段、停止后和重开会话，记录三个时点。取同一份 `GPTCompat16.log`，先核对 launch 的 lib 和 obs 均来自预期构建。日志本身不采集消息、输入内容、字符数、文本摘要或截图。诊断仅记录几何、事件、状态和累计次数。设备端不调用文本 getter，不保存颜色对象或范围。

1. 找 `text: hooks=1`。若为 0，检查 view、draw、layout、set、remove、enum、paint 的标志。没有后续行时不能推定刷新正常，可能未命中类、走了其他实现或尚未触发绘制。
2. 按 `v=` 区分视图实例，结合时间看 layout、draw 和约 1.2 秒后的 later。v 不是消息 ID，复用时可能仍是同一实例。inCell=1 且 cellHost=0 提示使用另一宿主或私有名不同。结合既有 perf 的 hit、drain、walks、hosts 观察是否有行更新但下层布局绘制不增长。perf 是进程级数据，不能单凭计数断定某一行已收到新消息。
3. box 为本视图尺寸，parent 为父宽，visible 为祖先矩形裁剪后的尺寸。width 是绘制时 TextKit 容器宽度，lineW 是采到的最大行宽。若 width/lineW 超出 box，先核对宽度提议、缩进和换行。extent 为最近一次绘制中枚举候选的包围框，若高度超过 box，检查高度失效与裁剪。visible 变小也可能是正常滚动。dirty 是重绘区域，frag 是枚举次数，paint 是实际片段 draw 调用次数，lines 来自已绘片段。局部更新的结果不一定覆盖全文。
4. alpha 和 pres 为模型层和呈现层的祖先透明度乘积，hidden 和 mask 表示祖先状态。若模型为 1 而 pres 长期接近 0，检查动画。set、clear、mid、full、remove 是前景覆盖操作次数，last 仅表示最后一个操作，pending 是上一次 draw 返回以后发生的操作数。持续 clear/mid 且未 remove 支持查淡入进度。later 仍有 pending 时关注显示请求未消费。若布局和绘制均充分、已 remove 且 pending=0，优先复核实际属性或片段绘制。paint 不证明最后的像素可见。
5. 仅在 iOS 16 安装。原方法照常执行，只跟踪目标 UIView 绘制及该作用域中识别的 manager，延后采样使用弱引用。进程上限 240 条采样，其中不含前景操作的最多 72 条，延后检查最多 100 次，另有安装和封顶提示。限制 12000 次绘制、60000 次前景变化，最多看 32 层祖先、每次前 128 个绘制片段及前 128 行的宽度。采样间隔和预算会漏掉事件。

## 参考与边界

机主提供的 Encore-Lite `af53e2a` 的 docs/RUNTIME.md 提醒检查 Observation 图失效后的宿主调度、UIKit 自适应高度、TimelineView 布局重入、TextRenderer 行片段和 TextKit 2 渲染属性更新。这里靠本项目的独立宿主和两版调用点验证，沿用原有的 Observation 遍历。没有采用对 UITextView 强制重排、定时重刷模型或改动 lineRef 的方案，没有执行或复制参考工程代码。
