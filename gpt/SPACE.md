# Library 342 · iOS 16 兼容性核查

## 先查中止、陷阱和内存布局

地址为 342 arm64 CGF 偏移。以下风险并不表示已在设备复现。测试列是对应的检验位置，执行结果另见 STATUS_space.md。路径默认相对 shim/。

| 使用点 | 实现 | 检验 | 风险及依据 |
|---|---|---|---|
| `0xaea1fc2、0x343aef0 ForEach<Array<Page>, Tab, Tab<Tab, V, EmptyView>>` | Tabs18.swift:65,66–89 | tabstyle、space16 | 走 body 会 ccFatalAPI，预期走 _identifiedView。Mirror 未找到 ID 或重复时用位置，重排可能串页。 |
| 0x343aedc、0x343c2a4 Tab 的叶节点与 Never | Tabs18.swift:29,111–114,122 | tabstyle、space16 | 误派发至 Never._identifiedView 会 ccFatalAPI。标签为 EmptyView，不能用普通 View 行替代。 |
| 0x343b960 .tabBarOnly | Tabs18.swift:158–173 | tabstyle、tabstylesys、space16 | 旧实现首次布局已发生 AttributeGraph abort。基线用 key path，值级 unsafeBitCast 仍要求空 style 下布局一致。 |
| 0xaea1fc2 测试行构造 | T_TabStyle.swift:42–50 | tabstyle、space16 | 模拟器从单字段 wrapper 转 ForEach，依赖闭包间接返回及相同布局，非设备实现。 |
| Layout 默认入口 | G_Layout.swift:26–34 | spacegraph | 已用 key path。NaturalMediaLayout 的 Layout 见证表含 0xb09760，共享入口经 0x7c76ea4 调用该默认方法。未证实 16 实际分派。 |
| VisualEffect 默认入口 | Scroll.swift:1521–1533 | spacegraph | 已用 key path 将效果投影为 EmptyModifier。未发现 Space 直接调用。 |
| 0x3083138 Section 元数据 | Section17.swift:11–16,34–38 | space16 | 内联构造要求 header、content、footer、Binding<Bool>? 顺序和布局，系统 16 Section 较小，直接转换会 trap。 |
| 0x307c76c、0x307c814 shelf 子视图与切片 | Containers17.swift:115–141 | library16、space16 | 数组下标越界会 trap，空集合或末尾不足一行必须按实际范围取值。 |
| 0xba1eb5c SpaceNavigation.__scrollPositions、0xae5ba5a Storage、0x2ff9614 投影 | SwiftUIObs.swift:227–245,257–278 | space16 | [Space.Tab: ScrollPosition] 的 location 仿 State<Void>，错位有内存风险，guard 失败会丢写入或给常量绑定。 |
| 0xba1e5a8 SpaceScreen.__standalonePath | SwiftUIObs.swift:225–278 | space16 | 同一包装存 NavigationPath，转场未完成就改路径可能与导航栈不符，需系统对照。 |
| 0xba1ebac CollectionItemRow.__failedImages、__measuredEmoji | SwiftUIObs.swift:225–278 | space16 | 同一行两个不同存储类型，行复用、重新插入可能错用状态。 |
| 0x2fe4910 ScrollPosition、0xae53ef8 滚动容器 | Scroll.swift:83–124,543–659,1491 | space16 | 绑定更换时旧命令或用户回写可能串页。383、961 两处 best! 均由同一表达式短路保护，未见无条件解包。 |
| EnvironmentValues 非可选 Observable 读取 | SwiftUIObs.swift:57–60 | 静态排查 | 缺少对象会 ccFatalAPI，现有 Space 存储的 Environment 字段不等同此入口，未确认该导入可达。 |

两处菜单调用 0x2fee5d8、0x2ffb1b8 的符号均为系统 contextMenu(menuItems:)。带 preview 的配置单独测试，不由这两个调用推断。0x2fb4588 附近的高版本分支不作为 iOS 16 已发生故障。

## 范围和识别方法

按 342 原始 arm64 镜像的 __swift5_types 父链分组，ChatGPTSpace 有 186 个名义类型，ChatGPTSpacesUI 有 76 个。另纳入 ChatGPTFileLibrary.LibraryGridVideoThumbnail、SwiftUIStyleguide.FloatingSearchBar 及其 FloatingAccessorySearchBar。ChatGPTSpaces 文档编辑器和其他业务模块没有整模块并入。

* 从 __swift5_fieldmd、__swift5_assocty 及 SwiftUI 协议见证读取符号引用，按 LC_FUNCTION_STARTS 分函数，跟踪 B、BL、ADR、相邻 ADRP + ADD/LDR、桩和绑定。从见证和类型入口逐层展开至没有新增函数（最深 22 层，含异步指针，17,696 个函数起点），另扫 0x2f84150–0x3091200 和 0x3425000–0x3460ba4 及其调用链。与 genuine_CGF.tsv 和 relocated_CGF.tsv 逐符号相交。表内地址是样例调用、取址或类型引用，均为十六进制。
* 共享辅助函数和相邻代码会扩大候选范围。仅见相邻辅助函数、直接调用者在区间外的 0x3423e5c、0x3424800、0x3424f6c 分别涉及 presentationCompactAdaptation、手势 coordinator、scrollTo(edge:)，不作为 Library 本身调用的证据。弱协议槽不当成可调用实现。间接调用、动态选择器、跨模块回调及版本分支无法由这套静态扫描穷尽。
* 同一类型的 descriptor、metadata accessor、协议见证放在该类型一行，同一方法的 opaque descriptor 和函数放在对应方法一行。列出的测试是覆盖关系，不代表已在本轮执行。间接覆盖不能证明具体分支执行。系统重定位另标出。路径除标明根目录的 vendor、apps、tools 外均相对 shim。

## 页面和类型的对应关系

* **主页面** 0xba1d9ec Space.Tab 为 suggested、favorites、images、all。SpaceNavigation 的字典为 0xae5ba72，Storage 为 0xae5ba5a。0xba1dee0 是不同的 Space.Collection.DetailScreen.ViewModel.Tab，含六项，字典为 0xae517ac，Storage 才是 0xae51794。两者分别在 0x2ff9614、0x2fb7610 投影，0x3090b6c 取 Never，0x3090744 传入 edge 的零值，0x954e4b4 调用 Binding.init(get:set:)。space16 检验同形字典和完整导航，spaceapp 检验两个真实包装类型并用主枚举切换。
* **列表和图片** 0xae53ef8 组合了 ScrollView、VStack、TabContainerHeader、条件内容、Results、EnvironmentReader 和 ImageCreationsGrid。0xae545ac 是 Results 特化。网格自身的 Body 为 0xae57c32，含 SectionHeader 与 LazyMosaicGrid<Array<Item>,Entry>，并非普通 LazyVGrid。0xae578be 遍历 Collection.Section，具体行类型、卡片及动态预览状态分别见下表。
* **卡片与预览** 0xae5c44e 对应 CollectionItemCard 的 Body，失败集合为 LazyState<Set<ImageRepresentation>>。0xae62a12 对应 PageCardPreview 的 Body，存 LazyState<Bool> 和 LazyState<Int>，关注可见性与像素宽度。FolderCardCover 是 0xae62c4c，存 LazyState<Entry?>，依赖可选 FolderPreviews。0xae66944 是 LibraryGridVideoThumbnail，依赖 VideoThumbnailSource。0xaea2af2 的 ImageCardMedia 使用 NaturalMediaLayout 和 LazyState<ImageRepresentation?>。这五条路径不能相互代替。
* **搜索** 0xaea1fc2 组合了可选 SpaceTabControls 和 CompanionSearch。前者 0xaea1f50 包住 FloatingSearchBar，0xaa5f32e 再到 FloatingAccessorySearchBar<EmptyView,EmptyView,EmptyView>，后者有 FocusState、多个 Binding 和十个 LazyState 字段。CompanionSearch 0xba2d4a8 存 SpaceTabViewModel 协议对象，没有单独的 View.Body。space16 用系统导航搜索栏测试进出，spacefield 仿照浮动栏的 Binding 和 FocusState 结构，不装载听写或账户模型。search16 是独立回归。
* **离线边界** SpaceScreen、SpaceNavigation、DetailScreen、SpaceTabControls 需要真实模型和注入依赖。文件行依赖 ImageRepresentation 及选择环境，非空网格依赖真实 Item，视频缩略图需要源和加载器。未调用账户模型构造器、未注入账户或资源。space16 的文件行使用本地 Set、元组、系统图标和可见性回调，菜单和筛选为同形控件，文件夹按钮返回由 UINavigationController.popViewController 驱动，不是物理触屏。

## 测试和证据边界

| 测试 | 入口 | 能判定的行为 |
|---|---|---|
| space16 | T_Space.swift:235 | 四页选择、命令写入及实际偏移、开始拖动的回写、滚出与再进入、列表和网格互换、选择和空态、导航搜索、两次进出文件夹、重排、删除页、重挂页和所有者、旧绑定隔离。缩略图为本地系统图标，网格用 LazyVGrid，未重建 LazyMosaicGrid 的排版。 |
| spacegraph | T_Space.swift:379 | 直接进入 Layout 和 VisualEffect 两个默认方法，检查子视图挂载和原位更新。三种选择值比较 style 值的大小、步长和对齐。T_Space.swift:362 的 preconditionFailure 限于模拟器，空布局意外请求子列表才会触发。 |
| spacemenu | T_Space.swift:449 | 从 UIContextMenuInteraction 取得 SwiftUI 配置，装载预览，执行 UIAction，核对顺序和过滤后的行。不模拟长按。 |
| spaceshelf | T_Space.swift:600 | Group(subviews:) 经过按二分组、Subview.ID 和双层 ForEach，测 4→3→0→1→4 项变化和三组筛选。 |
| spacefield | T_Space.swift:686 | 浮动 TextField、可选焦点请求和 FocusState、四个 LazyState、显示及销毁。只查焦点和视图标记。 |
| spacecontrol | T_SpaceApp.swift:215–256 | 原生 ScrollView、ForEach、tag、tabItem、DefaultTabViewStyle，控制组不安装兼容滚动或状态修饰器。与后续测试共用驱动，实测变更 id 同时请求首页后的模型选择、已出现页和控制器索引，成为本次运行的基准。 |
| spaceremount | T_SpaceApp.swift:207、290–370 | 小宿主用一字节枚举和本地色块复用 342 的测试驱动。第四页切回第一页的同一轮替换整个 TabView，检查绑定、选中索引、页标识和内容偏移。 |
| spacepath | T_SpaceApp.swift:261–288 | 根据 0xae57f66 和 0xae5c64c，在 NavigationStack(path:) 中加入文件夹目的地、标题、工具栏与覆盖层。宿主用色块，离线 342 进程用九个真实实例。必须真正到达每个请求的页面。 |
| spacebase | T_SpaceApp.swift:374–420 | 保留 52121290640 使用的五实例结构，真实主枚举、普通 LazyState 初始化及直接包入 TabContentBuilder.Content 的 ForEach。与扩展版共用同一个偏移检查。 |
| spaceapp | T_SpaceApp.swift:185、T_SpaceTypes.c:11 | 仅限 342 模拟器离线进程。按固定白名单解析完整 typeref。用真实主枚举构造 Page 和 ForEach，以 Binding 读写四项位置，换页及重挂后核对 UIScrollView。详情枚举没有 CaseIterable，只验证泛型类型，不猜枚举值。 |
| tabs | T_Tabs.swift:26–58 | 三页静态 Tab 和角标。每次切换后等待渲染帧与至少 0.8 秒，核对实际出现的页面和 UITabBar.selectedItem，保留原 7.7 秒总时限。 |
| spacenative、tabstyle、tabstylesys | T_TabStyle.swift:118–169、199、232–254 | 原生组直接用系统 ForEach、tag、tabItem 和默认样式，另两组用兼容行配两种样式。检查选中控制器和重挂后的当前页头。正常回退等待转场，early.back 在推入后 0.2 秒发出。三组同跑时，先由原生组记录栈深、路径和文件夹可见性，其他组逐项比对。一致不代表提前回退成功。 |

重挂驱动依次请求 0、1、2、3，记录的目标偏移为 90、120、150、180 点。第 5 步同时变更 id 和选择 0。后两步只切 1、0，不再发送滚动命令。对于没有路径绑定的最小导航栈，match.tab4–6 要求各步模型、出现页和控制器与同场原生组一致，请求页存值正确且实际选中页按其自身存值恢复。即使系统保留末页也不表示已成功切换。spacepath 对有路径绑定的页面独立要求 0、1、0 及 90、120、90 点，无原生豁免。数值报告中的 page=-1 表示清零后没有新的 onAppear。原生组未装滚动探针，偏移相关的 -1 表示没有对应读数。

spaceapp 对每个离线叶节点先核对全部字段名、偏移、类型及值的大小、步长和对齐，再按实际 View 或 Layout 见证挂载。LoadingItems 使用布局枚举的两个 case，FolderCardCover 不提供预览，ImageCreationsGrid 传空数组，UploadFileIcon 使用合成文件名。扩展检查另有 SpaceTabFilterControl 两种计数和 NaturalMediaLayout 两种配置。叶节点进入视图树不能证明内部每条分支都运行。各轮实际执行版本详见 [状态记录](STATUS_space.md)。

## 兼容导入清单

| 应用 API | CGF | 实现 | 测试或缺口 | 风险 |
|---|---|---|---|---|
| TabBarOnlyTabViewStyle、init、TabViewStyle 见证 | 343acb8, 343b960, 343b964, aea1fc2 | Tabs18.swift:164 | tabstyle、spacegraph、spaceapp | 图属性类型错会中止 |
| `Tab<Tab,V,EmptyView>、TabContent 见证` | 343ae3c, 343aed8, aea1fc2 | Tabs18.swift:105 | tabstyle、space16、spaceapp | 布局或见证错会中止 |
| Tab.init(value:content:) | 343c2a4 | Tabs18.swift:122 | space16、spaceapp | 标签隐藏时仍要正确 tag |
| ForEach: TabContent | 343aeec | Tabs18.swift:63 | space16、spaceapp | 错入 body 会中止 |
| TabContentBuilder.Content、View 见证 | 343af18, 343af20, aea1fc2 | Tabs18.swift:33 | tabstyle、spaceapp | _identifiedView 分派错误 |
| TabView.init(selection:content:) | 343b954 | Tabs18.swift:148 | space16 用同构 Content，spaceapp 向构造器传闭包 | 错误重载会跳过 TabContent 路径 |
| toolbarVisibility(_:for:) | aea1fc2, 343c44c | SwiftUIView.swift:224 | tabstyle、space16 | 隐藏栏或页身份错误 |
| Layout._makeLayoutView 默认实现，NaturalMediaLayout 的 witness | b09760, 7c76ea4 | G_Layout.swift:31 | spacegraph 直接调用，spaceapp 挂载实际布局 | 旧图属性转换风险，系统实际分派未证 |
| `LazyState<Value>、DynamicProperty 注册` | ae515a6, 7c770a8 | SwiftUIObs.swift:227 | space16、spaceapp | 位置字偏移错误，状态丢失 |
| LazyState.Storage、.value case | ae51794, ae5ba5a, 7c770a4, 1f3535c | SwiftUIObs.swift:228 | space16 走 initially，spaceapp 核对两种 Storage 并用 value | 内联枚举布局不符会 trap |
| LazyState.init(wrappedValue:) | 2ff785c | SwiftUIObs.swift:235 | space16 | 重复初始化 |
| LazyState.wrappedValue.get | 2fed67c | SwiftUIObs.swift:269 | space16 | 行刷新错误 |
| LazyState.wrappedValue.set | 307cd00 | SwiftUIObs.swift:273 | space16 | 值更新后未失效 |
| LazyState.projectedValue.get | 2ff9614, 2fb7610, 343619c | SwiftUIObs.swift:275 | space16、spaceapp | 绑定变常量 |
| ScrollPosition | 2ff95a8, af65c10 | Scroll.swift:83 | space16、spaceapp | 旧请求跨页 |
| ScrollPosition.init(idType: Never.self, edge: .top) | 2ff9628, 2fb7624, 309074c | Scroll.swift:98 | space16、spaceapp | 初始位置或重挂偏移错误 |
| scrollPosition(_:anchor:) | ae53ef8, ae52082, 2fe4910 | Scroll.swift:1491 | space16、spaceapp | 未应用、旧页覆盖新页 |
| scrollBounceBehavior(_:axes:) | ae52082, 3004b18 | OS16Presentation.swift:105 | space16、library16 | 回弹设置残留 |
| ScrollBounceBehavior | 7c76548 | OS16Presentation.swift:6 | space16 | 系统版本差异 |
| ScrollBounceBehavior.always | 2fe49b8 | OS16Presentation.swift:9 | space16 | 短列表回弹 |
| ScrollBounceBehavior.basedOnSize | 3004a9c | OS16Presentation.swift:10 | library16 | 空页回弹 |
| ContentMarginPlacement | 2f8dadc | Scroll.swift:127 | tabstyle、spaceshelf | 内容及指示器边距混淆 |
| ContentMarginPlacement.scrollContent | 2f8de48 | Scroll.swift:130 | space16、spaceshelf | 边距叠加 |
| contentMargins(_:_:for:) 长度重载 | 343d170, 2f8de84, ae62aba | Scroll.swift:1503 | tabstyle、space16、spaceshelf | 返回后边距或偏移变化 |
| scrollClipDisabled(_:) | ae62aba, 2f8de24 | SwiftUIView.swift:215 | spaceshelf | 原样返回，卡片可能被裁剪 |
| containerRelativeFrame(_:alignment:_:) 闭包重载 | 2f8e34c, ae62aba | SwiftUIView.swift:195 | spaceshelf | 保留自然尺寸，不执行长度变换 |
| onScrollVisibilityChange(threshold:_:) | ae62a12, 2fd0be0 | SwiftUIView.swift:220 | space16 | 移出、复用后漏通知 |
| onChange(of:initial:_:) 无参数 | 2f8fc24, ae57a5c | SwiftUIView.swift:79 | spaceshelf | 重复首发或漏发 |
| onChange(of:initial:_:) 旧值和新值 | ae5239c, 2ff77ac | SwiftUIView.swift:75 | tabstyle、space16 | 缩略图加载、标签更新次序 |
| navigationDestination(item:destination:) | ae51e36, 2ff8f08 | SwiftUIView.swift:252 | library16，space16 另测 path | 目的项清空时机错误 |
| `Bindable<Model>` | ae51850, aa0d68 | SwiftUIObs.swift:13 | library16 | 模型引用或绑定丢失 |
| Bindable.init(wrappedValue:) | 2fe4688 | SwiftUIObs.swift:28 | library16 覆盖同类型 | 字段布局 |
| Bindable.init(_:) | 2ff8dcc | SwiftUIObs.swift:29 | library16 | 模型身份 |
| Bindable.wrappedValue.get | 2ffe7a0 | SwiftUIObs.swift:14 | library16 | 旧模型 |
| Bindable.projectedValue.get | 2fff4a0 | SwiftUIObs.swift:15 | library16 仅动态成员 | 投影错绑 |
| Bindable[dynamicMember:] | 2f8fc80 | SwiftUIObs.swift:20 | library16 | 切换布局不刷新 |
| `Section<Header,Rows,EmptyView>、View 见证` | 2fbc398, 2fbc450, ae628f0 | Section17.swift:11 | spaceshelf、space16 | 元组大小不符会 trap |
| `_ContainerValueWritingModifier<Bool?>` | 30831c4, 929ae3c, ae628f0 | Containers17.swift:40 | spaceshelf | 列宽标记丢失 |
| GroupElementsOfContent、View 见证 | 2f8db6c, 2f8db78, ae62aba | Containers17.swift:156 | spaceshelf | 动态子视图缺失 |
| Group.init(subviews:transform:) | 2f8dfb4 | Containers17.swift:165 | spaceshelf | 空集合变换 |
| SubviewsCollection、Collection 和 RandomAccessCollection 见证 | 2f8e060, 2f8e08c, 307c818, ae62aba | Containers17.swift:115 | spaceshelf | 下标越界会 trap |
| SubviewsCollectionSlice、Collection 和 RandomAccessCollection 见证 | 2f8e214, 2f8bb50, 2f8e418, ae62aba | Containers17.swift:130 | spaceshelf | 尾项非零起点 |
| Subview、Identifiable 见证 | 2f8e37c, 2f8e434, ae62aba | Containers17.swift:86 | spaceshelf | 复用错误 |
| Subview.ID、Hashable 见证 | 307c898, 307c8a0, ae62aba | Containers17.swift:87 | spaceshelf | 切片 ID 冲突 |
| Subview.id.get | 2f8e1a8 | Containers17.swift:96 | spaceshelf | 空切片首项没有 ID |
| ContentUnavailableView.init(label:description:actions:) | 2ffc560, ae57c7e | Misc17.swift:225 | space16 | 空页按钮和排版 |
| Text.foregroundStyle(_:) | 30062ac | Animation17.swift:531 | space16 | 颜色近似 |
| View.accessibilityLabel(_:isEnabled:) | 2fab9d0 | SwiftUIView.swift:15 | spacemenu | 无障碍标签 |
| View.accessibilityValue(_:isEnabled:) | 2fb5a2c | SwiftUIView.swift:22 | space16 | 关闭后仍读值 |
| ModifiedContent.accessibilityValue(_:isEnabled:) | 2faba34 | SwiftUIView.swift:283 | spacemenu | 已附着的标签被覆盖 |
| ToolbarItemPlacement.topBarTrailing | 2fb8354 | SwiftUIView.swift:264 | library16 | 导航项位置 |
| ToolbarItemPlacement.topBarLeading | 2ffc110 | SwiftUIView.swift:263 | library16 | 导航项位置 |
| ToolbarTitleDisplayMode.inline | 2ffbe30, 2ffc0b0 | Misc17.swift:341 | library16 | 标题高度 |
| toolbarTitleDisplayMode(_:) | 2ffc0ec, ae57c7e | Misc17.swift:351 | library16 | 标题样式 |
| ToolbarDefaultItemKind.sidebarToggle | 2ffef54, 2ffef5c | Misc17.swift:335 | space16 | 侧栏按钮 |
| toolbar(removing:) | 2ffef9c, ae522ee | Misc17.swift:350 | space16 | 原样返回，不移除 |
| LimitedAvailabilityToolbarContent.init(erasing:) | 958280c | Misc17.swift:477 | library16 | 擦除后丢按钮 |
| presentationBackground(_:) | 3004784, ae5c15a | OS16Presentation.swift:80 | library16 | 上传页背景近似 |
| NamedCoordinateSpace | 342c490 | CoordinateSpaces.swift:10 | space16 | 坐标不精确 |
| CoordinateSpaceProtocol.scrollView(axis:) | 342c4f8 | CoordinateSpaces.swift:32 | space16 | 两轴同一空间 |
| GeometryProxy.bounds(of:) | 342c504 | CoordinateSpaces.swift:72 | space16 | 返回 nil，封面回退 |
| StrokeBorderShapeView、View 见证 | 343591c, aea1596 | ShapeViews.swift:22 | space16 | 边框宽度 |
| StrokeShapeView | aea0ba8 | ShapeViews.swift:8 | space16 | 描边外观 |
| LayoutDirectionBehavior.mirrors | 3435674 | Animation17.swift:448 | space16 | 从右向左镜像 |
| _LayoutDirectionBehaviorEffect、ViewModifier 见证 | 345fd04, 345fd0c, aea1bc0 | Animation17.swift:451 | space16 | 标题方向 |
| EnvironmentValues[UITraitBridgedEnvironmentKey].set | 92cb518 | SwiftUIScene.swift:389 | library16 | 只写 SwiftUI 环境 |
| Image.init(ImageResource) | 3433b4c | SwiftUIScene.swift:349 | spaceapp 间接，分支未证 | 图标缺失 |
| Color.init(ColorResource) | 942048c | SwiftUIScene.swift:345 | 未独测 | 颜色差异 |
| _GeometryGroupEffect | 92c0738, 3ed9a8, b429ab2 | Animation17.swift:439 | spacefield | 几何分组近似 |
| ContentShapeKinds.accessibility | 92c2da4 | Animation17.swift:481 | spacefield | 映射为 interaction |
| OpacityTransition.init、Transition 见证 | 92c3400, 92c3570, 4e32f18 | Animation17.swift:331 | spacefield | 动画外观 |
| AnyTransition.init(Transition) | 92c3590 | Animation17.swift:296 | spacefield | 搜索控件进出效果 |
| ImageResource、Hashable/Equatable | 8c23db0, 8c23db8, 346315c, ae5161c | SwiftUIScene.swift:338 | lazy | 资源定位、哈希 |
| ImageResource.init(name:bundle:) | 941fa6c | SwiftUIScene.swift:341 | lazy | 资源包选择 |
| ImageResource.== | 34335ec | SwiftUIScene.swift:338 | 未独测 | 缩略图复用 |
| UIImage.init(resource:) | 3433b34 | SwiftUIScene.swift:366 | lazy | 373 再次查找并强解包，首次 nil 已回退，第二次返回不同结果仍有 trap 风险 |
| ColorResource | 9420464 | SwiftUIScene.swift:332 | lazy | 资源定位 |
| ColorResource.init(name:bundle:) | 94064e4 | SwiftUIScene.swift:335 | lazy | 资源包选择 |
| Date.AnchoredRelativeFormatStyle、FormatStyle 见证 | 2fb0b9c, 2fb0c20 | G_Date.swift:5 | backfill | 日期显示 |
| Date.AnchoredRelativeFormatStyle.init(anchor:…)  | 2fb0c0c | G_Date.swift:9 | backfill | 相对时间、大小写语境 |
| Observable | 7f8eca8 | vendor/Observation/Observable.swift:21 | library16 | 模型见证 |
| ObservationRegistrar | 3428d78, aa87150 | vendor/Observation/ObservationRegistrar.swift:17 | library16 | 状态失效 |
| ObservationRegistrar.init | 3428e80 | vendor/Observation/ObservationRegistrar.swift:304 | library16 | 观察生命周期 |
| ObservationRegistrar.access | 3428b5c | vendor/Observation/ObservationRegistrar.swift:312 | library16 | 漏注册 |
| ObservationRegistrar.willSet | 2ffce98 | vendor/Observation/ObservationRegistrar.swift:334 | library16 经 withMutation | 更新次序 |
| ObservationRegistrar.didSet | 2ffd0e4 | vendor/Observation/ObservationRegistrar.swift:346 | library16 经 withMutation | 漏更新 |
| ObservationRegistrar.withMutation | 7f8e964 | vendor/Observation/ObservationRegistrar.swift:375 | library16 | 重入 |
| withObservationTracking(_:onChange:) | 2f954dc | vendor/Observation/ObservationTracking.swift:213 | obs，非 Space 整屏 | 重挂后旧回调 |
| TaskGroup.Iterator.next(isolation:) 异步入口 | 2f84a0c, 2f7633c | Concurrency6.swift:60 | async，非 Space 任务 | 隔离近似 |
| AsyncStream.Iterator.next(isolation:) 及异步入口 | 2f9d0c0, 308735c | Concurrency6.swift:84 | async，非 Space 任务 | 取消和隔离 |
| AsyncStream.makeStream(of:bufferingPolicy:) | 32facc8 | Compat.swift:99 | 未独测 | 101 隐式解包依赖同步设置 continuation |
| swift_task_isCurrentExecutor | 2f9b5e0 | ConcurrencyCompat.c:54 | 未单测此调用点 | 隔离断言 |
| swift_getOpaqueTypeConformance2 | 2fb7cc4 | runtime.s:19 | spaceapp 间接 | 见证缺失 |
| swift_getOpaqueTypeMetadata2 | 7aede50 | runtime.s:15 | spaceapp 间接 | 元数据错误 |
| swift_getTypeByMangledNameInContext2 | 7c781c8 | runtime.s:7 | spaceapp 直接 | 类型解析失败 |
| swift_getTypeByMangledNameInContextInMetadataState2 | 7c781cc | runtime.s:11 | spaceapp 间接 | 元数据状态 |
| swift_conformsToProtocol2 | 7c78118 | runtime.s:23 | spaceapp 间接 | 见证缺失 |
| swift_getAssociatedTypeWitness | 343ad48 | mangled.c:324 | spaceapp 间接 | TabContainer 泛型元数据 |
| swift_getAssociatedConformanceWitness | 343ae6c | mangled.c:331 | spaceapp 间接 | TabContent 见证 |
| swift_willThrowTypedImpl | 2fbb210 | runtime2.s:12 | 未单测 | 调试钩子为空 |
| `_ArrayBuffer<AnyObject>._getElementSlowPath` | 3058b98 | Compat.swift:26 | 未单测此特化 | 索引非法会 trap |
| `_ArrayBuffer<AnyObject>._consumeAndCreateNew` | 7c77a5c | Compat.swift:31 | 未单测此特化 | 单字布局、所有权 |
| `Array<AnyObject>._makeUniqueAndReserveCapacityIfNotUnique` | 2fef8c0 | Compat.swift:10 | 未单测此特化 | 写时复制 |
| `Array<AnyObject>._createNewBuffer` | 7c77530 | Compat.swift:15 | 未单测此特化 | 扩容 |
| `Array<AnyObject>._appendElementAssumeUniqueAndCapacity` | 2fef8f0 | Compat.swift:20 | 未单测此特化 | 元素所有权 |
| `ContiguousArray<AnyObject>._makeUniqueAndReserveCapacityIfNotUnique` | 2fee174 | Compat.swift:41 | 未单测此特化 | 写时复制 |
| `ContiguousArray<AnyObject>._appendElementAssumeUniqueAndCapacity` | 2fedba0 | Compat.swift:66 | 未单测此特化 | 所有权 |
| `ContiguousArray<AnyObject>._endMutation` | 2fedba4 | Compat.swift:46 | 未单测此特化 | 空实现 |
| `ContiguousArray<AnyObject>.reserveCapacity` | 2fedf10 | Compat.swift:49 | 未单测此特化 | 扩容 |
| `ContiguousArray<AnyObject>._reserveCapacityAssumingUniqueBuffer` | 2fc9b74 | Compat.swift:61 | 未单测此特化 | 预留容量 |
| __StaticArrayStorage，重命名至系统 __EmptyArrayStorage | 2fe8bfc | tools/patch_bin.py:170 | spaceapp 间接 | 静态数组 ABI |
| CGContext.textPosition.set | 2fb50fc | apps/chatgpt342/data/relocated_CGF.tsv:218 | 系统 CoreGraphics overlay | 文字定位 |
| UIAction.init(title:…handler:) | 2fdef90 | apps/chatgpt342/data/relocated_CGF.tsv:172 | spacemenu 只测系统动作 | UIKit overlay |
| UIMenu.init(title:…children:) | 2fdefd0 | apps/chatgpt342/data/relocated_CGF.tsv:170 | spacemenu 只测系统菜单 | UIKit overlay |
| CGPoint: Equatable | 345e78c | apps/chatgpt342/data/relocated_CGF.tsv:243 | tabstyle 间接 | 系统 CoreGraphics overlay |
| swift_release_x20 | 2fb6938 | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_release_x19 | 2fb6af4 | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x20 | 2fe4658 | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_release_x23 | 2fb6c6c | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_release_x8 | 3007720 | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x19 | 2fb69f0 | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x8 | 2fb719c | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x21 | 2fff170 | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_release_x21 | 2fff4fc | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x22 | 2ff7734 | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_release_x22 | 2fb6ac8 | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x24 | 2ff9328 | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_release_x24 | 2ff77b8 | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x26 | 2ff7ce0 | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x27 | 2ff8c20 | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x23 | 2fb6c60 | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_release_x28 | 2fb6aec | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_release_x26 | 2ff87f0 | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x25 | 2fff510 | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_release_x25 | 2fb6af0 | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_release_x27 | 2fb69b4 | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x28 | 2f9333c | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_release_x9 | 305ad44 | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x1 | 7c7827c | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x9 | 95a11fc | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_release_x10 | 3024870 | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_release_x1 | 7c78220 | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x10 | 877ac88 | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x11 | 304f9d0 | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_retain_x2 | 7c78290 | OS16Arc.s:8 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swift_release_x2 | 7c78238 | OS16Arc.s:17 | arc16，非 Space 专项 | 寄存器或所有权错误会崩溃 |
| swiftImmortalRefCount 常量 | 2fe8d20 | OS16Arc.s:118 | arc16 | 静态数组的对象寿命 |
| Never: Encodable 见证 | 919b4cc | G_Never.s:22 | 非 Space 专测 | CollectionFileArtwork 共享调用链，未证实执行 |
| URL.host(percentEncoded:) | 902d594 | URLParts.swift:24 | 非 Space 专测 | 同一共享链，转义语义，不据此归因 |
| swift_release_x11 | 7c78228 | OS16Arc.s:17 | arc16 | 窗口扩展候选，所有权 |
| withTaskGroup(of:returning:isolation:body:) 及异步入口 | 9658d38, 9658d8c | Concurrency6.swift:19 | async，非 Space 专测 | 窗口扩展候选，隔离近似 |
| withThrowingTaskGroup(of:returning:isolation:body:) 及异步入口 | 96527c8, 9652820 | Concurrency6.swift:25 | async，非 Space 专测 | 窗口扩展候选，隔离近似 |
| ThrowingTaskGroup.next(isolation:) 及异步入口 | 9652a04, 9652a44 | Concurrency6.swift:66 | async，非 Space 专测 | 窗口扩展候选，取消与错误 |
| `Mutex<Value> 元数据` | 96f1af4 | vendor/Synchronization/Mutex.swift:37 | 非 Space 专测 | 窗口扩展候选，非可复制值布局 |
| URL.path(percentEncoded:) | 8c113cc | URLParts.swift:32 | 非 Space 专测 | 窗口扩展候选，转义语义 |

## Body 索引

仅列关联类型表中能直接解到所有者的 Body。末列限定为字段和 Body 自身的兼容引用，方法调用另见上表。

| 所有者 | 类型 | Body | 直接引用 |
|---|---|---|---|
| ChatGPTSpace.Space.CreateMenu | ba1da80 | ae521be | LazyState |
| ChatGPTSpace.Space.ImagesScreen | ba1daec | ae52082 | scrollBounceBehavior、scrollPosition、ScrollPosition |
| ChatGPTSpace.Space.Collection.DetailScreen | ba1df2c | ae51e36 | navigationDestination(item:)、LazyState、ScrollPosition |
| ChatGPTSpace.SpaceTrashScreen | ba1e210 | ae522ee | toolbar(removing:) |
| ChatGPTSpace.SpaceScreenContent | ba1e238 | ae5239c | onChange(initial:) |
| ChatGPTSpace.SpaceFilePickerScreen | ba1e254 | ae52418 | Bindable |
| ChatGPTSpace.SpaceTrashPreview | ba1e410 | ae57c7e | toolbar(removing:)、toolbarTitleDisplayMode、ContentUnavailableView、Bindable |
| ChatGPTSpace.SpaceFilePickerDirectoryPage | ba1e55c | ae5807e | onChange(initial:)、Bindable、LazyState |
| ChatGPTSpace.SpaceCreationPresentationHost | ba1e58c | ae58038 | 无直接兼容导入 |
| ChatGPTSpace.SpaceScreen | ba1e5a8 | ae57f66 | onChange(initial:)、LazyState |
| ChatGPTSpace.SpaceTrashContent | ba1e5d0 | ae57dba | ContentUnavailableView |
| ChatGPTSpace.Space.Collection.Presentations | ba1e680 | ae57a5c | onChange(initial:)、Bindable |
| ChatGPTSpace.ImageCreationsGrid | ba1e6a8 | ae57c32 | 无直接兼容导入 |
| ChatGPTSpace.Space.Collection.Results | ba1e6c4 | ae578fa | 无直接兼容导入 |
| ChatGPTSpace.Space.Collection.Content | ba1e700 | ae578be | 无直接兼容导入 |
| ChatGPTSpace.Space.CreateMenu.PresentationHost | ba1e728 | ae5782c | 无直接兼容导入 |
| ChatGPTSpace.Space.OverflowMenu | ba1e750 | ae577e4 | 无直接兼容导入 |
| ChatGPTSpace.Space.UploadTitle | ba1e76c | ae57b66 | 无直接兼容导入 |
| ChatGPTSpace.Space.Collection.Screen | ba1e788 | ae57708 | scrollBounceBehavior、scrollPosition、ScrollPosition |
| ChatGPTSpace.Space.UploadSheet | ba1ea34 | ae5c15a | presentationBackground、scrollBounceBehavior、LazyState |
| ChatGPTSpace.Space.Collection.FilterSheet | ba1ea5c | ae5c37c | 无直接兼容导入 |
| ChatGPTSpace.SpaceFilePickerContent | ba1eb38 | ae5c7dc | 无直接兼容导入 |
| ChatGPTSpace.SpaceNavigation | ba1eb5c | ae5c64c | navigationDestination(item:)、LazyState、ScrollPosition |
| ChatGPTSpace.CollectionItemCard | ba1eb84 | ae5c44e | LazyState |
| ChatGPTSpace.CollectionItemRow | ba1ebac | ae5c51a | LazyState |
| ChatGPTSpace.Space.Collection.Entry | ba1ebd4 | ae5c42a | 无直接兼容导入 |
| ChatGPTSpace.UploadSubtitle | ba1ec04 | ae5c098 | 无直接兼容导入 |
| ChatGPTSpace.Space.Collection.LoadingItems | ba1ec2c | ae5c26c | 无直接兼容导入 |
| ChatGPTSpace.CollectionSectionView | ba1ec48 | ae5be62 | 无直接兼容导入 |
| ChatGPTSpace.FolderCardCover | ba1eef4 | ae62c4c | onChange(initial:)、LazyState |
| ChatGPTSpace.PageCardPreview | ba1ef1c | ae62a12 | onChange(initial:)、onScrollVisibilityChange、LazyState |
| ChatGPTSpace.Space.ItemMenu.Modifier | ba1ef58 | ae629b2 | onChange(initial:) |
| ChatGPTSpace.Space.Collection.ItemButton | ba1ef80 | ae62cc4 | 无直接兼容导入 |
| ChatGPTSpace.FilterSection | ba1efc8 | ae628f0 | Section、_ContainerValueWritingModifier |
| ChatGPTSpace.UploadRow | ba1f00c | ae62b56 | 无直接兼容导入 |
| ChatGPTSpace.OverviewCardShelf | ba1f034 | ae62aba | contentMargins、scrollClipDisabled、GroupElementsOfContent、SubviewsCollection、Subview.ID、containerRelativeFrame、SubviewsCollectionSlice、Subview |
| ChatGPTSpace.SectionHeading | ba1f078 | ae62a68 | 无直接兼容导入 |
| ChatGPTSpace.CollectionFileArtwork | ba1f264 | ae64958 | 无直接兼容导入 |
| ChatGPTSpace.UploadControls | ba1f294 | ae6487e | 无直接兼容导入 |
| ChatGPTSpace.UploadStatus | ba1f2b8 | ae64814 | 无直接兼容导入 |
| ChatGPTSpace.UploadFileIcon | ba1f2dc | b41a720 | 无直接兼容导入 |
| ChatGPTFileLibrary.LibraryGridVideoThumbnail | ba1fa88 | ae66944 | 无直接兼容导入 |
| ChatGPTSpacesUI.Card.Caption | ba2c44c | aea1508 | 无直接兼容导入 |
| ChatGPTSpacesUI.Card.Surface | ba2c508 | aea1596 | StrokeBorderShapeView |
| ChatGPTSpacesUI.FileCard | ba2c618 | ae9fb44 | 无直接兼容导入 |
| ChatGPTSpacesUI.FolderCover | ba2c750 | aea1722 | StrokeBorderShapeView |
| ChatGPTSpacesUI.IconCardContent | ba2c7d8 | aea180c | 无直接兼容导入 |
| ChatGPTSpacesUI.ImageCard | ba2c848 | aea02d4 | 无直接兼容导入 |
| ChatGPTSpacesUI.TextAndIconCard | ba2c898 | aea0464 | 无直接兼容导入 |
| ChatGPTSpacesUI.TrashRetentionCard | ba2c8e8 | aea04c2 | 无直接兼容导入 |
| ChatGPTSpacesUI.BannerOverlay | ba2c92c | aea19a2 | 无直接兼容导入 |
| ChatGPTSpacesUI.EmptyState | ba2c9d8 | aea06a2 | 无直接兼容导入 |
| ChatGPTSpacesUI.ImageRepresentationView | ba2cb00 | aea1a8c | 无直接兼容导入 |
| ChatGPTSpacesUI.ItemMetadata | ba2cb50 | aea1ade | 无直接兼容导入 |
| ChatGPTSpacesUI.ItemThumbnailStyle | ba2cbbc | aea0ba8 | StrokeShapeView |
| ChatGPTSpacesUI.Placeholder | ba2cc00 | b271a20 | 无直接兼容导入 |
| ChatGPTSpacesUI.ScrollPaginationTrigger | ba2cc44 | aea1b8e | onScrollVisibilityChange |
| ChatGPTSpacesUI.SectionHeader | ba2ccb4 | aea1bc0 | _LayoutDirectionBehaviorEffect |
| ChatGPTSpacesUI.SelectionIndicator | ba2cd04 | aea0d9e | StrokeBorderShapeView |
| ChatGPTSpacesUI.AdaptiveCardGrid | ba2cd8c | aea1c68 | LazyState |
| ChatGPTSpacesUI.LazyMosaicGrid | ba2cdfc | aea1c98 | LazyState |
| ChatGPTSpacesUI.Tabs | ba2ce9c | aea1d60 | onChange(initial:) |
| ChatGPTSpacesUI.ItemRow | ba2cf3c | aea1dc4 | 无直接兼容导入 |
| ChatGPTSpacesUI.ItemRowContent | ba2cf84 | aea1dfa | 无直接兼容导入 |
| ChatGPTSpacesUI.ItemRowButtonStyle | ba2cfd8 | aea138a | 无直接兼容导入 |
| ChatGPTSpacesUI.SpaceAddButton | ba2d0a8 | ae55fee | 无直接兼容导入 |
| ChatGPTSpacesUI.SpaceTabControls | ba2d108 | aea1f50 | 无直接兼容导入 |
| ChatGPTSpacesUI.SpaceTabFilterControl | ba2d14c | b158320 | 无直接兼容导入 |
| ChatGPTSpacesUI.TabContainer | ba2d238 | aea1fc2 | onChange(initial:)、contentMargins、TabContentBuilder.Content、Tab、toolbarVisibility、TabBarOnlyTabViewStyle、LazyState |
| ChatGPTSpacesUI.TabContainerHeader | ba2d2d8 | aea2160 | 无直接兼容导入 |
| ChatGPTSpacesUI.ItemRowContent.Labels | ba2d5dc | aea2d22 | 无直接兼容导入 |
| ChatGPTSpacesUI.ItemRowContent.LoadingLabels | ba2d668 | aea2cf6 | 无直接兼容导入 |
| ChatGPTSpacesUI.ItemRowContent.LoadingImage | ba2d6f4 | aea2cca | 无直接兼容导入 |
| ChatGPTSpacesUI.ItemRowContent.Title | ba2d780 | aea2c82 | 无直接兼容导入 |
| ChatGPTSpacesUI.Card.SelectionMarker | ba2d828 | aea2c34 | 无直接兼容导入 |
| ChatGPTSpacesUI.TextAndIconCardIcon | ba2d858 | aea2bea | 无直接兼容导入 |
| ChatGPTSpacesUI.ImageCardMedia | ba2d880 | aea2af2 | LazyState |
| ChatGPTSpacesUI.IconCardContent.LoadingIcon | ba2d8c8 | aadcd00 | 无直接兼容导入 |
| ChatGPTSpacesUI.IconCardContent.Title | ba2d924 | aea2a96 | 无直接兼容导入 |
| ChatGPTSpacesUI.Card.IconView | ba2d960 | aea2ea2 | 无直接兼容导入 |
| ChatGPTSpacesUI.FileCard.Layout | ba2d9a8 | aea2dbc | 无直接兼容导入 |
| ChatGPTSpacesUI.Card.Badge | ba2daa4 | aea486c | 无直接兼容导入 |
