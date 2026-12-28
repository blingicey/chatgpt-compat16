# ChatGPT 342 在 iOS 16 的布局核查

## 交付判定

本地提交图显示，wip/s18 已用 71ff0d6 合入本线 46ea68c，无需再摘取产品补丁。已合入的修复包括按视口开关裁剪、相对尺寸、横向分页首次测量与重排，以及拟合弹层。按依赖顺序的提交见 [状态文件](STATUS_layout.md)。后续 69c1ff8 没有消除末页差异。d7e1a78 的重建尝试已由 833a5ab 撤回，三者均不建议合入。

* 三版裁剪对照中，**卡片可见宽度从 106 恢复到 130 pt**。货架列和整页在 240 pt 视口内从 10 恢复到 240 pt。固定页宽时，商品图链从第 0 页跳到第 6 页再返回，位置与系统对照一致。
* **变宽后长跳仍有末页偏差。** 在小宿主将 20 项横向懒栈从宽 240 变到 300 后，连续长跳至末端，16.2 独立原生对照左缘为 45 pt，替换条为 296.67 pt。这个复现不含位置绑定。另一次带绑定的诊断末页可见框一致，滚动偏移和总宽仍有差异。没有据此断言真机页面一定错位。
* **主线已有后续改动。** 本地 wip/s18 的 a3d7d94、7f5b21d 已分别改用自然高度和主队列更新，保留 ApprovalSheet 自有高度，并支持带包装视图的分页。f81987f 的 Misc17.swift:214、223–252 和 SwiftUIView.swift:217–275 可供定位。此表的文件链接及模拟器数字仅对应 wip/layout。

## 可复查范围

基线为 `wip/layout` 的 `8d5eeba`。本表针对五个 thin arm64 镜像和应用绑定的兼容入口。沿用 COVER 的分组边界，包含状态、事件、环境和图入口，避免只看名字中带 View 的函数。下方 187 个目标来自 447 个不同符号。同一符号可以出现在多个镜像。另有 199 个不同的界面相关 NULL 符号。脚本重新核对每一项是否在对应 `genuine_*.tsv` 或 `relocated_*.tsv`，逐条核对原始 B/BL、单跳跳板、桩和绑定。12,630 条分组调用和 1,671 条 NULL 调用合计 14,301 条。仅元数据、字段、关联类型和见证记录不计作直接调用。没有反推分支的实际执行次数。

[逐调用记录](layout_calls.tsv) 列出镜像、调用和函数起始偏移、参数及候选模块。偏移为十六进制，CGF 基址为 0。~ 表示通过调用者推测，^ 表示相邻同模块区间，? 表示未解出。参数中的 ~ 表示同函数前序 getter 候选。枚举分支、寄存器间接传值、泛型见证及动态选择器不能全部静态还原。普通事件不解码业务值。脚本不存储指令、应用字符串、资源、网络地址或输入内容。

### 复查方法

从工作树根目录运行。第二、三个参数为独立 COVER 扫描产物和它的调用记录，后者可由该工作树 `gpt/cover_scan.py` 对相同原始镜像生成。只读取 COVER。报告保留手写结论，重建索引和明细。

```text
python gpt/layout_report.py ChatGPT.app ../wt_cover/gpt ../wt_cover/.ci/local/sites.json gpt
python gpt/layout_support.py ChatGPT.app ../wt_cover/gpt ../wt_cover/.ci/local/sites.json gpt
python gpt/layout_exports.py before/layout_exports.txt after/layout_exports.txt
```

`layout_scan.py` 追踪参数准备，包括常量、SwiftUI getter、短的寄存器搬运函数、分支桩和部分浮点数。直线扫描可能混入其他路径，关键处另按地址复核。所有参数说明仅针对这一版。分支汇合、动态捕获和输入依赖保留为条件。脚本按 COVER 原始行和当前文件差异定位，多重重载要以明细区分。原生 `ViewThatFits` 构造器和元数据由 CGF 直接导入，不在这批替换中。构造点 1be8124、39701d4、4e52b0c、5f24620、6dc4928、7ce4364、18f317c 取 H。16507f0 经 1650f4c 组合 H 和 V，95973d0 根据分支取 V 或 H。16507f0、18f317c 经 7c75e40。16 上的 `Layout._makeLayoutView` 默认入口另列，不替代该原生控件。

### 对五个镜像的独立复核

[layout_support.py](layout_support.py) 另从十份绑定表出发，用 NumPy 对五段 __text 内的 B/BL 逐条求目标，再以 LC_FUNCTION_STARTS 识别跳入绑定桩的单指令函数。对 COVER 集合按符号和源地址逐项求差，两个方向的差集均为空。下表把公共跳转单列，避免一次调用沿途经过多个地址而重复计数。

|镜像|去重后的 B/BL|单指令公共跳转|
|---|---:|---:|
|MAIN|6|0|
|CGF|14,253|214|
|XPLAT|37|3|
|EXP|5|1|
|FIN|0|0|
|总计|14,301|218|

[辅助调用记录](layout_support.tsv) 单列 424 个调用点。它们在首表的 187 项之外，按几何依赖选取。构造参数、测量查询和绘制项会影响上层布局，不把一次数值读取计为一次额外渲染。

|依赖|直接调用|应用侧可见风险与处置|
|---|---:|---|
|GeometryProxy.frame / bounds|108 / 20|CoordinateSpaces.swift:68、72。前者转原生 16 枚举。后者返回 nil。按同函数最近 getter，20 处中 11 处候选为滚动区、8 处为命名空间、1 处不明。Spaces 342c504、342c578 分别见 H、V。没有可靠的同步上级尺寸，不能用本行大小、屏幕大小或跨实例全局表替代。滚动遮罩和按可见度作出的布局选择保留风险。|
|CoordinateSpace.scrollView|23|不带轴 11，H 4，V 8。当前合并为同名空间。没有显式声明该空间时结果可能相当于 global。不能从现有页面的点击测试推断坐标一致。|
|ScrollGeometry|122|30 次 contentSize、23 次 containerSize、28 次 contentOffset、32 次 contentInsets、9 次 visibleRect。Scroll.swift 取 UIScrollView 的 bounds 和 adjustedContentInset。嵌套、横向从右至左的读值和瞬时过滚未逐页验证。|
|ContentMarginPlacement / ListSectionSpacing|87 / 24|前者为 scrollContent 74、scrollIndicators 9、automatic 4。后者 compact 3、default 1、custom(0) 10、custom(24) 5、8、12、32 各 1、寄存器或字段传值 2。构造点和 View 修饰器调用数不要求一一对应。|
|Form.proposedSize|1|2c24984 在自定义面板路径，保留原有未约束提案。这条路径另有显式 detent，未覆盖它，未验证其他宽度类别。|
|TextProxy.sizeThatFits / Text.Layout.isTruncated|1 / 2|551988 仅按提案补值，49f0aa8、49f0af8 取截断标志。16 上绘制仍用原生文本，代理未给出排版引擎的真实截断结果，不能证明这些查询在设备上执行。|
|PHPickerConfiguration.edgesWithoutContentMargins|2|2399ef4 读回 0，7e5c290 写 raw 15 被忽略。16 的系统照片选择器不提供这项边距控制。未改系统选择器和内部网格，未验证贴边效果。|
|Charts.annotation / SectorMark|3 / 1|20d248、20d5f0、213494 为 center，前两处 spacing=nil，末处 0。原生 16 注解沿用位置和间距，溢出策略未映射。211488 扇形标记为空图元。未重绘数据图形，不能据外框推断内容等价。|
|UIView.LayoutRegion|30|全部为弱绑定。bar 5、safeArea 2、margins 3、insets 查询 9、guide 1、元数据 10。1a1c3e0 为 44，4a00724 和 4a007dc 为 48。另有 CGF、XPLAT 的 UIScrollEdgeEffectStyle 弱类引用，不为它们添加位置补偿。|

## 先查的宽范围入口

### 相对尺寸

22 条调用均在 CGF。长度 L 是最近容器相应轴的可用长度。H 表示水平，V 表示垂直。只设置指定轴，未指定轴应把提案交给原内容，子项的理想长度、显式对齐线和相邻间距不应被额外的栈或前景测量视图改变。

|CGF 调用|参数与位置证据|可见差异|
|---|---|---|
|2f8e34c|OverviewCardShelf，H 居中。307c930 读 ScaledMetric，取与 L 较小者。2f8dd20 取 H，2f8dd50 经 5101bc 构造 ScrollView，2f8dd9c 取 hidden，2f8ddc0 设指示器，2f8ddfc 固定垂直，2f8de24 不裁剪，2f8de84 为 bottom 0 scrollContent|两项一列和余下一项的列宽、后续起点|
|394a1d4|批注输入，V 居中。3c680c4 先减 16，再限制最小 44 和捕获的上限|输入区可用高度|
|4d9f010、4d9f0e0、4d9fa1c、4d9fe58|消息列表候选，V 居中。4e1e38c 或 4e31f94 转入同一函数，max(0,L−捕获量)|空态和占位高度|
|57afb20、655fcd4|加载内容与起始建议项候选，H 居中，分别读常数 0.4 和 0.7 乘 L|卡片宽度|
|7ce3eac|MessageInputUI 候选，V 底对齐，L 乘 55f8e74 的结果|底部内容位置|
|1479f8c、23d5f30|H 居中。前者 count 2、span 1、spacing 12。后者 count 和 spacing 分别取 x24+8 与 +16，span 1|引导和重排网格列宽|
|b79a7c、61eb0a8、63f7994|H 居中，前者对应 ProductImageCarousel 的 LazyHStack 和分页行为|页宽与翻页落点|
|8f7b50、8f7be8、7cc3000、1bfbe8c|V，前三处居中，末处从实例读对齐值|空页、问题卡片和对话首页纵向占位|
|15fdb1c、30c69b8、31b2074|Flashcards、文件库候选，按条件 V 或空集合，top|空轴必须保持原尺寸|
|2b0c798|MemoryCitationDetailView 候选，H 与 V 取并集，top|居顶内容及两轴填充|

商品图链可进一步核对。b78ce4 取 H，b78d68 构造 ScrollView，b78dd4 设 paging，b78e90 绑定 id，b78f64 隐藏指示器，b78fe8 设 basedOnSize H，b790d0 监听滚动阶段。内部 b7988c 建垂直居中的 LazyHStack，b798b4 开启 scrollTargetLayout。61e9cc4、61e9dd8、61e9e74、61e9ecc 也可见 H、paging、id 和隐藏指示器。63f7994 前为 Color.clear，外层随后另取 center。未将图像浏览中所有 paging 都解释为相对页宽。

#### 容器归属和复用范围

[layout_support.py](layout_support.py) 的 FRAME_PATHS 逐处验证 12 条路径。从相对尺寸调用所在的函数开始，按直接分支或 ADR、ADRP + ADD 的闭包地址逐层回查，最后一处引用必须在相应构造器之前。该检查核实代码关联，不证明运行时一定走过这个分支，也不能跨越所有间接分派。下表覆盖全部 22 处，各模块名均为候选。

|模块|调用位置|可以确认的容器和限制|
|---|---|---|
|ChatGPTCommerce、ChatGPTMessages|b79a7c、61eb0a8|分别在 b7988c、61eaa34 的 LazyHStack 内容路径内。前者可再追到 b78d68 的横向 ScrollView。|
|ChatGPTCalpico|4d9fa1c、4d9fe58|4d9ee70 取闭包入口，4d9ee90 构造 LazyVStack。闭包经 4e1e460 进入 4d9f100，后者在 4d9fb38 调入 4d9fd60。|
|ChatGPTCalpico|4d9f010、4d9f0e0|同一函数内已先构造完 4d9ee90 的栈。没有把这两项算作懒栈行。|
|ChatGPTSpace|2f8e34c|2f8dfb4 的 Group(subviews:) 内，外经 2f8dd50 的水平滚动容器。307c714 读取 top，2f8e25c 读取 leading，2f8e2fc 读取 center。宿主复刻分组、固定纵轴和限宽，未覆盖不等高列的顶部对齐。|
|ChatGPTFileLibrary、ChatGPTConversationHome、ChatGPTConversationStarterPromptsUI|30c69b8、31b2074、1bfbe8c、655fcd4|可追到 30c63b4、31b17d0、1bfb944、6554404 的 ScrollView，未证为懒栈行。|
|ChatGPTNovaRoot、ChatGPTFlashcards|23d5f30、15fdb1c|前者可追到 23d5a8c 的 ZStack，后者同函数出现 15fdad0 的 VStack，未证更外层。|
|ChatGPTCustomInstructions、ChatGPTMemory|1479f8c、2b0c798|1479c8c 取闭包地址时已过 14799bc 的 List。另一路 2b0cc3c 的 ScrollView 与 2b0c55c 没有核实到直接闭包链。两项均不按懒行推断。|
|ChatGPTCodex、CodexRemoteThread、ChatGPTCalpicoRooms|8f7b50、8f7be8、394a1d4、57afb20|未确认懒栈归属。|
|ChatGPTMessageWidgets、ChatGPTMessageInputUI|63f7994、7cc3000、7ce3eac|分别为透明背景、问题卡片和输入区候选，未确认懒栈归属。|

仅 2 处横向、2 处纵向有明确的懒栈内容路径。剩余 18 处归属不能据此排除。20 项变宽测试和 24 项固定分页往返均为横向。未对 200 行 LazyVStack 执行两轮往返，不能据横向结果保证聊天滚动没有漂移。

### 裁剪、边距和高版本入口

* 58 条裁剪调用中 48 条直接传 true。206a978、4c0144c 为共享尾调用，能在上游看到静态和动态传值。其余八处来自布尔位、字段、索引或函数返回，需支持运行中开关。1ecd3bc 和 1eced54 同处 NovaLightboxPager 候选函数。不能仅因进入过不裁剪状态就把整个窗口或所有内层滚动视图永久改掉。
* 长度版 contentMargins 有 86 个调用点，包括 XPLAT 两处。按边为 top 27、bottom 24、horizontal 23、vertical 8、all 1、leading 1、trailing 1、horizontal 或空 1。按 placement 为 scrollContent 74、scrollIndicators 8、automatic 4。2ab6674 以容器宽度减 220 后取非负半差，4941a7c 则减 48。343bbb8 在数组数大于 1 时取 nil，否则 16，四页窗口对照使用本分支 nil 回退的 16 pt。动态值列寄存器、字段或辅助函数，未假设运行时输入。另有 EdgeInsets 版 7 处和 SafeAreaPaddingModifier 构造 34 处、元数据 11 处。93229e0、9c7550、9c75d0 可见可选长度的 nil 标志。分开记录内容、指示器和 automatic，不能把前两者合并。正交轴撑大及 Library 页签复刻由负责人处理，本分支不改这两个修饰器。
* 以下为弱入口。仅凭桩或类型引用不能判断 iOS 16 会进入相应分支。不为它们添加新导出，也不对未执行的高版本界面补固定尺寸。

|入口|调用证据|判定|
|---|---|---|
|contentMargins(for:edges:alignment:)|24c5cf8 按 w19 低位取 horizontal 或空，3cec700 通过元数据偏移读实例字段，92d5920、16e92fc 分别 horizontal、leading。均为 container、alignment=nil。3cec52c、933aed8 由 GeometryProxy 查询 horizontal|和已替换的长度、EdgeInsets 版本不同|
|ToolbarContent.contentMarginsRemoved|9582990 取 w19 低位|动态开关，未替换|
|safeAreaBar|4d45908 传垂直边 raw 1、center、nil spacing。9595f10 透传边、对齐与间距|与 iOS 16 safeAreaInset 分开计|
|scrollEdgeEffectStyle / Hidden|9597298 从 x25、x24 取样式和边，95970a4 取 w23 低位及栈中边集合|未替换，不改视口|
|GlassEffectContainer|CGF 13 处，另一镜像 1 处。可辨认 nil、0、8、16 和动态间距|玻璃效果参数不当作普通栈间距|
|Section.create(isExpanded:…)|CGF 187 处，XPLAT 1 处|弱工厂和强 Section 元数据分开。16 上内联构造仍依赖四字段顺序|

#### 间距实参补查

安全区修饰器的 34 个构造点均以间接地址传入可选 EdgeInsets。清单按 top、leading、bottom、trailing 记录，all(n) 表示四项先均设为 n，再按边集合取值。13 处确定为等长常数，0、8、12、16、32、88 各 1 处，20 有 3 处，24 有 4 处。30c5df0 的文件库目录候选明确为 horizontal 和 0。2689b88 的四项分别为 32、20、20、20。28f1f28 与 5edb7f8 的可选标志为 nil，另有 18 处为条件值、字段、函数结果或上游转发。不能从 nil 推出应用要求 16 pt。

会话浮层候选 CGF 197b75c、197b7a8 分别取 −d1、−d3（197b724、197b770）。当原值为正时，主线 f81987f 的 Misc17.swift:361–362 和 Scroll.swift:1443–1444 会将负宽截为 0，spacing 也是 0。未在设备上验证是否触发。按分工未改该修饰器。 两个取负点均经 283030 将 d8 复制给 d0，再调用 EdgeInsets._all。应区分允许负值的 spacing 和不接受负宽的占位框。这里仅核实参数与源码的关系，不能据此认定存在可见回归。

contentMargins 的 EdgeInsets 重载有 6 处 scrollContent、1 处 scrollIndicators。c678c4 虽传 12、0、12、0，边集合仅取 top。23df5dc 将 GeometryProxy.safeAreaInsets 的上下边交给指示器，不能再给内容加一遍。其余字段和分支见逐调用清单。

### 停靠、滚动位置和弹性轴

* scrollTargetBehavior 共 16 处。b78dd4、1eb8e58、1ec1394、1ecdbdc 直接构造 paging。63e8408 是转发点，61e9dd8 构造 paging，经 61e9e04 到达它。其余 11 处为 viewAligned，邻近 limit getter 分别为 automatic 7 处、always 2 处、alwaysByOne 1 处，另有 6ceadec 随 6cead54 的条件取 always 或 automatic。Scroll.swift:1297–1328 仅能按已挂载行的目标位置近似停靠，always 和 alwaysByOne 分别按最多 3 个和 1 个位置限制，未证与原平台在快速滑动时相同。
* scrollPosition 的 id 绑定 17 处。b78e90、61e9e74 等 7 处 anchor 为 nil，9 处为 center 或其候选，6ceaec4 按 6ceae60 的条件选择 leading 或 center。位置对象绑定另有 14 处，其中 11 处为 nil，1ecdcac 为 center，25ce9e8 候选 top，3a2f22c 取 top 或 center。空值标记与同函数先前的 defaultScrollAnchor 分开解码。
* scrollBounceBehavior 的 141 个直接位置中，120 处 V、17 处 H。其余 4 个共享尾调用分别从 x1、x20、x26、x1 转发。已查 11 个上游地址，其中 206a770 可同时来自 H 和 V。5101c0 是默认 V 的辅助函数，d77598 就算上游 ScrollView 是 H，也不能把这次弹性调用计成 H。策略候选和具体上游见逐调用记录，未修改手势处理。

### 列表、导航栏和分区

* View.listSectionSpacing 的直接调用共 6 处。27fc238 为 grouped form 的 compact。2c254f4 为 grouped form 的 custom(24) 或默认选择。3cec39c 的 plain list 和 878b104、878b35c 为 custom(0)。878bae0 为动态间距。原生列表是否读取自有环境键需要分开判断。应用按双修饰器的固定类型布局读取和释放返回值，不能直接换用 16 上的同名符号。layoutspacing 对比无标题 plain 分区与连续行。这个对照不验证分组表单的节间留白。
* 32 处 scrollTargetLayout 传 true。模型选择器候选中 labelsVisibility 唯一直接调用 raw=2。CGF 只导入 inline 标题模式的常量 getter。49 处 toolbarTitleDisplayMode 有 45 处见邻近 inline，另两处在 282ee14、282fc30 和 2f441e8、2f44420 的上游见 inline。150b244、259d69c 为共享尾调用，实参未确认。toolbarVisibility 与 toolbarBackgroundVisibility 的 58 个调用分别记录栏位候选和 raw 值。运行期条件不能由同函数内最后一个 getter 唯一确定。

### 弹层

7 处 presentationSizing 中 b8a17c、1d8ac60、2cb9e98 走 page。2398e98、394e6a4 走 fitted。54c66b0 走 form.fitted(horizontal: false, vertical: true)。2c24910 自定义尺寸伴随显式 detents，保留原选择。窗口实测限定在紧凑宽度 iPhone 小宿主。未测 iPad 的浮窗宽度、键盘和真实媒体内容。

## 窗口对照

使用 CC_TEST_HOST=1、CC_SIM_OFFLINE=1 的小宿主。以 UIView.convert(bounds,to:window) 取坐标，对照行只允许减去两个固定槽的间距，四个分量分别容差 0.51 pt。first 为标记第一次非空 layoutSubviews，和稳定后的 frame 分开记。裁剪另取实际祖先的裁剪区域交集。导出清单仅保存兼容库公共符号的摘要。

首轮 e7e8e0f 中 16.2 和 16.4 在 240 pt 页宽下实测 10 pt。直接返回 frame 的 _ScrollViewBoundsModifier 实验记录 AttributeGraph cycle，没有 DONE。该实验未用在设备代码。16.1 未到场景。第二轮 181c333 改为按实际货架链测量，补充可见范围、弹层、标签和分区。后续逐轮结果见 STATUS_layout.md。

### 基线和修复过程

以下为已读到的各组结果。单组通过和当轮整个 workflow 成功分开判断。坐标以 pt 为单位。layout02 使用 181c333 的宿主及原始产品实现，layout03 使用 f05872d。layout04162 使用 9712769，layout05164 使用 7b62006，layout06161 和 layout06162 使用 151db6a。

|入口和对照|旧实现观测|后续观测和边界|
|---|---|---|
|[裁剪](../shim/T_LayoutClip.swift) · 两个相邻横向条嵌套在纵向视口，参照条直接设 UIKit 裁剪|三版 15 项通过、4 项失败。130 宽的卡片仅显示 106，偏移 12 后显示 94|layout03 三版各 19 项通过。双请求版本在 16.1、16.2 的 layout06 和 16.4 的 layout05 各通过 25 项。初次、只剩一个请求、恢复及再次关闭裁剪的可见宽分别 130、130、94、130。兄弟和外层保持裁剪，行与视口身份保持，内容偏移与参照一致。未比较渲染器的逐像素阴影。|
|[货架、分列、纵轴和懒分页](../shim/T_LayoutFrames.swift) · 原生对照显式给出容器宽高|三版 layout02 各 4 项通过、23 项失败。240 的货架列及整页只有 10。懒加载对照改变宽度后会使用估计长度，不能按偏移除以新页宽猜页号|layout03 三版首次测到 240×18、240×30、114×28、56×68。变宽至 300 时限幅货架列 256，双列各 144，四种标记的对象身份均保留。滚动到 1800 后存在重用问题，见下文。|
|[指定轴和边距](../shim/T_LayoutAxes.swift) · 原生固定框与相同 inset|三版各 3 项通过、5 项失败。两轴请求仍只有内层 42×16。layout03 高度修复后宽度仍为 42|b68fbd3 后，layout04162、layout05164、layout06161 各 8 项通过。264 扣除左右各 12，再乘 0.7，结果 168。两轴填充 210×64 并居顶。底对齐变换和空轴保持均通过。没有与负责人另改的边距版本联测。|
|[商品图分页](../shim/T_LayoutPager.swift) · 真实 id 监听链与直接 240 宽的系统页|旧实现的分页宽度失败来自 layout02，未把后加的全链用例计作旧版实测|layout05164 与两个 layout06 各 10 项通过。0 → 6 → 0 页，检查可见框、初次宽度、0 → 1440 → 0 偏移及同一滚动对象。|
|[弹层](../shim/T_LayoutSheet.swift) · 原生 height detent 与同窗依次呈现的两类拟合|layout02162 与 layout02164 的旧版均为 787 高，对照 242、302。layout02161 原生层未挂载。后续三版另测旧版原样返回的负对照，均重现 787|layout05164 与两个 layout06 分别通过 fitted 的 11 项和 form.fitted 的 16 项。测量 180、240 两种内容高及上下各 14 内边距，窗口内面板为 242、302，位置与原生一致。变高期间内部标记未替换。测量为显示稳定后，未证首帧动效。|
|[子项、分区、空态和标签](../shim/T_LayoutGroups.swift) · 普通 HStack、由独立库构造的原生 Section、显式间距的 VStack 和直接 TabView|layout02 四页标签各 8 项通过。16.4 另通过 9 项分组检查，16.1、16.2 分组超时|layout03 三版各通过 9 项分组和 8 项标签检查。初期标签组复用旧宿主 44 的测试值，9712769 起按 343bbb8 的实参分支。layout05164 的标签组超时 49.493 s，不作尺寸判据。|
|[无标题分区](../shim/T_LayoutSpacing.swift) · 连续三行|基线未加入这个对照|三版 plain 的 custom(0) 各 3 项通过。分区标题、页脚和实际 grouped 间距未由此证明。|

### 首次放置和重排

* 直接从 _ScrollViewBoundsModifier 返回 frame 的实验报循环。改用仅在背景产生偏好值的形式。滚动视口的原点不写入状态，尺寸仅保存被请求的轴。仍有未识别的外部容器，尤其是最近祖先为窗口、导航栏或非滚动面板时，不猜测屏幕长度。
* 独立的 GeometryReader 延后写宽实验在 layout03 有挂载键，却没有取得非空的第 0 项。此前把键缺失作为一种可能，挂载追踪排除了这个解释。后续 [layoutprobe](../shim/T_LayoutProbe.swift) 对照单子项 Layout 和按环境读宽，条目初次放置和偏移 1016 后都测到 254。它是独立实验，不代替使用公开入口的 layoutframes 和 layoutpager。
* layout03 的偏移均为 1800，但测试条挂载 19、20，对照条挂载 117、118，减去对照键前缀 100 后不匹配。b744b38 将首次提案限于直接挂 paging 的水平 ScrollView，避免把全局屏幕宽度当作最近容器。layout04162 两边都挂载了第 7、8 项，同一页首次宽 300、偏移 1800，左缘仍为 38.67 对 −33。
* 39a37fc 只刷新每页采用的宽度，未消除这项偏差。layout06161 与 layout06162 在 240 宽时内容均为 4800，改为 300 宽后测试条为 4920，对照为 4860。7304c17 对实际滚动视口和页面同步提交宽度。没有给 contentOffset 补常数、重建行 ID 或强制跳回某页。

### 延伸到最后一页的检查

1. 46ea68c 在三版均通过当时的 35 组、357 项，包括 24 个原有组的 212 项。变宽前的内容长度 4800，变宽后 4860，重用页左缘 −33、宽 300、偏移 1800，均与当时对照相同。日志还显示这时的内容总宽为 4860 对 4974，原有 357 项没有断言这个读数。
2. 0604ea5 增加 9 项检查。在 1800 位置再等 0.65 s，随后长跳至 3300，最后到两个视口各自的末端。每步分别比较实际挂载页的窗口框、contentSize.width 和 contentOffset.x。layout08161 在新增检查有 5 项失败。中途两个可见页位置相同，内容宽为 4860 对 4974。到达各自末端时，左缘 296.67 对 45，宽度估值 5112 对 4974，偏移 4560 对 4674。
3. 69c1ff8 在已经拿到父宽的整页上去掉行内重复测量，并限制环境值向内传播。此时的差异仍含末页左缘和偏移。这里的参考条显式指定了页宽，但自身也经过兼容层的 scrollTargetBehavior，不能据这组差异直接认定系统原生末页的左缘应为 45。
4. 22558fb 加入同窗诊断。234f00b 保留上述 9 项检查，参考分页条只用 ScrollView、LazyHStack 和显式宽度。参考货架改用直接分列，参考边距只用系统 safeAreaInset，裁剪参照条也去掉目标布局修饰器。修复判据以独立原生对照为准。
5. layout09161 在 69c1ff8 仍有 5 项失败，layout09162、layout09164 各有 4 项。三版原有 24 组各 212 项均通过。layout11162 的纯原生对照与旧参照在该例测得相同的末页左缘 45，仍有 4 项失败。去掉对照条的兼容修饰器本身没有消除偏差。
6. [layoutstudy](../shim/T_LayoutProbe.swift) 是额外的独立诊断，不计入 35 组。layout10164 记录 29 项通过、11 项失败。五条纯色条初始宽度均为 4800，变宽后均为 4860。偏移到 1800 时，原生显式宽度和从 GeometryReader 直接给行构造器传宽均为 4974，两种环境传宽和带位置绑定的条均为 4860。末端时两种环境传宽的左缘为 296.67，另外三条均为 45。带位置绑定的条尽管左缘相同，内容总宽仍为 5068 对 4974。这些是不同投递方式的观察，不据此认定 SwiftUI 内部算法。
7. d7e1a78 曾对能识别的横向 ForEach 直接行把宽度写入行内修饰器，保留原数据和 ID 路径。layout12164 仍有 5 项失败。833a5ab 已完整撤回这次试验，保留各段断言。该试验不等同于把宽度直接作为系统 frame 的实参。

### 理想值、伸缩、对齐线和间距

[layoutmetrics](../shim/T_LayoutMetrics.swift) 在 16.1、16.2 的 layout06 和 16.4 的 layout05 各 20 项通过。对相对行、关闭裁剪的水平条、单一 Subview 和空态各比一次窗口坐标。另取六种提案的两轴结果、leading / trailing / top / 首末文本基线，以及同一个相邻文本在水平和垂直方向的正反间距。六种提案为未指定、只给宽 0、只给高 0、只给宽 600、只给高 600 和实际父提案。没有在测量期间把读数写回视图状态。

|16.2 样本|理想宽×高|只给宽 600 的宽|只给高 600 的高|解释|
|---|---:|---:|---:|---|
|横向相对宽度文本|210 × 20.33|210|20.33|宽度固定，未请求的轴随文本|
|纵向 fixedSize 横条|20.67 × 20.33|600|20.33|横向接受提案，高度保持内容大小|
|Group 单一子项|20.67 × 20.33|20.67|20.33|保留原文本理想值和显式对齐线|
|空态单一标签|68.67 × 68.33|600|600|标签外各边 24，外框双轴可扩展|

这些数字来自合成标签及系统对照，未测量真实图片、应用资源、用户内容或 17/18 设备。对照项目相同只证明相应链条和这些提案，不能推广到所有视图、字体、手势、横竖屏或键盘过渡。

### 运行和导出核对

数值为通过项数 / 失败项数，组数以每个组的 DONE 行计。每轮的逐条 FAIL 与汇总分别计数后比对。耗时超限也可能记作失败，基线总数不代表所有失败均为布局差。原有组一栏仅在 24 组全部到齐时列数。标为“待回传”的记录不用于任何通过判定。

|中继标签|运行编号|提交|组数|全轮通过 / 失败|原有组通过 / 失败|失败组|主库导出数|
|---|---|---|---:|---:|---:|---|---:|
|layout02161|52204533359|181c333|7|30/35|—|见基线分项|5505|
|layout02162|52203808269|181c333|7|37/38|—|见基线分项|5505|
|layout02164|52204617841|181c333|7|46/37|—|见基线分项|5505|
|layout07161|52212553032|46ea68c|35|357/0|212/0|—|5513|
|layout07162|52212571264|46ea68c|35|357/0|212/0|—|5513|
|layout07164|52213273747|46ea68c|35|357/0|212/0|—|5513|
|layout08161|52214791798|0604ea5|6|102/5|—|layoutframes|5513|
|layout09161|52217249812|eda791e|35|361/5|212/0|layoutframes|5513|
|layout09162|52215949767|eda791e|35|362/4|212/0|layoutframes|5513|
|layout09164|52215630171|4143db1|35|362/4|212/0|layoutframes|5513|
|layout10164|52218119629|22558fb|4|91/15|—|layoutstudy、layoutframes|5515|
|layout11162|52218543625|234f00b|35|362/4|212/0|layoutframes|5515|
|layout12161|52222894030|719e4fa|—|待回传|—|—|—|
|layout12162|52223388620|719e4fa|—|待回传|—|—|—|
|layout12164|52222261016|719e4fa|35|361/5|212/0|layoutframes|5515|
|layout13164|52225650039|7b4d0db|—|待回传|—|—|—|

标签后三位表示系统版本。layout07 是主线已合入的本线版本。layout08 开始检查长跳后的估算长度、可见框和末端偏移。layout09 与 layout11 的产品源相同，后者使用独立的原生对照。layout12 是已撤回的试验。layout13 只复测撤回后的七组重点对照。layout10 中的 layoutstudy 只用于区分不同的宽度来源。

24 个原有组分别为 spaceshelf、relativeframe、library16、space16、spacegraph、scroll、scrollmeasure、scrollanchor、scrollintent、scrollsettle、targets、stackids、targetmotion、edgehold、rowalign、rowidentity、containerrows、sectionmenu、listspacing、tabstyle、tabstylesys、tabs、os16ui、layout16。每个 35 组的完整结果都包括它们。表中有回传的各轮 stderr 未检出 AttributeGraph: cycle。直接返回 frame 的早期废弃实验不在此表中。

以 181c333 的模拟器小宿主为基准，产品源码与 8d5eeba 相同，已带首批测试入口。按系统版本分别对照 nm -gUj 输出的去重符号摘要。表中列有导出数的各轮 libGPTCompat16、libswiftObservation、libswiftSynchronization 均无移除，后两者分别保持 76、39 项。missing_exports 为 0，missing_data 既有 304 项集合未改变。主库包含测试入口，因此不能将符号数差额解释为产品新增接口。没有将应用或 Apple 二进制带入清单。

## 逐目标索引的读法

“几何”列是对当前实现的静态分类。尺寸指父视图提案下的返回值，理想值指相应轴未指定时的返回值。横纵轴分别说明是否尽量占满、保持内容大小或由子项决定。没有跨系统测量的属性保持未证，不能将结构判断解读为与 17/18 像素一致。位置列完整清单见 [调用记录](layout_calls.tsv)。

|几何|尺寸与理想值|水平、垂直伸缩|对齐线|安全区|间距偏好|
|---|---|---|---|---|---|
|透传|保留原内容或背景测量|两轴随原内容|随原内容|不主动改|不加占位|
|环境|自身不构造布局项|两轴取决于读值者|读值者|读值者|读值者|
|绘制|保持被修饰内容度量，变换可改变屏幕坐标|两轴随内容|通常透传|背景可越界|不加占位|
|滚动|由原 ScrollView 或 List 决定，位置可变|滚动轴随视口，横轴与纵轴按父容器|系统|读调整后区域|不添加行|
|裁剪|仅关注越界部分，内容理想值不应改变|两轴随内容|随内容|不改|不改|
|相对|指定轴取可用长度或其变换，未指定轴随内容|指定轴为定长，另一轴保留弹性|传入 alignment|容器有效范围|避免额外栈|
|边距|安全区 inset 可能参与返回大小|正交轴可能误取满|边缘|分内容和指示器|与边缘长度相关|
|弹层|呈现容器决策，普通修饰器自身不占行|水平由宽度类别，垂直由 detent 或宿主|面板内部|按呈现方式|系统面板|
|栏位|系统栏和导航容器分配可用区|水平按栏位，垂直可收起|系统|可能改变|系统|
|分区|内容及头尾理想值由列表测量|通常横向填充、垂直随行|按列表样式|继承|系统 16 默认值或特征消费方|
|标签|页面由 TabView 决定|通常两轴占满|页面内容|标签栏可预留底部|平台样式|
|子项|返回调用者构造的子树|两轴随生成内容|子项，擦除时未证|继承|分组变化可能影响相邻偏好|
|空态|内层 VStack 理想值加四边 24|两轴 max 为 infinity|居中，图标和标题分行|继承|主栈 12，图标组 10|
|文本|依赖字形、字重、字体及断行|行内横向可压缩，纵向依行数|平台基线|继承|字体和控件决定|
|形状|按提案绘制，路径与外框分离|两轴通常取提案|外框|继承|系统 Shape|
|地图|交由系统 Map|两轴可扩展|系统|系统|系统|
|资源|图片固有尺寸或调用者设置|原始图片通常保持固有尺寸|图片基线|继承|系统图片|
|系统|转交原生容器|两轴由宿主决策|系统|系统|系统|
|图入口|选项或图转发，本身没有独立测量|两轴由实际分派决定|未证|未证|未证|

<!-- BEGIN index -->
|目标|实现|调用数与偏移例|候选模块|几何|判断与处置依据|
|---|---|---|---|---|---|
|Bindable|[SwiftUIObs.swift:13](../shim/SwiftUIObs.swift#L13)|3875 · MAIN+2cfc8,2d360,2acb0… CGF+1c7c8fc,1c99e60,1c9b798…|~ChatGPTBrowser、^ChatGPTBrowser|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|ButtonBorderShape.Shape|[conf/Conformances.swift:22](../shim/conf/Conformances.swift#L22)|0 · 未见直接调用|^SwiftUIStyleguide|形状|自动轮廓、近似圆角或胶囊。非方形按钮的边界形状和系统内边距未证。|
|ButtonBorderShape.circle|[OS16Presentation.swift:66](../shim/OS16Presentation.swift#L66)|19 · CGF+1eeab98,286a2c0,289afe8… XPLAT+94575c|~ChatGPTSettings、~ChatGPTFileLibrary|形状|自动轮廓、近似圆角或胶囊。非方形按钮的边界形状和系统内边距未证。|
|Color.mix|[Batch5.swift:87](../shim/Batch5.swift#L87)|32 · CGF+2079ae8,207fc10,2081a80…|^ChatGPTCloudBrowser、~ChatGPTImageGenLoadingGames|绘制|颜色、材质或着色回退，不添加前景布局项。|
|Color.resolved|[Animation17.swift:511](../shim/Animation17.swift#L511)|3 · CGF+276a734,396c42c,396c4cc|^CodexRemoteThread、~ChatGPTReadAloud|绘制|颜色、材质或着色回退，不添加前景布局项。|
|Color.resource|[SwiftUIScene.swift:345](../shim/SwiftUIScene.swift#L345)|15 · CGF+2c824ec,2c826d4,2f3214c…|~ChatGPTLoginNoAuthUI、^ChatGPTBeacons|绘制|颜色、材质或着色回退，不添加前景布局项。|
|Color.style|[Symbols17.swift:53](../shim/Symbols17.swift#L53)|1 · CGF+5622a18|~ChatGPTCalpicoRooms|绘制|颜色、材质或着色回退，不添加前景布局项。|
|ContainerValueKey|[Containers17.swift:6](../shim/Containers17.swift#L6)|25 · CGF+665ddd4,66865d8,668676c…|SwiftUIStyleguide、ChatGPTMessageRow|透传|写入或读取特征，布局取决于消费方。|
|ContentUnavailableView|[Misc17.swift:270](../shim/Misc17.swift#L270)|55 · CGF+1d9573c,1e76e98,2173974…|~CodexRemoteThread、~ChatGPTSites|空态|标题、说明、操作垂直排列。系统图标、长文折行、字体和小空间溢出未对齐验证。|
|ContentUnavailableView.search|[Misc17.swift:317](../shim/Misc17.swift#L317)|6 · CGF+1d2b008,27e2f64,2b1275c…|~ChatGPTHealth、~ChatGPTSettings|空态|标题、说明、操作垂直排列。系统图标、长文折行、字体和小空间溢出未对齐验证。|
|DefaultTabLabel|[Tabs18.swift:92](../shim/Tabs18.swift#L92)|0 · 未见直接调用|^ChatGPTHealth、ChatGPTHealth|标签|转系统 TabView、tabItem、tag。无标签页和隐藏栏见实测，徽标及系统默认图标度量未证。|
|EmptyVisualEffect|[Scroll.swift:1544](../shim/Scroll.swift#L1544)|57 · CGF+1c2ef50,1c5dec8,1c5f9ac…|~ChatGPTConversationHome、~TibroCore|绘制|背景读几何后变换。位置和缩放可能晚于首帧，非前景占位。|
|Environment.optional|[SwiftUIObs.swift:77](../shim/SwiftUIObs.swift#L77)|22 · CGF+226738c,226f858,2270f84…|~ChatGPTLogin、~ChatGPTCalpicoRooms|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|Environment.required|[SwiftUIObs.swift:72](../shim/SwiftUIObs.swift#L72)|9 · CGF+4cb9900,4d1f758,4d1fb78…|~ChatGPTBrowserAuth、~ChatGPTPresentation|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|EnvironmentValues.accessibilityPlayAnimatedImages|[SwiftUIObs.swift:102](../shim/SwiftUIObs.swift#L102)|1 · CGF+1e371d8|~ChatGPTImageGen、?|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|EnvironmentValues.allowedDynamicRange|[Misc17.swift:467](../shim/Misc17.swift#L467)|1 · CGF+4a6c178|~TibroCore、?|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|EnvironmentValues.appearsActive|[SwiftUIObs.swift:96](../shim/SwiftUIObs.swift#L96)|6 · CGF+24032c0,13b98a4,13b9c04…|~ChatGPTConversationSidebar、~ChatGPTNovaRoot|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|EnvironmentValues.backgroundProminence|[Misc17.swift:464](../shim/Misc17.swift#L464)|1 · CGF+147b2b8|~SwiftUIStyleguide、?|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|EnvironmentValues.bridged|[SwiftUIScene.swift:389](../shim/SwiftUIScene.swift#L389)|13 · CGF+57d3030,57d36e0,57d4bd0…|~ChatGPTCalpicoRooms、^ChatGPTCalpicoRooms|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|EnvironmentValues.listSectionSpacing|[Misc17.swift:470](../shim/Misc17.swift#L470)|1 · CGF+589fa8|~SwiftUIStyleguide、?|分区|自有 trait 和环境不等于系统 List 采用的间距。必须保持应用内联写死的双修饰器布局。|
|EnvironmentValues.navigationIndicatorVisibility|[Misc17.swift:473](../shim/Misc17.swift#L473)|3 · CGF+18868c0,18868d8,1886900|~ChatGPTHistory|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|EnvironmentValues.overlayArrangementZIndex|[Misc17.swift:476](../shim/Misc17.swift#L476)|0 · 未见直接调用|?、^ChatGPTCloudBrowser|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|EnvironmentValues.splitArrangementAxis|[Misc17.swift:479](../shim/Misc17.swift#L479)|0 · 未见直接调用|?|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|FillShapeStyle|[Tabs18.swift:361](../shim/Tabs18.swift#L361)|0 · 未见直接调用|ChatGPTMessageInputUI|绘制|颜色、材质或着色回退，不添加前景布局项。|
|ForEach.TabContent|[Tabs18.swift:63](../shim/Tabs18.swift#L63)|0 · 未见直接调用|~ChatGPTSpacesUI、^ChatGPTSpacesUI|标签|转系统 TabView、tabItem、tag。无标签页和隐藏栏见实测，徽标及系统默认图标度量未证。|
|ForEach.map|[G_MapView.swift:141](../shim/G_MapView.swift#L141)|2 · CGF+6d70528,6d706a8|^ChatGPTPlacesUI|地图|系统 Map 占位。地图项目构造与标记缺失不按普通子视图补宽高。|
|ForEach.sections|[Containers17.swift:284](../shim/Containers17.swift#L284)|2 · CGF+92f7fb0,1468558|^SwiftUIStyleguide、~ChatGPTCustomInstructions|子项|静态拆分，动态内容可退化为整组一项，子项数量和间隙有风险。|
|ForEach.subviews|[Containers17.swift:280](../shim/Containers17.swift#L280)|1 · CGF+95d662c|~^SwiftUIToolbelt|子项|静态拆分，动态内容可退化为整组一项，子项数量和间隙有风险。|
|Group.sections|[UI342.swift:29](../shim/UI342.swift#L29)|1 · CGF+6ee828|^ChatGPTBugReport|子项|静态拆分，动态内容可退化为整组一项，子项数量和间隙有风险。|
|Group.subviews|[Containers17.swift:165](../shim/Containers17.swift#L165)|13 · CGF+287bd68,2f8dfb4,63f6c90…|^SwiftUIStyleguide、~SwiftUIStyleguide|子项|真实变参子树。切片只遍历范围，容器和间距由调用方决定。|
|GroupElementsOfContent|[Containers17.swift:156](../shim/Containers17.swift#L156)|15 · CGF+287b4a8,29abb60,2f8db6c…|~SwiftUIStyleguide、^SwiftUIStyleguide|子项|真实变参子树。切片只遍历范围，容器和间距由调用方决定。|
|GroupSectionsOfContent|[UI342.swift:20](../shim/UI342.swift#L20)|1 · CGF+723000|~ChatGPTBugReport、ChatGPTBugReport|子项|静态拆分，动态内容可退化为整组一项，子项数量和间隙有风险。|
|HierarchicalShapeStyleModifier|[Tabs18.swift:365](../shim/Tabs18.swift#L365)|0 · 未见直接调用|ChatGPTMessageInputUI|绘制|颜色、材质或着色回退，不添加前景布局项。|
|Image.resource|[SwiftUIScene.swift:349](../shim/SwiftUIScene.swift#L349)|60 · CGF+1e0868c,1e0a764,23d6130…|~TibroCore、~ChatGPTSettings|资源|同名系统图片。天然尺寸由资源决定，本宿主不载入应用资源。|
|IsSelectionEnabledTraitKey|[G_Layout.swift:22](../shim/G_Layout.swift#L22)|0 · 未见直接调用|ChatGPTModelSelection、CodexRemoteThread|透传|写入或读取特征，布局取决于消费方。|
|KeyframeAnimator|[Keyframes17.swift:293](../shim/Keyframes17.swift#L293)|0 · 未见直接调用|ChatGPTFlashcards、CodexRemoteThread|子项|阶段值驱动调用者生成内容，帧间状态、动画与类型擦除后的分组未逐帧验证。|
|KeyframeAnimator.loop|[Keyframes17.swift:301](../shim/Keyframes17.swift#L301)|3 · CGF+39fd274,706e77c,931f8a4|~CodexRemoteThread、~PhoneUI|子项|阶段值驱动调用者生成内容，帧间状态、动画与类型擦除后的分组未逐帧验证。|
|KeyframeAnimator.trigger|[Keyframes17.swift:295](../shim/Keyframes17.swift#L295)|3 · CGF+58153bc,66617b8,161249c|~ChatGPTCalpicoRooms、~ChatGPTMessageRow|子项|阶段值驱动调用者生成内容，帧间状态、动画与类型擦除后的分组未逐帧验证。|
|Layout._makeLayoutView|[G_Layout.swift:31](../shim/G_Layout.swift#L31)|2 · CGF+572afc,b09760|ChatGPTBazaar、^ChatGPTCollegePlan|图入口|16 直接驱动 Layout。显式走新图默认入口返回空输出，未证实际派发。|
|LazyState|[SwiftUIObs.swift:227](../shim/SwiftUIObs.swift#L227)|5049 · CGF+1c5e124,1c60b34,1c7dcdc… XPLAT+94e638,94927c,a31c88|~TibroCore、~CodexRemoteThread|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|LimitedAvailabilityToolbarContent|[Misc17.swift:520](../shim/Misc17.swift#L520)|29 · CGF+1eea420,23dc238,23dc5e8… XPLAT+94a448,94acb4,94c008|~ChatGPTConversation、^ChatGPTNovaRoot|栏位|交给 16 工具栏，擦除后的项分组与行宽未证。|
|LinkShapeStyle|[Tabs18.swift:353](../shim/Tabs18.swift#L353)|2 · CGF+7917e50,79508ec|~ChatGPTBugReportLocalToolsPlugins、^ChatGPTRemindersLocalToolsPlugins|绘制|颜色、材质或着色回退，不添加前景布局项。|
|ListSectionSpacingTraitKey|[Misc17.swift:452](../shim/Misc17.swift#L452)|0 · 未见直接调用|ChatGPTSettings、ChatGPTConnectors|分区|自有 trait 和环境不等于系统 List 采用的间距。必须保持应用内联写死的双修饰器布局。|
|Map.position|[G_MapView.swift:47](../shim/G_MapView.swift#L47)|1 · CGF+6d6f134|~ChatGPTPlacesUI|地图|系统 Map 占位。地图项目构造与标记缺失不按普通子视图补宽高。|
|MapContentView|[G_MapView.swift:8](../shim/G_MapView.swift#L8)|0 · 未见直接调用|ChatGPTPlacesUI|地图|系统 Map 占位。地图项目构造与标记缺失不按普通子视图补宽高。|
|MapStyle|[G_MapCamera.swift:19](../shim/G_MapCamera.swift#L19)|6 · CGF+6d6f168,6d6ede8,6d6f184…|~ChatGPTPlacesUI|地图|系统 Map 占位。地图项目构造与标记缺失不按普通子视图补宽高。|
|ModifiedContent.accessibilityHint.string|[UI342.swift:8](../shim/UI342.swift#L8)|1 · CGF+578d3e4|~ChatGPTCalpicoRooms|透传|无障碍附件或启用标记不增加可见标签。|
|ModifiedContent.accessibilityLabel.string|[SwiftUIView.swift:367](../shim/SwiftUIView.swift#L367)|1 · CGF+48b57ac|~TibroCore|透传|无障碍附件或启用标记不增加可见标签。|
|ModifiedContent.accessibilityValue.string|[SwiftUIView.swift:374](../shim/SwiftUIView.swift#L374)|3 · CGF+54f22d8,5782454,9303dbc|~ChatGPTWallet、~ChatGPTCalpicoRooms|透传|无障碍附件或启用标记不增加可见标签。|
|ModifiedContent.accessibilityValue.text|[SwiftUIView.swift:370](../shim/SwiftUIView.swift#L370)|2 · CGF+2faba34,2ffb3a4|~ChatGPTSpace、^ChatGPTSpace|透传|无障碍附件或启用标记不增加可见标签。|
|PagingScrollTargetBehavior|[Scroll.swift:218](../shim/Scroll.swift#L218)|18 · CGF+1eb8e28,1ec1368,1ecdb94…|^ChatGPTImageGen、~ChatGPTImageGen|滚动|按可见视口和偏移近似。内容长度改变可能影响停靠点，未模拟所有手势。|
|PhaseAnimator|[Keyframes17.swift:358](../shim/Keyframes17.swift#L358)|2 · CGF+7d21ba8,7d376b8|?、ChatGPTMessageInputUI|子项|阶段值驱动调用者生成内容，帧间状态、动画与类型擦除后的分组未逐帧验证。|
|PlaceholderContentView|[Animation17.swift:237](../shim/Animation17.swift#L237)|97 · CGF+1c17d7c,1c4e6b8,1c7cb68…|^CodexRemoteThread、^ChatGPTConversationHome|子项|阶段值驱动调用者生成内容，帧间状态、动画与类型擦除后的分组未逐帧验证。|
|PlaceholderTextShapeStyle|[Tabs18.swift:357](../shim/Tabs18.swift#L357)|0 · 未见直接调用|~ChatGPTBugReport、^SwiftUIToolbelt|绘制|颜色、材质或着色回退，不添加前景布局项。|
|PlainTextEditorStyle|[Misc17.swift:162](../shim/Misc17.swift#L162)|3 · CGF+267abe4,267aa40,2705cd4|^ChatGPTProjects、ChatGPTProjects|文本|plain 隐藏滚动背景，文本容器由 16 管理，行内缩进未证。|
|SafeAreaPaddingModifier|[Misc17.swift:364](../shim/Misc17.swift#L364)|45 · CGF+2063460,2283818,2685364…|^ChatGPTProjects、~ChatGPTProjects|边距|安全区模拟有正交轴扩张风险，负责人负责。|
|SearchUnavailableContent.Actions|[Misc17.swift:307](../shim/Misc17.swift#L307)|0 · 未见直接调用|ChatGPTHealth、ChatGPTSettings|空态|标题、说明、操作垂直排列。系统图标、长文折行、字体和小空间溢出未对齐验证。|
|SearchUnavailableContent.Description|[Misc17.swift:301](../shim/Misc17.swift#L301)|0 · 未见直接调用|ChatGPTHealth、ChatGPTSettings|空态|标题、说明、操作垂直排列。系统图标、长文折行、字体和小空间溢出未对齐验证。|
|SearchUnavailableContent.Label|[Misc17.swift:298](../shim/Misc17.swift#L298)|0 · 未见直接调用|ChatGPTHealth、ChatGPTSettings|空态|标题、说明、操作垂直排列。系统图标、长文折行、字体和小空间溢出未对齐验证。|
|Section|[Section17.swift:11](../shim/Section17.swift#L11)|63 · CGF+6eeed0,92f819c,92f95cc…|^ChatGPTBugReport、^SwiftUIStyleguide|分区|经独立库构造系统 Section。isExpanded 被忽略，未证实际有折叠的内联构造。|
|Shape.buttonBorder|[G_ButtonBorder.swift:6](../shim/G_ButtonBorder.swift#L6)|1 · CGF+9334414|^SwiftUIStyleguide|形状|自动轮廓、近似圆角或胶囊。非方形按钮的边界形状和系统内边距未证。|
|Shape.size.size|[Tabs18.swift:397](../shim/Tabs18.swift#L397)|1 · CGF+9323d44|^SwiftUIStyleguide、SwiftUIStyleguide|形状|仅指定路径矩形和锚点，外部仍接受 Shape 提案。未推断额外固定外框。|
|Shape.size.width|[UI342.swift:37](../shim/UI342.swift#L37)|1 · CGF+1a1f0d0|^ChatGPTConversation、ChatGPTConversation|形状|仅指定路径矩形和锚点，外部仍接受 Shape 提案。未推断额外固定外框。|
|StrokeBorderShapeView|[ShapeViews.swift:22](../shim/ShapeViews.swift#L22)|0 · 未见直接调用|ChatGPTCalpicoRooms、ChatGPTAutomation|形状|原生填充、描边、背景。内描边按半线宽内缩路径。|
|StrokeShapeView|[ShapeViews.swift:8](../shim/ShapeViews.swift#L8)|7 · CGF+396f960,3c637cc,3c63808…|~CodexRemoteThread、^SwiftUIStyleguide|形状|原生填充、描边、背景。内描边按半线宽内缩路径。|
|Subview|[Containers17.swift:86](../shim/Containers17.swift#L86)|97 · CGF+66865b8,6686fe0,6687024…|^SwiftUIStyleguide、^ChatGPTMessageRow|子项|真实变参子树。切片只遍历范围，容器和间距由调用方决定。|
|SubviewsCollection|[Containers17.swift:115](../shim/Containers17.swift#L115)|63 · CGF+265b9f4,26cd428,27cc24c…|^SwiftUIStyleguide、^ChatGPTMessageRow|子项|真实变参子树。切片只遍历范围，容器和间距由调用方决定。|
|SubviewsCollectionSlice|[Containers17.swift:130](../shim/Containers17.swift#L130)|8 · CGF+2f8bb38,2f8e214,2f8e3e0…|?、^ChatGPTMessageWidgets|子项|真实变参子树。切片只遍历范围，容器和间距由调用方决定。|
|Tab|[Tabs18.swift:105](../shim/Tabs18.swift#L105)|4 · CGF+343ae3c,343c0c8,345490c…|ChatGPTCreatorProfiles、^ChatGPTCreatorProfiles|标签|转系统 TabView、tabItem、tag。无标签页和隐藏栏见实测，徽标及系统默认图标度量未证。|
|Tab.label|[Tabs18.swift:129](../shim/Tabs18.swift#L129)|2 · CGF+1d29398,1d2945c|^ChatGPTHealth|标签|转系统 TabView、tabItem、tag。无标签页和隐藏栏见实测，徽标及系统默认图标度量未证。|
|Tab.value|[Tabs18.swift:122](../shim/Tabs18.swift#L122)|3 · CGF+343c2a4,1439b48,1439b9c|^ChatGPTCreatorProfiles、^ChatGPTSpacesUI|标签|转系统 TabView、tabItem、tag。无标签页和隐藏栏见实测，徽标及系统默认图标度量未证。|
|TabBarOnlyTabViewStyle|[Tabs18.swift:164](../shim/Tabs18.swift#L164)|3 · CGF+343b960,343acb8,34549f8|~ChatGPTSpacesUI、^ChatGPTSpacesUI|标签|转系统 TabView、tabItem、tag。无标签页和隐藏栏见实测，徽标及系统默认图标度量未证。|
|TabContent|[Tabs18.swift:10](../shim/Tabs18.swift#L10)|4 · CGF+1d29480,1d294a8,1439ea8…|^ChatGPTCreatorProfiles、^ChatGPTHealth|标签|转系统 TabView、tabItem、tag。无标签页和隐藏栏见实测，徽标及系统默认图标度量未证。|
|TabContentBuilder|[Tabs18.swift:32](../shim/Tabs18.swift#L32)|3 · CGF+343af18,34549c8,144f7c0|~ChatGPTSpacesUI、^ChatGPTSpacesUI|标签|转系统 TabView、tabItem、tag。无标签页和隐藏栏见实测，徽标及系统默认图标度量未证。|
|TabView.selection|[Tabs18.swift:147](../shim/Tabs18.swift#L147)|3 · CGF+1d29228,343b954,1439514|~ChatGPTHealth、~ChatGPTSpacesUI|标签|转系统 TabView、tabItem、tag。无标签页和隐藏栏见实测，徽标及系统默认图标度量未证。|
|Text.LayoutKey|[UI342.swift:67](../shim/UI342.swift#L67)|4 · CGF+49f0a34,49f0da0,49f0a04…|^TibroCore、TibroCore|文本|保留系统文本，未应用自定义绘制外扩或 renderer 尺寸。|
|Text.foregroundStyle|[Animation17.swift:531](../shim/Animation17.swift#L531)|304 · CGF+1d19dfc,1d2d1ac,1da015c… EXP+30e70,315f4,31760|~ChatGPTCalpicoRooms、~ChatGPTSettings|绘制|颜色、材质或着色回退，不添加前景布局项。|
|Text.typesettingLanguage|[Misc17.swift:426](../shim/Misc17.swift#L426)|1 · CGF+4caba10|~ChatGPTBrowserAuth|文本|忽略语言覆盖。断行、理想宽度和行数可能不同，不更改应用语言。|
|TextField.selection|[Misc17.swift:142](../shim/Misc17.swift#L142)|5 · CGF+2f201c4,3380f98,3767afc…|~ChatGPTBrowserUI、~ChatGPTSpaces|文本|交给系统 TextField，包括指定轴，选择绑定不参与测量。|
|TransactionKey|[Animation17.swift:170](../shim/Animation17.swift#L170)|5 · CGF+5821608,93c6ed0,581dc0c…|ChatGPTCalpicoRooms、SwiftUIStyleguide|透传|静止时不另设尺寸，动画中间帧、合成和过渡有降级。|
|Transition.apply|[Animation17.swift:270](../shim/Animation17.swift#L270)|1 · CGF+7d21568|~ChatGPTMessageInputUI、ChatGPTMessageInputUI|透传|静止时不另设尺寸，动画中间帧、合成和过渡有降级。|
|UIGestureRecognizerRepresentable|[GestureRepresentable.swift:8](../shim/GestureRepresentable.swift#L8)|43 · CGF+1bebe64,1bebf5c,1c60aac…|ChatGPTVoice、ChatGPTCloudBrowser|透传|手势挂接不增加前景布局项，坐标及命中非版面判据。|
|UITraitAccessibilityContrast|[UIKitTraits.swift:67](../shim/UIKitTraits.swift#L67)|5 · CGF+39bd448,4c72a78,57259b4…|^CodexRemoteThread、^TibroVoiceBackground|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|UITraitBridgedEnvironmentKey|[SwiftUIScene.swift:380](../shim/SwiftUIScene.swift#L380)|0 · 未见直接调用|ChatGPTCalpicoRooms、ChatGPTConversationInterface|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|UITraitDefinition|[UIKitTraits.swift:11](../shim/UIKitTraits.swift#L11)|20 · CGF+17c8344,5981b94,7a90f40…|ChatGPTCalpicoRooms、ChatGPTConversationInterface|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|UITraitDisplayGamut|[UIKitTraits.swift:66](../shim/UIKitTraits.swift#L66)|2 · CGF+4c72a8c,5767b7c|^TibroVoiceBackground、^ChatGPTCalpicoRooms|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|UITraitDisplayScale|[UIKitTraits.swift:62](../shim/UIKitTraits.swift#L62)|4 · CGF+5767b90,6de5e04,6e06e18…|^ChatGPTCalpicoRooms、^ChatGPTWalletUI|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|UITraitHorizontalSizeClass|[UIKitTraits.swift:63](../shim/UIKitTraits.swift#L63)|7 · CGF+2402568,4af02b4,6633650…|^ChatGPTConversationSidebar、^ChatGPTNovaRoot|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|UITraitLayoutDirection|[UIKitTraits.swift:61](../shim/UIKitTraits.swift#L61)|4 · CGF+4af02c8,5767ba4,57f6ae8…|~TibroCore、^ChatGPTCalpicoRooms|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|UITraitPreferredContentSizeCategory|[UIKitTraits.swift:65](../shim/UIKitTraits.swift#L65)|19 · CGF+21d0a74,4880d0c,4af02f0… XPLAT+97438,97684,99018|~TibroCore、^ChatGPTCalpicoRooms|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|UITraitUserInterfaceIdiom|[UIKitTraits.swift:56](../shim/UIKitTraits.swift#L56)|2 · CGF+13becb4,13bee00|^ChatGPTConversationSidebar|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|UITraitUserInterfaceLevel|[UIKitTraits.swift:71](../shim/UIKitTraits.swift#L71)|1 · CGF+5767b54|^ChatGPTCalpicoRooms|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|UITraitUserInterfaceStyle|[UIKitTraits.swift:57](../shim/UIKitTraits.swift#L57)|20 · CGF+2db9e1c,39bd3c4,4a00c78…|^ChatGPTExploreFeed、~ChatGPTCalpicoRooms|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|UITraitVerticalSizeClass|[UIKitTraits.swift:64](../shim/UIKitTraits.swift#L64)|6 · CGF+4af02dc,6633664,80092e4…|^ChatGPTConversationSidebar、~TibroCore|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|UIViewControllerRepresentable._layoutOptions|[G_Layout.swift:18](../shim/G_Layout.swift#L18)|4 · CGF+97b4790,2a4cc4,70dc50…|Sentry、ChatGPTAccountRoot|图入口|默认选项为空，不重写 sizeThatFits。仅测返回值不能证明每个 UIKit 控件排版。|
|UIViewControllerRepresentable.animate|[Animation17.swift:227](../shim/Animation17.swift#L227)|1 · CGF+4d84a00|~ChatGPTCalpico|透传|动画上下文不替换底层控件，终态由调用者设置。|
|UIViewRepresentable._layoutOptions|[G_Layout.swift:13](../shim/G_Layout.swift#L13)|3 · CGF+97be864,98b59c4,21ba64|Sentry、^ChatGPTADAVisualization|图入口|默认选项为空，不重写 sizeThatFits。仅测返回值不能证明每个 UIKit 控件排版。|
|UIViewRepresentable.animate|[Animation17.swift:220](../shim/Animation17.swift#L220)|2 · CGF+1ef6bfc,5807cb8|~ChatGPTImageGen、~ChatGPTCalpicoRooms|透传|动画上下文不替换底层控件，终态由调用者设置。|
|View.accessibilityHidden|[SwiftUIView.swift:9](../shim/SwiftUIView.swift#L9)|13 · CGF+2e0d424,2e12420,2e1294c…|~ChatGPTSites、~ChatGPTBazaar|透传|无障碍附件或启用标记不增加可见标签。|
|View.accessibilityHint.string|[SwiftUIView.swift:30](../shim/SwiftUIView.swift#L30)|1 · CGF+7cc8870|^ChatGPTMessageInputUI|透传|无障碍附件或启用标记不增加可见标签。|
|View.accessibilityIdentifier|[SwiftUIView.swift:12](../shim/SwiftUIView.swift#L12)|1 · XPLAT+95ed8|^ValdiUIIOS|透传|无障碍附件或启用标记不增加可见标签。|
|View.accessibilityLabel.builder|[Animation17.swift:426](../shim/Animation17.swift#L426)|1 · CGF+58115e0|~ChatGPTCalpicoRooms、ChatGPTCalpicoRooms|透传|无障碍附件或启用标记不增加可见标签。|
|View.accessibilityLabel.string|[SwiftUIView.swift:19](../shim/SwiftUIView.swift#L19)|4 · CGF+480deb8,48a8960,9303d54…|~TibroCore、^SwiftUIStyleguide|透传|无障碍附件或启用标记不增加可见标签。|
|View.accessibilityLabel.text|[SwiftUIView.swift:15](../shim/SwiftUIView.swift#L15)|7 · CGF+2fab9d0,2fe18b4,49f33e0…|~ChatGPTSpace、^ChatGPTSpace|透传|无障碍附件或启用标记不增加可见标签。|
|View.accessibilityValue.string|[SwiftUIView.swift:26](../shim/SwiftUIView.swift#L26)|8 · CGF+3956e08,3a71a38,4ce19d0…|~ChatGPTHistory、~CodexRemoteThread|透传|无障碍附件或启用标记不增加可见标签。|
|View.accessibilityValue.text|[SwiftUIView.swift:22](../shim/SwiftUIView.swift#L22)|2 · CGF+2fb5a2c,2ffb300|~ChatGPTSpace、^ChatGPTSpace|透传|无障碍附件或启用标记不增加可见标签。|
|View.animation|[Animation17.swift:418](../shim/Animation17.swift#L418)|82 · CGF+1c7d43c,1ec51b0,1ed9240…|^ChatGPTMessageInputUI、~ChatGPTImageGen|透传|静止时不另设尺寸，动画中间帧、合成和过渡有降级。|
|View.colorEffect|[Tabs18.swift:220](../shim/Tabs18.swift#L220)|3 · CGF+6f7b64c,932dd48,46582c|~DotBall、~SwiftUIStyleguide|绘制|颜色、材质或着色回退，不添加前景布局项。|
|View.containerBackground|[Misc17.swift:408](../shim/Misc17.swift#L408)|13 · CGF+1e871dc,2c2743c,394d660…|^CodexRemoteThread、~TibroCore|绘制|普通背景可延伸到安全区。没有在更外层容器绘制，不加内容间距。|
|View.containerRelativeFrame.axes|[SwiftUIView.swift:277](../shim/SwiftUIView.swift#L277)|11 · CGF+1bfbe8c,2b0c798,30c69b8…|^ChatGPTFileLibrary、^ChatGPTCodex|相对|已按请求轴读取滚动区域，并对直接横向分页预供首次长度。重排结果和非滚动容器限制见实测。|
|View.containerRelativeFrame.closure|[SwiftUIView.swift:280](../shim/SwiftUIView.swift#L280)|9 · CGF+2f8e34c,394a1d4,4d9f010…|~ChatGPTCalpico、^ChatGPTCalpico|相对|已按请求轴读取滚动区域，并对直接横向分页预供首次长度。重排结果和非滚动容器限制见实测。|
|View.containerRelativeFrame.count|[SwiftUIView.swift:284](../shim/SwiftUIView.swift#L284)|2 · CGF+23d5f30,1479f8c|~^ChatGPTNovaRoot、^ChatGPTCustomInstructions|相对|已按请求轴读取滚动区域，并对直接横向分页预供首次长度。重排结果和非滚动容器限制见实测。|
|View.contentMargins.insets|[Scroll.swift:1505](../shim/Scroll.swift#L1505)|7 · CGF+23df5dc,92ba36c,92ba500…|~SwiftUIStyleguide、^ChatGPTNovaRoot|边距|安全区模拟有正交轴扩张风险，负责人负责。|
|View.contentMargins.length|[Scroll.swift:1508](../shim/Scroll.swift#L1508)|86 · CGF+1ca26e0,1ca274c,1d1536c… XPLAT+9d6e4,9d77c|~ChatGPTSettings、~SwiftUIStyleguide|边距|安全区模拟有正交轴扩张风险，负责人负责。|
|View.coordinateSpace|[CoordinateSpaces.swift:42](../shim/CoordinateSpaces.swift#L42)|23 · CGF+1eb2620,2282f60,2766460…|~TibroCore、~ChatGPTCloudBrowser|透传|系统命名坐标，不改布局。最近滚动空间及其他容器的 bounds 仍有限制。|
|View.defaultScrollAnchor.anchor|[Scroll.swift:1518](../shim/Scroll.swift#L1518)|11 · CGF+21730c0,21f6160,22c8bbc…|~ChatGPTLogin、~ChatGPTLearningBlocks|滚动|按可见视口和偏移近似。内容长度改变可能影响停靠点，未模拟所有手势。|
|View.defaultScrollAnchor.role|[Scroll.swift:1515](../shim/Scroll.swift#L1515)|34 · CGF+1eb8ec4,1ecd6dc,1ecd79c…|~ChatGPTLogin、~CodexRemoteThread|滚动|按可见视口和偏移近似。内容长度改变可能影响停靠点，未模拟所有手势。|
|View.environment|[SwiftUIObs.swift:85](../shim/SwiftUIObs.swift#L85)|19 · CGF+22a2e34,4cb820c,4cbfbb4…|~^ChatGPTCalpicoRooms、?|环境|值或状态传递。可能间接选择字体、可用区或分支，未据返回值断言页面相同。|
|View.fileExporter|[Misc17.swift:507](../shim/Misc17.swift#L507)|1 · CGF+6578ef8|~ChatGPTFileOpener、ChatGPTFileOpener|系统|系统导航、文件面板或窗口决定容器和安全区，仅内部内容决定子树度量。|
|View.focusEffectDisabled|[SwiftUIView.swift:292](../shim/SwiftUIView.swift#L292)|2 · CGF+7056574,c5580|~EmojiKit、^ChatGPT|透传|事件、反馈或指针效果不单独请求空间。|
|View.fontDesign|[OS16Font.swift:7](../shim/OS16Font.swift#L7)|1 · CGF+22816f0|~ChatGPTLogin、ChatGPTLogin|文本|经独立库走系统支持的字体设计，字宽和基线依赖系统。|
|View.gesture|[GestureRepresentable.swift:128](../shim/GestureRepresentable.swift#L128)|18 · CGF+1beb568,1eb2798,334c5c0…|~ChatGPTVoice、^ChatGPTCloudBrowser|透传|手势挂接不增加前景布局项，坐标及命中非版面判据。|
|View.hoverEffect|[SwiftUIView.swift:361](../shim/SwiftUIView.swift#L361)|108 · CGF+236e1c8,23a6694,2688e1c…|~SwiftUIStyleguide、~ChatGPTReadAloud|透传|事件、反馈或指针效果不单独请求空间。|
|View.keyframeAnimator.loop|[Keyframes17.swift:317](../shim/Keyframes17.swift#L317)|3 · CGF+23d690c,570aed0,92e560c|~ChatGPTNovaRoot、~ChatGPTCalpicoRooms|子项|阶段值驱动调用者生成内容，帧间状态、动画与类型擦除后的分组未逐帧验证。|
|View.keyframeAnimator.trigger|[Keyframes17.swift:311](../shim/Keyframes17.swift#L311)|6 · CGF+4fa9f7c,581551c,66606b0…|~ChatGPTMedia、~ChatGPTCalpicoRooms|子项|阶段值驱动调用者生成内容，帧间状态、动画与类型擦除后的分组未逐帧验证。|
|View.labelsVisibility|[SwiftUIView.swift:293](../shim/SwiftUIView.swift#L293)|1 · CGF+2bc3dc0|~ChatGPTModelSelection、ChatGPTModelSelection|文本|hidden 转 labelsHidden，其他值沿用继承设置。|
|View.listSectionSpacing|[Misc17.swift:491](../shim/Misc17.swift#L491)|6 · CGF+27fc238,2c254f4,3cec39c…|^ChatGPTPresentation、~ChatGPTSettings|分区|自有 trait 和环境不等于系统 List 采用的间距。必须保持应用内联写死的双修饰器布局。|
|View.mapStyle|[G_MapCamera.swift:36](../shim/G_MapCamera.swift#L36)|1 · CGF+6d6f200|~ChatGPTPlacesUI、ChatGPTPlacesUI|地图|系统 Map 占位。地图项目构造与标记缺失不按普通子视图补宽高。|
|View.matchedTransitionSource.config|[Tabs18.swift:347](../shim/Tabs18.swift#L347)|3 · CGF+3a5c080,6e8be6c,958b054|^CodexRemoteThread、^ChatGPTWritingBlocks|透传|静止时不另设尺寸，动画中间帧、合成和过渡有降级。|
|View.matchedTransitionSource.id|[Tabs18.swift:346](../shim/Tabs18.swift#L346)|1 · CGF+958af88|~SwiftUIToolbelt|透传|静止时不另设尺寸，动画中间帧、合成和过渡有降级。|
|View.menuActionDismissBehavior|[OS16Presentation.swift:102](../shim/OS16Presentation.swift#L102)|5 · CGF+23e2160,35d2730,6cbc040… XPLAT+947218|~ChatGPTNovaRoot、^ChatGPTVoiceFeedback|透传|事件、反馈或指针效果不单独请求空间。|
|View.navigationDestination|[SwiftUIView.swift:339](../shim/SwiftUIView.swift#L339)|28 · CGF+1ee2d00,24a2618,28625f4…|~ChatGPTSettings、~ChatGPTSpace|系统|系统导航、文件面板或窗口决定容器和安全区，仅内部内容决定子树度量。|
|View.navigationTransition|[Tabs18.swift:345](../shim/Tabs18.swift#L345)|2 · CGF+3a55428,959a1d8|^CodexRemoteThread、~SwiftUIToolbelt|透传|静止时不另设尺寸，动画中间帧、合成和过渡有降级。|
|View.onChange.pair|[SwiftUIView.swift:75](../shim/SwiftUIView.swift#L75)|917 · CGF+1c7d2bc,1c831c0,1c832b8… XPLAT+949e80 EXP+7cb68|~CodexRemoteThread、~TibroCore|透传|事件、反馈或指针效果不单独请求空间。|
|View.onChange.zero|[SwiftUIView.swift:79](../shim/SwiftUIView.swift#L79)|173 · CGF+1c7dd7c,1c88f68,1c8901c…|~CodexRemoteThread、~ChatGPTMessageInput|透传|事件、反馈或指针效果不单独请求空间。|
|View.onContinuousHover|[CoordinateSpaces.swift:49](../shim/CoordinateSpaces.swift#L49)|5 · CGF+6481574,211d94,234cf4…|^ChatGPTADAVisualizationChartWidget、^ChatGPTMessageWidgets|透传|事件、反馈或指针效果不单独请求空间。|
|View.onGeometryChange|[SwiftUIView.swift:100](../shim/SwiftUIView.swift#L100)|2 · CGF+6442db4,7cc7dd8|~ChatGPTMessageWidgets、^ChatGPTMessageInputUI|透传|用背景或系统回调，探针不占栈空间。应用收到测量值后可再次排版。|
|View.onKeyPress.key|[Misc17.swift:110](../shim/Misc17.swift#L110)|7 · CGF+3922548,39225e4,392266c…|~CodexRemoteThread、~ChatGPTNotifications|透传|事件、反馈或指针效果不单独请求空间。|
|View.onKeyPress.keys|[Misc17.swift:113](../shim/Misc17.swift#L113)|1 · CGF+197de4c|~ChatGPTConversation、ChatGPTConversation|透传|事件、反馈或指针效果不单独请求空间。|
|View.onKeyPress.phases|[Misc17.swift:117](../shim/Misc17.swift#L117)|1 · CGF+7056658|~EmojiKit、EmojiKit|透传|事件、反馈或指针效果不单独请求空间。|
|View.onMapCameraChange|[G_MapCamera.swift:37](../shim/G_MapCamera.swift#L37)|1 · CGF+6d6fdd8|^ChatGPTPlacesUI、ChatGPTPlacesUI|地图|系统 Map 占位。地图项目构造与标记缺失不按普通子视图补宽高。|
|View.onScrollGeometryChange|[Scroll.swift:1478](../shim/Scroll.swift#L1478)|42 · CGF+1bea170,1ca280c,1eb904c…|~SwiftUIStyleguide、^CodexRemoteThread|透传|用背景或系统回调，探针不占栈空间。应用收到测量值后可再次排版。|
|View.onScrollPhaseChange.context|[Scroll.swift:1482](../shim/Scroll.swift#L1482)|6 · CGF+1ece89c,1ef0ed4,3a2f3e4…|~CodexRemoteThread、~ChatGPTImageGen|透传|用背景或系统回调，探针不占栈空间。应用收到测量值后可再次排版。|
|View.onScrollPhaseChange.pair|[Scroll.swift:1485](../shim/Scroll.swift#L1485)|21 · CGF+1bea210,1c8ecc0,1eb90e8…|~ChatGPTConversationHome、^ChatGPTImageGen|透传|用背景或系统回调，探针不占栈空间。应用收到测量值后可再次排版。|
|View.onScrollTargetVisibilityChange|[Scroll.swift:1488](../shim/Scroll.swift#L1488)|3 · CGF+1ece5f0,4811fb8,6dd9ecc|~ChatGPTImageGen、~TibroCore|子项|目标监听可重包栈和变参子树，测量来自背景，间距和惰性复用需核对。|
|View.onScrollVisibilityChange|[SwiftUIView.swift:307](../shim/SwiftUIView.swift#L307)|18 · CGF+1ec3794,1ed6b0c,1ed6eb0…|~ChatGPTImageGen、^EmojiKit|透传|用背景或系统回调，探针不占栈空间。应用收到测量值后可再次排版。|
|View.onTapGesture|[CoordinateSpaces.swift:45](../shim/CoordinateSpaces.swift#L45)|1 · CGF+211c78|^ChatGPTADAVisualization、ChatGPTADAVisualization|透传|事件、反馈或指针效果不单独请求空间。|
|View.phaseAnimator|[Keyframes17.swift:372](../shim/Keyframes17.swift#L372)|1 · CGF+665da8c|~ChatGPTMessageRow、ChatGPTMessageRow|子项|阶段值驱动调用者生成内容，帧间状态、动画与类型擦除后的分组未逐帧验证。|
|View.popover.isPresented|[SwiftUIView.swift:322](../shim/SwiftUIView.swift#L322)|18 · CGF+26a32c4,26a35f4,26a3924…|~CodexRemoteThread、^ChatGPTProjects|弹层|系统 popover，箭头使用 top，适配为 sheet 后按系统可用区排版。|
|View.popover.item|[SwiftUIView.swift:326](../shim/SwiftUIView.swift#L326)|2 · CGF+956efa8,d386e4|^SwiftUIToolbelt、~ChatGPTMessageInput|弹层|系统 popover，箭头使用 top，适配为 sheet 后按系统可用区排版。|
|View.presentationBackground|[OS16Presentation.swift:80](../shim/OS16Presentation.swift#L80)|76 · CGF+1d1cfc0,1d8a4a0,1d8a600… EXP+2f454|~ChatGPTBazaar、~ChatGPTVoiceConversationUI|弹层|16.4 可用时走系统。早期后端按能力降级，圆角和交互不加内容框，紧凑适配未证。|
|View.presentationBackgroundInteraction|[OS16Presentation.swift:91](../shim/OS16Presentation.swift#L91)|11 · CGF+2cba118,2cba398,2cba598…|~ChatGPTSharing、~ChatGPTSpaces|弹层|16.4 可用时走系统。早期后端按能力降级，圆角和交互不加内容框，紧凑适配未证。|
|View.presentationCompactAdaptation.axes|[OS16Presentation.swift:98](../shim/OS16Presentation.swift#L98)|2 · CGF+1e25c24,aefb64|^ChatGPTImageGen、~ChatGPTCollegePlan|弹层|16.4 可用时走系统。早期后端按能力降级，圆角和交互不加内容框，紧凑适配未证。|
|View.presentationCompactAdaptation.one|[OS16Presentation.swift:95](../shim/OS16Presentation.swift#L95)|18 · CGF+2145d28,26c882c,2cb9e4c…|^ChatGPTCommerce、^ChatGPTSpaces|弹层|16.4 可用时走系统。早期后端按能力降级，圆角和交互不加内容框，紧凑适配未证。|
|View.presentationContentInteraction|[OS16Presentation.swift:87](../shim/OS16Presentation.swift#L87)|4 · CGF+2d27068,31b114c,5e376a8…|~ChatGPTSharing、~ChatGPTFileLibrary|弹层|16.4 可用时走系统。早期后端按能力降级，圆角和交互不加内容框，紧凑适配未证。|
|View.presentationCornerRadius|[OS16Presentation.swift:83](../shim/OS16Presentation.swift#L83)|14 · CGF+251ab48,2c6f0c0,2d39704…|~ChatGPTVoiceConversationUI、~ChatGPTPluginsDirectory|弹层|16.4 可用时走系统。早期后端按能力降级，圆角和交互不加内容框，紧凑适配未证。|
|View.presentationSizing|[Misc17.swift:258](../shim/Misc17.swift#L258)|7 · CGF+1d8ac60,2398e98,2c24910…|~ChatGPTHealth、~ChatGPTMediaPhotoPicker|弹层|已将拟合高度转为系统 detent，page 与显式选择保留，见弹层实测。|
|View.scrollBounceBehavior|[OS16Presentation.swift:105](../shim/OS16Presentation.swift#L105)|141 · CGF+1be9ec0,1bfba8c,1c8f420…|~ChatGPTSharing、~CodexRemoteThread|透传|用背景或系统回调，探针不占栈空间。应用收到测量值后可再次排版。|
|View.scrollClipDisabled|[SwiftUIView.swift:296](../shim/SwiftUIView.swift#L296)|58 · CGF+1d9dd94,1eb8e10,1ecd3bc…|~ChatGPTImageGen、~ChatGPTMessageWidgets|裁剪|已按视口恢复越界显示，最后一个请求释放时恢复原裁剪。见实测。|
|View.scrollIndicatorsFlash|[SwiftUIView.swift:303](../shim/SwiftUIView.swift#L303)|3 · CGF+5008648,6222ce0,6bc8e1c|^ChatGPTMedia、~ChatGPTMessages|透传|事件、反馈或指针效果不单独请求空间。|
|View.scrollPosition.id|[Scroll.swift:1494](../shim/Scroll.swift#L1494)|17 · CGF+1eb8f68,1ec142c,24c549c…|^ChatGPTImageGen、~ChatGPTPluginsDirectory|滚动|按可见视口和偏移近似。内容长度改变可能影响停靠点，未模拟所有手势。|
|View.scrollPosition.position|[Scroll.swift:1491](../shim/Scroll.swift#L1491)|14 · CGF+1ecdcac,23df6a0,25ce9e8…|~CodexRemoteThread、^ChatGPTSpace|滚动|按可见视口和偏移近似。内容长度改变可能影响停靠点，未模拟所有手势。|
|View.scrollTargetBehavior|[Scroll.swift:1497](../shim/Scroll.swift#L1497)|16 · CGF+1eb8e58,1ec1394,1ecdbdc…|^ChatGPTImageGen、~ChatGPTImageGen|滚动|按可见视口和偏移近似。内容长度改变可能影响停靠点，未模拟所有手势。|
|View.scrollTargetLayout|[SwiftUIView.swift:304](../shim/SwiftUIView.swift#L304)|32 · CGF+1eb956c,1ec1800,1ecf1d0…|^ChatGPTImageGen、^ChatGPTPluginsDirectory|子项|目标监听可重包栈和变参子树，测量来自背景，间距和惰性复用需核对。|
|View.scrollTransition|[Scroll.swift:1636](../shim/Scroll.swift#L1636)|3 · CGF+2ab6a00,6ceb7dc,1be8a80|^ChatGPTFamily、^ChatGPTPlaces|绘制|使用 identity 相位。滚动时缩放和绘制边界可能有差异。|
|View.searchable|[SwiftUIView.swift:331](../shim/SwiftUIView.swift#L331)|4 · CGF+17f3c94,27e25b4,2d2452c…|~ChatGPTHistory、~ChatGPTSettings|栏位|系统搜索和背景绑定，导航栏安全区归系统。按范围不改搜索。|
|View.sensoryFeedback.closure|[Misc17.swift:80](../shim/Misc17.swift#L80)|2 · CGF+4eb8c88,7cce48c|~ChatGPTCloudBrowser、~ChatGPTMessageInputUI|透传|事件、反馈或指针效果不单独请求空间。|
|View.sensoryFeedback.condition|[Misc17.swift:76](../shim/Misc17.swift#L76)|5 · CGF+23a34b4,4fc6314,4fc63e4…|~ChatGPTMedia、~ChatGPTMessageReactions|透传|事件、反馈或指针效果不单独请求空间。|
|View.sensoryFeedback.trigger|[Misc17.swift:73](../shim/Misc17.swift#L73)|14 · CGF+1bea290,49416cc,5508e54…|~ChatGPTMessageInputUI、~ChatGPTMessageInput|透传|事件、反馈或指针效果不单独请求空间。|
|View.textEditorStyle|[Misc17.swift:183](../shim/Misc17.swift#L183)|1 · CGF+267ac24|^ChatGPTProjects、ChatGPTProjects|文本|plain 隐藏滚动背景，文本容器由 16 管理，行内缩进未证。|
|View.toolbar|[Misc17.swift:395](../shim/Misc17.swift#L395)|10 · CGF+1eaf8b4,1ebcfa8,23e3060…|^ChatGPTConversationSidebar、~ChatGPTImageGen|栏位|不移除默认项，若有侧栏开关可能占横向空间。|
|View.toolbarBackgroundVisibility|[SwiftUIView.swift:316](../shim/SwiftUIView.swift#L316)|18 · CGF+1e2bc64,1eaf940,1eb41ec… XPLAT+94e4c8|~ChatGPTImageGen、~ChatGPTNovaRoot|栏位|系统 toolbar/toolbarBackground，导航栏或标签栏可改变安全区。|
|View.toolbarTitleDisplayMode|[Misc17.swift:396](../shim/Misc17.swift#L396)|49 · CGF+1e87294,24d3da0,259d69c…|~ChatGPTSettings、~ChatGPTAutomation|栏位|inline 映射系统 inline。inlineLarge 回退 inline，未认定实际使用。|
|View.toolbarVisibility|[SwiftUIView.swift:311](../shim/SwiftUIView.swift#L311)|40 · CGF+1e2bc20,2283114,23dcc20… XPLAT+94e480|~TibroCore、~ChatGPTConversation|栏位|系统 toolbar/toolbarBackground，导航栏或标签栏可改变安全区。|
|View.transaction|[Animation17.swift:422](../shim/Animation17.swift#L422)|7 · CGF+1ec5260,393cb0c,6563674…|~ChatGPTImageGen、~CodexRemoteThread|透传|静止时不另设尺寸，动画中间帧、合成和过渡有降级。|
|View.typesettingLanguage.explicit|[Misc17.swift:423](../shim/Misc17.swift#L423)|1 · CGF+8c260e8|^Files、Files|文本|忽略语言覆盖。断行、理想宽度和行数可能不同，不更改应用语言。|
|View.typesettingLanguage.locale|[Misc17.swift:422](../shim/Misc17.swift#L422)|2 · CGF+4cc5168,4ccac14|~ChatGPTBrowserAuth、ChatGPTBrowserAuth|文本|忽略语言覆盖。断行、理想宽度和行数可能不同，不更改应用语言。|
|View.visualEffect|[Scroll.swift:1632](../shim/Scroll.swift#L1632)|21 · CGF+1bea6cc,1bfbd64,1ecca8c…|^ChatGPTConversationHome、~TibroCore|绘制|背景读几何后变换。位置和缩放可能晚于首帧，非前景占位。|
|ViewAlignedScrollTargetBehavior|[Scroll.swift:203](../shim/Scroll.swift#L203)|48 · CGF+2ab63fc,1f2ff00,4941b74…|^ChatGPTFamily、~ChatGPTImageGen|滚动|按可见视口和偏移近似。内容长度改变可能影响停靠点，未模拟所有手势。|
|WindowGroup.lazyContent|[SwiftUIScene.swift:313](../shim/SwiftUIScene.swift#L313)|1 · MAIN+141c4|~ChatGPTAppLauncher|系统|系统导航、文件面板或窗口决定容器和安全区，仅内部内容决定子树度量。|
|_ContainerValueWritingModifier|[Containers17.swift:40](../shim/Containers17.swift#L40)|2 · CGF+929ae3c,93406e8|~SwiftUIStyleguide、ChatGPTSettings|透传|写入或读取特征，布局取决于消费方。|
|_GeometryGroupEffect|[Animation17.swift:439](../shim/Animation17.swift#L439)|0 · 未见直接调用|^ChatGPTAutomation、ChatGPTMessageInput|透传|静止时不另设尺寸，动画中间帧、合成和过渡有降级。|
|_LayoutDirectionBehaviorEffect|[Animation17.swift:451](../shim/Animation17.swift#L451)|0 · 未见直接调用|~SwiftUIStyleguide、^SwiftUIStyleguide|绘制|走 16 镜像效果，不改 stack 排列次序。|
|_ShapeSubtraction|[Tabs18.swift:371](../shim/Tabs18.swift#L371)|0 · 未见直接调用|ChatGPTBusinessAgentUI、TibroCore|形状|尺寸由左形状决定，差集只作用于路径。|
|_TextRendererViewModifier|[Tabs18.swift:293](../shim/Tabs18.swift#L293)|1 · CGF+7fc144c|^OAIMarkdownUI、ChatGPTBazaar|文本|保留系统文本，未应用自定义绘制外扩或 renderer 尺寸。|
|_TupleTabContent|[Tabs18.swift:51](../shim/Tabs18.swift#L51)|4 · CGF+14389c4,1439150,144a6d0…|^ChatGPTCreatorProfiles、~ChatGPTCreatorProfiles|标签|转系统 TabView、tabItem、tag。无标签页和隐藏栏见实测，徽标及系统默认图标度量未证。|
|_ValueTransactionModifier|[Misc17.swift:587](../shim/Misc17.swift#L587)|9 · CGF+d147bc,3928998,92d42a8…|~ChatGPTCalpico、~ChatGPTCalpicoRooms|透传|静止时不另设尺寸，动画中间帧、合成和过渡有降级。|
<!-- END index -->
