# Library 整页布局核对

适用于 ChatGPT 1.2026.342 的 arm64 镜像。下文地址都是十六进制的 ChatGPT.framework/ChatGPT 虚拟地址，位于 __TEXT 的部分也可直接按文件偏移查找。长度均以 pt 计。这里只重建排版与本地交互，不构造账户、依赖注入容器、远程文件或业务请求。

## 如何读证据

从 __swift5_proto 的 View / ViewModifier conformance 取 Body 的 typeref 和 getter 见证，跟随分支到构造函数。用 __swift5_fieldmd 核实字段和枚举，按 ADRP、GOT、chained imports 解析 SwiftUI 调用。区分按位传递的 CGFloat、可选值的 tag 和直接用浮点寄存器的参数。例如 2fb38ac–2fb38b0 的两条指令共同装入 0x4050800000000000，即 66，仅读高 16 位会得到 64。通用包装、条件内容及可选修饰器只说明可用分支，不能据此声称某个账户会选中该分支。

s20 原图是 1125 × 2436 px。选中胶囊约在 x=48…261、y=1106…1238，第一枚文件图标约在 x=48…168、y=2133…2253，搜索胶囊约在 x=96…1029、y=2164…2308。可见标题在顶栏，页签上下都有大片空白，首个文件与搜索框重叠。按 3× 推算的画布为 375 × 812 pt，胶囊高 44、图标宽 40、搜索框高 48，两个文件图标顶端约相隔 67。无法仅凭图片判定设备显示模式或缩放历史。主实验按指定 414 × 896 pt 建窗，直接量窗口，绝不把截图的文件名作为样本。原图只在本地忽略区。

## 导航、分页与锚点

下表均由内到外。类型地址指 Body，见证列在括号中。

| 层级 | 342 的构造顺序与参数 | 位置 |
|---|---|---|
| SpaceScreen | 有独立路径的分支将 SpaceNavigation 加上 FolderRoute → DetailScreen? 目的地和可选工具栏，放入 NavigationStack(path:)，外接 SpaceCreationPresentationHost 覆盖层、出现动作及两次 onChange。另一分支复用导航。外层 Group 还有两个可选环境值及窗口探针。 | ae57f66 (2ff86f0 → 2ff7b24)，2ff7e0c、2ff81dc、2ff82dc、2ff8420、2ff8504 |
| SpaceNavigation | TabContainer 的内容选择 ImagesScreen 或 Collection.Screen<…TabContainerHeader>。依次接两处 item 目的地、出现动作、可用时设置滚动边缘效果、可选背景、标题及显示模式、标准工具栏背景、侧栏工具栏、PresentationHost。工具栏按状态组合 principal、trailing、primaryAction、筛选、创建和更多操作。 | ae5c64c (2ffa284 → 2ff8884)，2ff8f08、2ff8ff8、2ff90c4、2ff91b0、2ff921c、2ff9250–2ff9264、2ff9acc–2ffa1d4 |
| 分页状态 | Space.Tab 依次为 suggested、favorites、images、all。主导航以 LazyState 存每页的 ScrollPosition，初始 Never、.top，按键生成 Binding。详情另有枚举和字典。 | ba1d9ec、ba1eb5c、ae5ba5a、ae5ba72、2ff9614、2ff9628、3090744、3090b6c、954e4b4 |
| TabContainer | Page 的 ForEach 产生 Tab(value:content:) 和 EmptyView 标签。内容背景色忽略全部边缘，隐藏 .tabBar，接可选背景。TabView(selection:) → .tabBarOnly → 环境 CGFloat? 高度 → 以 TabContainerHeaderTop 作 overlayPreferenceValue → id → top scrollContent → 动画、背景 → ReplacingFloatingSearchBar → onChange → onDisappear。 | aea1fc2 (343d4a8 → 343ac64)，343c2a4、343c3d4、343c44c、343c4e4、343b954–343b988、343ba00、343bae8、343bb34、343bbb8、343bc3c、343bc88、343bd24、343bdb0、343be48 |
| 高度与边距 | 343b6a4–343b6b4 比较页数与 2。343b9b0–343b9dc 选择高度值或 nil。343bb60–343bba4 另取页数，比较 1，以可选 tag 传出多页 nil、单页 16。nil 不等于显式 16。可见动画分支的 easeOut 时长为 0.22 或 0.18 s。 | ba2d238 含 reduceMotion、usesNovaSearchLayout、showsTabBarReplacementControls、novaPhoneContentHorizontalMargin、LazyState<CGFloat>；3463e00 → Array.count；343b718–343b74c |
| TabContainerHeader | 环境高度缺失时不生成占位。有值时 Color.clear.frame(height:) → 写 .top 锚 → accessibilityHidden。写入闭包检查页与模型选中值相等。 | aea2160 (343d744 → 343d4ac)，343d50c–343d558、343d578、343d5ec、343d628、343d660–343d740 |
| 覆盖层 | GeometryReader 解锚点，Tabs → vertical padding 16 → horizontal scrollContent 取 novaPhoneContentHorizontalMargin，缺省 16 → bottom scrollContent **0** → DuoContentColumn → 高度测量 → y 偏移 → 透明度 → 命中与无障碍控制，外层裁剪。可交互性用 y + 已测高度判断。 | 343cbb4、343cbec、343cfe4、343d07c–343d098 → 144f584、343d0b4–343d108、343d134–343d170 → 2836a8、343d1b8、343d2b8、343d330、343d37c–343d460 |
| Tabs | ScrollViewReader 中横向滚动，隐藏双轴指示器，fixedSize(horizontal: false, vertical: true)，选中值 onChange(initial: true)。OAISegmentedTabBar 先写 style，再写 feedback。Binding 驱动选择，动画受 reduceMotion 影响，fitContent=true，最小缩放 0.85，feedback 为 disabled。 | aea1d60 (3437460 → 3436a64)，3436c70、3436e54–3436ef8、3436fac–3436fc0、3437230、3437268–343729c、34372d4、343732c–3437338 |
| 段式标签 | Body 有系统 Picker 与 CustomStyle 分支。此处显式取 Custom。普通和选中字体都取 body、medium（93fbdb4 → 940496c，93fbdac）。两处指示器轴集由 5532b8 组合 vertical 和 horizontal（3436e90、2f8dda4）。Custom 字段顺序见 bbe14ec。标签垂直留白 10、样式横向留白 0、按钮垂直留白 0、间距 8、最小标签高 24。fitContent 分支另给左右各 16。默认标签至少 44 高，整条至少 76；可随文字变高。 | b42a5c0、b430eba、92dfd88、92dfda8、92dfe38–92dfe90、92e1680、92e181c、92e29c0–92e29e8、92e2c70–92e2c90 |

SpaceNavigation 在 2ff9250 传入 enabled=true，2ff9264 调用 933d988。933d9f4 检查 26，旧版本在 933da3c 加上 StandardToolbarBackgroundModifier（bbe4fd0、b43034a）。933da8c–933daa8 取环境背景色，缺省走 94050a8 的颜色资源分支，关闭时才用 clear。933daec、933db38 设置 navigationBar 的 toolbarBackground 颜色。宿主用系统背景色代替，未加载该资源，也不强制栏的可见性。

## 文件、卡架和图像

* **Collection.Screen** 的 ae57708 (2f94c70 → 2f92a54) 由 GeometryReader 和环境分支构建垂直 ScrollView。VStack 居中、间距 0，先 Header，再是注入 Cards?、FolderPreviews? 的 Content。先固定代理宽度，再设顶对齐的 minHeight = max(0, 代理高度 − floatingSearchBarBottomOverlap)。随后 scrollPosition、交互式键盘收起、垂直 always 回弹，按条件可刷新。外部另有 ManagementSelection? 和 Presentations。见 ba1e788、2f93898–2f93970、2f93ae4–2f93b48、2f93b58–2f93be0、2f93308–2f933cc。
* **ImagesScreen** 的 ae52082 (2fe540c → 2fe4514)、ae53ef8 也是先 Header，再选择 Content 或可选提示与 Results。VStack 为 leading、间距 0，最小高度同样扣除 overlap。这里另外写入 FileLibraryContentLayout，依次接 scrollPosition（anchor 参数 nil）、交互收键盘及 always 回弹，含可选刷新和滚动边缘效果。见 ba1daec、2fe487c、2fe4900–2fe49f8、2fe4cb8–2fe4d34、2fe4f98–2fe4fd0。初始位置 .top 和修饰器的可选 anchor 是两个参数。
* **Content / Results** 的 ae578be、ae578fa (2fab0b0、2fb22d0 → 2fb1428) 对 Collection.Section 做 ForEach。正常结果有 leading、spacing 16 的 LazyVStack，另有 leading、spacing 16 的 VStack 分支，空态、加载、错误与分页触发器不等价。空态伸展到最大宽高，最小高度 160。SpacesUI.EmptyState 自身是居中 VStack，间距 16，图形 40，内部图标 24，文字栈间距 4。见 2fb19ac–2fb1a38、2fb1bac–2fb1bf4、2fb1d98–2fb1e3c、aea06a2、343226c–3432270、3432408、3432498–343249c、34326d4。
* **CollectionSectionView** 的 ae5be62 (2fb63ac → 2fb5570) 按 FileLibraryContentLayout.grid/list 选择 leading 栈的间距 −2 / 0，标题可选。列表分支再用 spacing 0 的 LazyVStack，环境含背景和 horizontalPadding。其他分支为预览卡架或 LazyMosaicGrid。SectionHeading (ae62a68，2fb6708 → 2fb63d8) 在 grid/list 垂直 padding 12 / 0 后设最大宽度和 leading、minHeight 44，可包 plain 按钮。SectionHeader 的 HStack 间距 5，medium 标题、可选披露图标及 20 / 12 两个缩放指标。见 2fb5580–2fb5594、2fb5abc–2fb5b40、2fb64d0–2fb65d8、3435204–3435208、3435400、343551c–3435678。DuoContentColumn 的两种包装见 bbe01b0、bbe02ac；普通手机水平 padding 从可选环境读取，缺省 16，见 3439844–34398b8。
* **文件行** 的 ae5c51a (2fb4e80 → 2fb36ec) 先是居中 HStack，间距 16，选择状态可带四边 2 的指示器，然后是 ItemRowContent。垂直各 12，水平按可选 horizontalPadding，最外层 maxWidth 无限、minHeight 66、leading，接背景形状和菜单预览区。ItemRowContent (aea1dfa) 内 HStack 间距 16，图像、标签、Spacer 和尾部附件；标签 VStack 间距 2。缩略图最小宽高 40。加载占位和实际文件分支不同。见 2fb37a0–2fb38b4、430d94、27ffb0、2fb391c、2fb3ac0、2fb3d10–2fb3d20、3437b04–3437b24、34387b4–34387c0、34392a4–34392bc。66 是下限，两个文字行加留白可更高。
* **OverviewCardShelf** 的 ae62aba (2f8f9ac → 2f8dab4) 按 numberOfRows 分片，列标识取首项 ID。HStack 顶对齐、列间距 16，列内 VStack leading、间距 16，列外 containerRelativeFrame(.horizontal, alignment: .center)，宽度取 min(容器宽度, ScaledMetric)。构造处 2fb5858–2fb586c 以 section ID 2 区分双行和单行，2fb588c–2fb58d8 写入基值 **163**。横向 ScrollView 写 Card.Presentation.horizontalShelf，隐藏双轴指示器，fixedSize(false, true) → scrollClipDisabled(true) → bottom scrollContent 0。外层手机水平留白另算。见 ba1f034、ba1ddb8、307c6e4、307c784、2f8e1a8、2f8e25c、2f8e34c、307c970–307c97c、2f8dd20–2f8de84、2fb5914。
* **卡片** 的 ae5c44e 根据类型选择文件、封面、图像等分支。FileCard.Layout (aea2dbc，342c074 → 342ace4) 在 342b2b4 检查封面、展示方式和无障碍字号。方形分支使用比例 1 与 overlay，另一分支可给媒体 108 的高度。VStack 间距 0，外部 1，媒体裁剪，分隔线高 1，说明区水平 12、垂直 10、leading、minHeight 60。见 342b1b8–342b25c、342b400–342b4f4、342ba94–342babc、342bb6c、342bc6c、342bdd4–342be54。不能将 108 当成所有卡片的高度。
* **ImageCreationsGrid** 的 ae57c32 (2fe408c → 2fe3bc8) 为 leading、spacing −2 的 VStack，先放 minHeight 44、leading 的分区头，再放 LazyMosaicGrid，估计宽高比有 1.53846 限制分支。见 2fe3bd4–2fe3be0、2fe3d48–2fe3de8、2fe4060。aea1c98 的 LazyMosaicGrid 传入 spacing 16 和 limitsCardWidth，最小媒体高度的表达式含缩放后的指标和 16、4、14、28。见 34366c0、3436868–3436874、3462f54、343690c–3436950。真正分列的是 SwiftUIStyleguide.OAILazyMosaicGrid (b42a45e，92df91c → 92dcd20)。常规列数为 clamp(Int((W + spacing)/(170 + spacing)), 2, 4)，限制宽度时有 200 × 列数 + 16 × (列数 − 1) 上限，另有单列以及初始占位分支。见 92d2254–92d2394、92dd1a4–92dd224、92ddbe4、92ddec4、92ddf68、92dec90。414 宽普通手机的 W=382，两列各 183。真实 Item 的动态测量与重分配不会从空网格推断。

## 浮动搜索与底部空间

1. TabContainer 在 343bcf4 将 8 传给 343bd24 的包装器（bbe2d8c → b42e406）。ReplacingFloatingSearchBar (bbe57a8、b430a20、9313b10 → 931255c) 存 isPresented、groupsWithTabBar、visibleContentTopInset、replacementControls? 和 search，内部 FloatingSearchBarModifier 外还有可选底部 CompanionHost，测量高度、底部 padding、贴底 frame 和容器安全区处理见 9312a58、9312ad8、9313808、9313878、93138e0、931393c、9313984。选择替代控件与普通搜索是不同分支。
2. FloatingSearchBarModifier (bbe5740、9323360 → 93220cc) 的顺序为安全区横向处理 → 写两个 CGFloat 环境值 → 几何回调 → 条件忽略底边 → bottom scrollContent → bottom scrollIndicators → SafeAreaBarIfAvailable → 条件滚动边缘效果 → 水平安全区 → 命名坐标空间及背景。见 9322740、932276c、93227d4、93228bc–9322910、9322938–9322960、93229b4–93229e0、9322a70–9322b14、9322b74–9322c58。
3. 9322c70、9322dc8 共用 7c4131c → 1f7840，参数为平台 2、版本 26.0.0。93f4df4 跳转 9322c70，9322c7c 在 16 返回 false，93228c8 选空边集（7c6b098 → 689b38），不会忽略容器底边。16 的 9322dc8 走早返回，9322de8 清零，9322dec 跳到 9322e68。因此 16 下内容边距为 0、指示器传 nil，SafeAreaBar 的 spacing 为 0（93229f8–9322a14）。9322e80 处的 max(0, contentBottom − searchBarTop) 及缺测时按搜索高度与安全区求和的路径不能无条件套给 16。bbf8d18 → b455f12 的版本包装器在 9595e4c 调用 safeAreaInset，另有 9595f10 的 safeAreaBar。不能再给列表额外加一整条搜索栏。
4. SpaceTabControls (aea1f50、343a1e0 → 34399cc) 读取 usesDuoLayout、usesComposerLayout、reduceMotion 和模型。3439a24–3439a3c 按状态选择 32 / 12，再按 Duo 取 16。3439cb0–3439d24 分出 composer 样式与手工构造的普通样式。后一种的 FloatingSearchBar.Style (bbe0750) 依次有 isInNavigationBar=false、horizontalPadding、outerSpacing=12、fieldHorizontalPadding=16、fieldSpacing=8，随后为颜色、关闭按钮边和定位。外部居中 maxWidth 为 768 或无限（3439e38–3439e90），还有两个 Bool 环境写入和消失回调。
5. FloatingSearchBar (aa5f32e、92bfa20) 交给 FloatingAccessorySearchBar<EmptyView, EmptyView, EmptyView> (b429ab2、92c6564 → 92bfdec)。内层 FloatingSearchFieldLayout 组合放大镜、plain TextField、隐藏的测量标签、清除与附件，外层 HStack 组合关闭、主输入及尾控件，再做 padding、flex frame、列布局、键盘观察和 geometryGroup。见 92c08a0–92c0c40、92c0f8c–92c1088、92c1448–92c189c、92c28dc–92c29a8、92c3f1c–92c4358。焦点、横竖尺寸类、tabBarPadding、novaRestingHorizontalPadding、screenEdgePadding、键盘与设备安全区等会改变取值。92c5760–92c5790 有 48 / 46 与内在高度的比较，92c628c–92c62c0 有缩放指标 + 22 与 46。普通未聚焦样本用 32 边距、48 高、离安全区底边 8，聚焦时用 12 和宽 44 的关闭按钮。这是指定输入下的重建，未观测真机键盘高度。

## 对照设计

运行入口是 `shim/T_LibraryPage.swift`，仅编入模拟器。以 `sim.yml` 的 `app=chatgpt342`、不同的 `runtime` 与独立 `tag`，传 `CC_SIM_OFFLINE=1 CC_SPACE_OFFLINE=1 CC_LIBPAGE=1`。仅宿主时用 `CC_TEST_HOST=1 CC_SELFTEST=libpage`，等待 165 秒。

* 原生组直接组合系统 TabView、ForEach、tag、tabItem 和导航，在滚动内容内留出标签与最后一行下方的空间，手算卡片列宽。兼容组使用同形 TabContent、tabBarOnly、LazyState、每页位置、活动页锚点、实测高度、内容及指示器边距、Group(subviews:) 分片、相对宽度与裁剪。相同合成内容、系统字体、图标及色彩只用于比较几何。没有加载应用图片、字体文件、文档或模型。普通字号取 large。
* `native` 直接在列表底部加 56（搜索高 48 + 底部 8），系统已有 34，另把控件贴在底部。`inset` 组只把这一步换成跨原生 TabView 的 safeAreaInset，测推荐、全部、滚到底、空态。`shim` 测工作树内的真实替代实现。`sized` 另在同一列的 containerRelativeFrame 之后加固定宽 163，隔离列宽对整页的影响。它只作归因，不能替代 `shim` 的结果。`flush` 用固定列宽和显式上边距 0，测推荐、上滚、图像、返回。组合运行另外回归 margins、tabdescriptor、space16，等待 220 秒。
* 除 `inset` 和 `flush` 外，每轮依次到推荐、上滚 36、图像、返回推荐、全部、滚到底、回顶、选择、收藏空态、推入文件夹、返回、聚焦。滚动由 UIScrollView 驱动，兼容组先按 `T_ScrollIntent.swift` 调用已注册的拖动开始回调，以便 ScrollPosition 的用户滚动状态正常写回。切页与导航由绑定驱动，聚焦检查真实 UITextField 第一响应者。返回推荐时不重发滚动命令。根层以原生导航栏标题为标记，正文用透明 UIView 做 background，convert(bounds, to: window) 取得窗口矩形。横向溢出时记录未裁剪的原始 frame，另看 PNG 判断可见部分。
* `cc_out/libpage.tsv` 每行记录主题、组、状态、标记、x、y、宽高和相对同场系统组的最大绝对分量差，单位 pt。bottom 表示窗口底到控件顶，gap 表示滚到底后的首个遮挡边界与末行底的差。阈值 1 pt。PNG 只允许在独立合成宿主内渲染该窗口，渲染倍率 2×，不截系统键盘。真实离线进程禁用页面截图，只用 `tools/space_offline.sh` 导出白名单检查与数值。
* 342 进程的 spacepath 验证真实枚举、导航及位置，libpageapp 在页头之下另行挂载已由 `T_SpaceTypes.c` 和 `T_SpaceApp.swift` 校验的九个实例。包括两种 LoadingItems、无预览的 FolderCardCover、空 ImageCreationsGrid、合成文件名 UploadFileIcon、两个计数的 SpaceTabFilterControl 和两种 NaturalMediaLayout。还检查容器进入当前窗口、出现回调和四页的首个实例位于页签和搜索框之间。非空网格使用已知比例的本地色块，文件、文件夹、选择操作和搜索都用合成内容。本工作不声称进入已登录的 SpaceScreen。

## 窗口坐标基准与失败定位

下表取 `lp05_161` 的 16.1 (20B72) 浅色手工对照。窗口 414 × 896，安全区上 44、下 34。每项为 (x, y, 宽, 高)，四舍五入到 0.01 pt。标题和胶囊宽度取决于合成文字及字号，实际文案不在日志中。

| 场景 | 标记及窗口矩形 |
|---|---|
| 推荐初始 | 标题 (172.33, 55.67, 69.33, 20.33)，页签条 (0, 88, 414, 76)，四个胶囊 x = 16 / 90.67 / 165.33 / 240，y = 104，宽 66.67，高 44 |
| 卡架和文件 | 卡片 x = 16 / 195 / 374，y = 206.33，宽高 163，第三张只露出一部分。首行 (0, 429.33, 414, 66)，图标 (16, 442.33, 40, 40) |
| 上滚后与切回 | 原始首胶囊 (16, 68, 66.67, 44)，导航栏以下可见 (16, 88, 66.67, 24)，首行 y = 393.33 |
| 图像 | (16, 206, 183, 183)、(215, 206, 183, 228.67)、(16, 405, 183, 244)、(215, 450.67, 183, 152.67) |
| 全部 | 两个分区标题 y = 164 / 620，高 44。首行 (0, 208, 414, 66)，滚到底末行 y = 740，底边 806 |
| 搜索与选择 | 常态 (32, 806, 350, 48)，离窗口底共 90。选择操作条 (0, 806, 414, 48)，首行勾选区 (16, 227.67, 27.33, 26.67)，文件图标 x = 59.33 |
| 空态与文件夹 | 空态区 (0, 164, 414, 642)，文件夹标题 (181, 55.67, 52, 20.33)，首行 (0, 88, 414, 66) |

1. **列宽。** 16.2 `lp03_162` 的 342b1c8 方形卡在基线公开 `containerRelativeFrame` 路径只有 10 × 10，第三列 x = 68，首行 y = 276.33。与手算偏差依次为 153、306、153。只加列宽的 `sized` 组恢复到表中位置。基线 `shim/SwiftUIView.swift` 的公开闭包重载返回 self。修复归 JOB LAYOUT，实际 `shim` 组不绕过该入口。
2. **可见区域。** 16.1 `lp05_161` 在 `sized` 和 `shim` 两组中，原始胶囊与手工对照重合，上滚后受实际覆盖层裁剪，只剩 y = 104…112。仅把 `sized` 的上边距从 nil 换成 0 的 `flush` 组恢复到 88…112。上滚后再切页回来得到同样结果。基线的 `length ?? 16` 同时给了垂直和水平方向 16。此处的修复让 nil 的垂直 scrollContent 采用 iOS 16 已有的留白。显式数值、横向和其他 placement 保持原逻辑。
3. **搜索框遮挡。** 16.4 `lp04_164` 及 16.1 `lp05_161` 的纯系统 `inset` 与 `sized` 均得到 adjustedContentInset.bottom = 34、末行底 862、搜索框顶 806，空态区高 698。与直接加 56 的手工对照相差 56。该结果来自 iOS 16 系统组合也能重现的行为。测试保留这组原始差值。
4. **聚焦。** `lp04_164` 浅色原生组聚焦时首个样本 y = 500.309，其他五个聚焦样本 y = 494。没有仅据此推断原因。从 `lp06_162` 起另要求 UITextField 已成为第一响应者，且每 0.2 秒测得三个相同矩形，最多等 12 个间隔，未稳定也计失败。屏幕键盘高度由模拟器决定。

## 两项兼容修复与回归

* `7b16ee3` 修正 `shim/Scroll.swift` 的可选长度重载。修复前的 16.2 `lp03_162` PNG 中，首胶囊上滚后在 y = 104 才显露。16.1 `lp05_161` 的 `visibleChip` 将多裁的 16 单独量了出来。修复后 `lp06_162` 的上滚和返回均为 y = 88、高 24。只比较原始 frame 会漏掉这个差异。
* `60e3c6f` 在 `shim/TabContentInset.swift`、`shim/Scroll.swift` 和 `shim/Tabs18.swift` 之间传递子页的 bounds 锚点。只有使用 EmptyView 作标签、处在 scrollContent 边距容器内的分页才发出锚点。仅在同宽、原点对齐时取下边超出的非负差值，使用页内的 safeAreaInset 留位。锚点在本次留位之外，同一页的下次测量不会再减去自己的补偿。没有按设备尺寸、文件数或搜索栏高度写死补偿量。
* `lp06_162` 带第一项修复，shim 和 sized 对手工基准仍有 56 的底边差。两项合用后，`shim` 组末行底为 806，滚动视图 adjustedContentInset.bottom 为 90。手工组的 adjustedContentInset.bottom 仍是 34，另外 56 属于滚动内容。比较的是窗口中最后一行与控件的实际边界，而非要求两种实现的内部 inset 相同。

每版完整的 Library 宿主有 88 张合成 PNG 和 1,054 个矩形。其中 `native`、`shim`、`sized` 各 284 个，`inset` 86 个、`flush` 116 个。失败统计按检查名计算，一次 frames 检查可以包含多个不一致的矩形。详见 [状态与 CI 记录](STATUS_libpage.md)。

测量和观感有两处区别。手工组将标签放在正文内，滚动时会画到导航栏后方，兼容组按 343d37c–343d460 的覆盖层裁剪。两者比较导航栏以下的可见部分。横向卡架是否能在侧边留白内露出下一张还受 scrollClipDisabled 影响，窗口矩形本身不说明裁剪效果。系统 16 的模拟器不具备新系统的 Liquid Glass 或 scrollEdgeEffect，不据此判断商品版的玻璃、滚动边缘模糊和实际素材。背景、文字和图标均使用本地替代或合成内容，未采集登录后页面。
