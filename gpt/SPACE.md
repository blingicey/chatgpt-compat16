# Library 342 · iOS 16 兼容性核查

## 先查中止、陷阱和内存布局

地址为 342 arm64 CGF 偏移。以下风险并不表示已在设备复现。测试列是对应的检验位置，执行结果另见 STATUS_space.md。路径默认相对 shim/。

| 使用点 | 实现 | 检验 | 风险及依据 |
|---|---|---|---|
| 0xaea1fc2、0x343aef0 ForEach<Array<Page>, Tab, Tab<Tab, V, EmptyView>> | Tabs18.swift:65,66–89 | tabstyle、space16 | 走 body 会 ccFatalAPI，预期走 _identifiedView。Mirror 未找到 ID 或重复时用位置，重排可能串页。 |
| 0x343aedc、0x343c2a4 Tab 的叶节点与 Never | Tabs18.swift:29,109–112,120 | tabstyle、space16 | 误派发至 Never._identifiedView 会 ccFatalAPI。标签为 EmptyView，不能用普通 View 行替代。 |
| 0x343b960 .tabBarOnly | Tabs18.swift:158–173 | tabstyle、tabstylesys、space16 | 旧实现首次布局已发生 AttributeGraph abort。基线用 key path，值级 unsafeBitCast 仍要求空 style 下布局一致。 |
| 0xaea1fc2 测试行构造 | T_TabStyle.swift:42–50 | tabstyle、space16 | 模拟器从单字段 wrapper 转 ForEach，依赖闭包间接返回及相同布局，非设备实现。 |
| Layout 默认入口 | G_Layout.swift:26–32 | spacegraph | 将 _GraphValue<Self> 当 EmptyView，存在错误属性类型风险。未证实 Space 的系统布局会走该入口。 |
| VisualEffect 默认入口 | Scroll.swift:1521–1531 | spacegraph | 将 _GraphValue<Self> 当 EmptyModifier，同类风险。未发现 Space 直接调用。 |
| 0x3083138 Section 元数据 | Section17.swift:11–16,34–38 | space16 | 内联构造要求 header、content、footer、Binding<Bool>? 顺序和布局，系统 16 Section 较小，直接转换会 trap。 |
| 0x307c76c、0x307c814 shelf 子视图与切片 | Containers17.swift:115–141 | library16、space16 | 数组下标越界会 trap，空集合或末尾不足一行必须按实际范围取值。 |
| 0xba1eb5c SpaceNavigation.__scrollPositions、0xae51794 Storage、0x2ff9614 投影 | SwiftUIObs.swift:225–245,257–278 | space16 | [Space.Tab: ScrollPosition] 的 location 仿 State<Void>，错位有内存风险，guard 失败会丢写入或给常量绑定。 |
| 0xba1e5a8 SpaceScreen.__standalonePath | SwiftUIObs.swift:225–278 | space16 | 同一包装存 NavigationPath，转场未完成就改路径可能与导航栈不符，需系统对照。 |
| 0xba1ebac CollectionItemRow.__failedImages、__measuredEmoji | SwiftUIObs.swift:225–278 | space16 | 同一行两个不同存储类型，行复用、重新插入可能错用状态。 |
| 0x2fe4910 ScrollPosition、0xae53ef8 滚动容器 | Scroll.swift:83–124,543–659,1491 | space16 | 绑定更换时旧命令或用户回写可能串页。383、961 两处 best! 均由同一表达式短路保护，未见无条件解包。 |
| EnvironmentValues 非可选 Observable 读取 | SwiftUIObs.swift:57–60 | 静态排查 | 缺少对象会 ccFatalAPI，现有 Space 存储的 Environment 字段不等同此入口，未确认该导入可达。 |

两处菜单调用 0x2fee5d8、0x2ffb1b8 的符号均为系统 contextMenu(menuItems:)。带 preview 的配置单独测试，不由这两个调用推断。0x2fb4588 附近的高版本分支不作为 iOS 16 已发生故障。
