# iOS 16.4 行为自测与兼容性审查

## 当前结论

055_components 的常规构建在应用进程内通过 175/175。stderr 的 15 项 DONE 共计 151 个检查，另有 safety_test.txt 的 24 个。本文“验收记录”中的 11 组共 70/70，另有 daily 16/16。测试窗口在原应用进程中运行，未进入真实账号的会话控制器。

| 复核 | 证据 | 能确认的范围 |
| --- | --- | --- |
| 滚动和任务 | 055_components | 113 ms 赋内容，897 ms 定位列表。两次底边指令均到达 2606，末次几何值相同，17 次回调。两名兄弟任务观测取消的间隔均小于 1 ms。 |
| 按钮和见证 | 053_app、055_components | 两次应用内 border 各 10/10。实际 View.body、默认 fill、路径与两种颜色的真实渲染均通过。055 在真实和最小声明两模块测得 ProposedViewSize 大小、步幅、对齐为 25、32、8。生成表、按钮表、导出目录分别核对 20、5、379 个槽，无无效项。 |
| 类型解析 | 056_survey | 共计 351,773 条记录，769 条失败。S2、S3、S4、S5 分别为 4、13、749、3。未再出现 FloatingButtonStyle 的 109809 或 14 项 ButtonBorderShape 空结果。S4 仍有 659 项 NULLREF，其中 6 项名称含 ButtonBorderShape，另有 87 项 NULLRESULT 及 3 项 SIGSEGV。 |
| 设备库 | 057_device | 签名核对 12/12、编译和离线检查通过。保留 37 项协议描述符及 201 项弱数据为空，陷阱 0。没有 iOS 16.6.1 实机运行证据。 |

按钮一致性已改用编译器生成的实现，旧的手工注册、代理和试验开关已经移除。055 提交后，witness 的断言还增加了上述三组槽数下限，055 日志实测值均达到下限。以下保留了每次试验的原始条件和失败记录。仍需关注旧版的泛型参数包解码、异步类型查询、任务组并发约束与系统小版本差异。

## 早期构建与基线

本轮以源码和本工作树 .ci/results 下的构建产物为准。009_inventory 能在模拟器目标编译并导出 scroll、tabs、async、backfill、witness 五个入口。按大小写逐项复核，224 项第一轮符号与 10 个 ObjC 类均有导出，34 + 3 个描述符和 201 项弱导入没有导出，stubs.s 没有陷阱。另有 72 个以 WP 结尾的 Swift 公开名称和手工填充的 _g16_border_wp。该证据只覆盖编译和链接。010_welcome 的额外 ABI 探针使用了公开 SDK 不提供的 Swift SPI。014_preflight 和 015_explore 进一步定位到同一文件导入 StoreKit 和 SwiftUI 导致的 Never._IdentifiedView 冲突。现复用 Observation 的字段探针，并把 Storefront 测试放回单独的 StoreKit 文件。

## 变更

1. Scroll.swift、SwiftUIView.swift。ScrollPosition 的每条程序命令获得独立序号，避免新值从相同计数开始时被判为重复。绑定发生变化时刷新探针回调和动画信息，取消过期命令。拖动清除待执行请求，键盘和内容尺寸变化仅在原位置贴边且没有手势时继续贴边。geometry 回调在主队列按布局合并，内容边距按差值更新并在拆卸时撤销。逐行可见性由行所属 UIScrollView 的视口和实际交集计算。VisualEffect 在变换之外测量，避免把自身偏移反馈给下一次布局。scroll 的 14 个检查包括底部、增长、手动回看、两次相同 ID 和边缘命令。键盘用改变视口高度模拟，没有调起真实输入法。
2. Concurrency6.swift、AsyncIter.swift。旧实现等 body 返回才读取错误，body 等待其他任务取消时可能无法结束。现保留真实的单指针任务组供已内联的 addTask 使用，以一个等待信号的子任务保持组非空，唯一的并发读取者取得首错后调用 cancelAll。先完成读取者，再退出任务组作用域。该做法依赖 iOS 16 任务组运行时允许另一任务独占 next，超出 Swift 对结构化并发的静态保证，必须以模拟器和设备结果分别评价。旧 next 的错误通过条件转换向上传递，遇到无法表示的 Failure 则结束迭代。保留 37 个空描述符。async 使用实际 AsyncStream、AsyncThrowingStream 和泛型分派实现，未覆盖应用汇编跳板的全部寄存器排列。
3. WitnessFill.c、T_WitnessStorage.c。弱终止项从遍历所在的翻译单元分离。逐表检查类型描述符、元数据、协议、容量、运行时一致性和槽位。超过 63 个要求时给出表名和诊断，拒绝截断。005_simcompile 构建日志列出 4 个常规表和 1 个 Charts 表，另查 ButtonBorderShape。witness 测试遍历本库的导出目录，方法槽须位于映像内，继承协议的见证表可能来自堆。检查不证明各方法调用语义或见证表前缀的私有存储正确。
4. Tabs18.swift。三参数 builder 与计数 badge 直接生成旧 TabView 的标签、选项和值，沿用原有的存储布局。tabs 检查 UIKit 选中项和 SwiftUI 实际出现的页面，使用非连续标签 11、33、22、11。测试未覆盖带有自定义协议一致性的跨模块动态 ForEach。客户端导入的是 _identifiedView 分派入口，部分 Never body 仍不可求值。
5. T_Backfill.swift、G_JavaScriptCore.m、G_vImage.m。使用不含 Int128 存储的 Codable 封装测试 64 位有符号边界、符号扩展和超范围拒绝。卷积在 8×8 四通道输入上比较两个不同长度滤波核和两次 Accelerate 浮点卷积，逐通道检查 256 个字节。JavaScriptCore 覆盖 5 组 64 位值、溢出回绕、非法字符串。
6. 本轮未改变已有公开 frozen 结构体的存储顺序或原有重定向符号名。只读取本库的 Mach-O 异步指针二号字段，000_build 的 cc_next_isolation_implTu 为 80 字节，005_simcompile 为 144 字节。两者的 runtime2.s 跳板均预留 512 字节。未修改汇编或关联查找。
7. Misc17.swift 中的 _ValueTransactionModifier 保留两字段布局，另设视图状态保存上一次值。仅在之前已记录且值发生变化时调用 transform。LimitedAvailabilityToolbarContent 保留一个对象引用，在可见分支保存原始内容，按类型读取 ToolbarItem、ToolbarItemGroup 的视图和 placement。其他不透明 ToolbarContent 无法无损擦除，保留空项降级。Containers17.swift 按 Key 生成 SwiftUI trait，两个同为 Bool 的不同键互不覆盖。_TagTraitWritingModifier 在基线属于弱导入，未找到对 ContainerValues.tag 或 hasTag 的直接重定向，也没有足以把视图身份解读为显式标签的依据，因此仍不支持读取用户自定义 tag。动态 ForEach(subviews:) 和分节拆分仍有旧版限制。
8. T_ABI.swift 和 G_Storefront.swift 在模拟器核对真实 Storefront 的字段顺序与偏移，并比较 Map、ForEach、ThrowingTaskGroup 及两个模块使用的 ProposedViewSize 的内存大小、步幅、对齐。早期的 border 项比较过 ButtonBorderShape 与代理结构，移除代理后改为核对实际传参类型。通过布局核查仍不能证明跨类型销毁、绑定和图求值正确。未创建交易、执行购买、发起定位或载入地图。
9. 目标可见性只处理 SwiftUI 16 能提供明确 ID 的直接子视图。在显式注册监听器时，按子视图顺序合并一次回调。外层只有单个不透明堆栈时，无法据此恢复堆栈内的所有消息 ID。VisualEffect 的备用图入口经 EmptyModifier 透传图输入。017_compile 暴露的显式 self 捕获已修复，019_device 编译通过，设备库没有 cc_selftest_ 或 cc_round_ 测试入口。

## 验收记录

模拟器入口由 CC_SELFTEST=scroll,tabs,tabrows,backfill,witness,async,abi,targets,modifiers,toolbar 按 10 秒间隔运行，首项在启动约 12 秒后开始。单项在 7.7 秒有超时诊断。scroll 从给空宿主赋内容之前计时，另记窗口创建开销。界面使用独立的低层级窗口，结束时隐藏并清空 rootViewController。分项与结束行均以 [GPTCompat16][selftest:测试名] 加空格为前缀，同时写入 stderr 和 cc_out/selftest_测试名.txt。每个分项必须有 PASS 加以下 ID 及对应实测值，任一 FAIL、缺失 DONE 或进程提前退出均不能判通过。

| 名称 | 检查 ID | 准确的期望结束行 |
| --- | --- | --- |
| scroll | initial、append、grow、keyboard、restore、margin、manual、hidden、id1、id2、edge1、edge2、geometry、visible | DONE scroll pass=14 fail=0 |
| tabs | count、badge、select0、select1、select2、select3 | DONE tabs pass=6 fail=0 |
| tabrows | initial、change、reorder、last | DONE tabrows pass=4 fail=0 |
| backfill | insert、intersect、int128、overflow、relative、vImage、bigint | DONE backfill pass=7 fail=0 |
| witness | generated、buttonBorder、exports | DONE witness pass=3 fail=0 |
| async | rethrow、cancel-a、cancel-b、drain、body、parent、stream、throwing、generic、streamCancel | DONE async pass=10 fail=0 |
| abi | storeSize、storeFields、map、forEach、group、border、context | DONE abi pass=7 fail=0 |
| modifiers | traits、initial、change、unrelated、changeAgain | DONE modifiers pass=5 fail=0 |
| toolbar | toolbar、action | DONE toolbar pass=2 fail=0 |
| targets | first、second | DONE targets pass=2 fail=0 |
| border | lookup、cast、animation、role、size、path、castView、body、render、renderView | DONE border pass=10 fail=0 |

scroll 的贴底误差小于 3 点，ID 顶部定位误差小于 4 点，geometry 末次偏差小于 2 点。async 的两个兄弟任务均需在抛错后 200 ms 内记录取消，body 可额外等待至少 800 ms，以区分提前取消与退出时清理。witness 的计数包含导出别名，不表示相同数量的独立底层存储。

交接中的 Observation 对照实验显示 DynamicBody 在仅使属性失效时未重算，重置间接容器后能重算且保留状态。由此推测容器、环境或动态属性之一的变化参与 changed 判定，置信度中等。没有 SwiftUI 对应源码，不断言内部条件与顺序。

## 首次运行与失败定位

011_welcome 与 012_obs 使用相同快照。两次均在第一项自测开始之前于 swift::RefCounts::incrementSlow 崩溃，上层为 ChatGPT +0x3cfd398、SwiftUI +0x5691a4、ChatGPT +0x3c2c418。两次 stderr 末尾均为连续 4 次读同一个属性，未记录 WitnessFill 失败。011 有路由诊断，012 没有。该快照还不含本轮工具栏、容器键、逐值事务或目标 ID 监听改动。无法把启动失败归因给某个自测，也不能据工作流成功认定任何自测已通过。

016_explore 再现相同的启动栈。000_build、009_inventory、019_device 的库中，按 nlist 地址配对的 1119 项 GPTCompat16 公开实现与重定向关系没有发现丢失或改名。基线欢迎页图中可见 CCLazyState、CCOnChange 与描边视图，未见本轮卷动、选项卡、事务或工具栏修饰器。018_legacy 改回旧式状态存储后已开始运行自测。这支持优先核对状态存储和访问路径，不能据此排除其他路径的风险。

## 018_legacy 与 020_fixture

前者是实际应用，后者是独立宿主。两者均在模拟器中运行，且各自的低层级窗口使用自制界面。没有登录，也没有把自测视作真实会话。两次运行的 async 均为 8/8，两个兄弟任务记录的取消延迟均为 0 ms。tabs 均为 6/6，实际页面依次为 11、33、22、11，选中序号为 0、2、1、0，徽标值为 7。backfill 均为 7/7，vImage 逐通道最大差为 0。020 的 targets 为 2/2，可见 ID 从 0 到 3 切换为 10 到 13。abi 为 7/7，Storefront 两个 String 分别在偏移 0 和 16，Map 为 81/88/8，ForEach 为 40/40/8，任务组为 8/8/8，ButtonBorderShape 为 9/16/8，异步上下文 144/512。018 和 020 的进程或工作流总状态均不能代替逐项判断。

两次 scroll 均为 12/14。增长后保持底部 2426，视口缩短时应为 2556，实际仍为 2426。36 点的底边距没有保留。回看保持在 1996，两次跳到 ID 15 都到达 673，两次边缘命令都到达 2570。已把锚点比较和边距写入移到主队列。比较相邻两次布局稳定后的尺寸，避免在 UIKit 的中间通知里写入后被 SwiftUI 复原。拆除边距时只恢复留有本次写入结果的属性，另补横向指示器。

两次 witness 均为 2/3。5 张生成表共 20 槽、ButtonBorderShape 的 5 槽全部通过。72 个导出名共 379 槽，4 个空槽都在 CCEmptyVisualEffect、CCVisualEffectChain、CCReplaceSymbolEffect、CCAutomaticSymbolEffect 的继承协议首槽。核对 019 的 Mc，标志均为 0x20000，即存在运行时见证实例化器，且只有本库 WP 名称。调整后的测试只对本库名称且描述符明确指回自身模板的导出调用 swift_conformsToProtocol，要求返回相同一致性描述符并逐槽重检。生成缓冲区和外部别名仍直接读取。

020 的 modifiers 仅有超时失败。入口与下一次测试启动间隔 78.594 秒，首次检查前已经触发截止条件。现拆出独立 toolbar，使用单列 NavigationView 承载按钮。两个测试分别记录窗口挂载完成点，保持原有 8 秒限制。上述三处修改有待新运行确认。

## 024_components 和 028_build

024 的 witness 为 3/3。14 个带实例化器的本库模板全部获得匹配的运行时一致性记录，5 张生成表 20 槽、ButtonBorderShape 5 槽、72 个 Swift 导出 379 槽全部通过。modifiers 为 5/5，两个不同键得值 [true, true]，初始及无关事务没有多余事件，值变化记录依次为 [1] 和 [1, 2]。toolbar 为 2/2，确认按钮在窗口内可见并触发一次动作。该测试覆盖单个 ToolbarItem 路径。未证明任意 ToolbarContent 的组合行为。

024 的 scroll 初次挂载后触发截止，0 项功能断言执行。12.685 秒后下一个自测开始，同时出现 UIHostingController 的显示生命周期尚未结束的警告。先后两例超时均发生在首次业务检查前，缺少精确时序，不能排除模拟器调度阻塞。为区分测试宿主与功能逻辑，改为先挂载空的低层级窗口，再在下一次更新填入列表。各挂载阶段记录相对耗时，14 项断言与 7.7 秒截止不变，正常计划耗时约 4.9 秒。

028_build 为真机目标的库编译，未上机。与 000_build 和 009_inventory 对比，1119 项实现与导出名称配对一致。224 个第一轮符号和 10 个 ObjC 类全部导出，34+3 个描述符与 201 项弱导入保持为空。无陷阱桩或模拟器自测入口，异步上下文实需 144 字节，预留 512 字节。

026_glyph 在实际应用内的测试窗口中运行 tabrows，4/4。用 iOS 16 的 UIViewRepresentable 同时遵循 CCTabContent，构造可经 ForEach._identifiedView 转换的行。页面 34 切换到 55，重排后保留页面 55，索引从 2 变到 0，最后选中第 2 项的 34，每次均检查实际标签、绑定值和 UITabBar。未运行使用第三方一致性描述符的 iOS 18 跨模块调用。二参数 builder 的 MainActor.assumeIsolated 要求调用者位于主执行器。CGF 的重定向清单未列该 builder，本轮三参数与动态分派路径均在主执行器内。

## 030_all 的实际应用回归

tabs 6/6、tabrows 4/4、targets 2/2、async 8/8、backfill 7/7、abi 7/7、modifiers 5/5、toolbar 2/2、witness 3/3。两个兄弟任务报告的取消延迟均为 1 ms。低层窗口耗时 7 ms，分阶段列表于 46 ms 赋值，首次寻找列表为 781 ms。其他五个界面测试的窗口挂载耗时为 8 至 29 ms。

scroll 为 13/14。视口由 844 缩短至 680，底边距由 34 变为 0，贴底位置从 2426 正确移动到 2556，恢复后回到 2426。唯一失败的是追加 36 点内容边距后，系统底边距仍为 34。直接写入和异步写入都未保持，随后改为使用 SwiftUI 16 的 safeAreaInset 传递内容区域，保持四边修饰器身份稳定。单独指定指示器时才改 UIKit 指示器属性。系统对内容区的指示器联动和混合边距尚待确认。

## 线程与异步上下文复审

030_all 之后新增 async 的 body 与 parent 两项，之前的快照应报告 8 项。前者在主体抛错时检查子任务是否被取消且原错误仍向上传递，后者等子任务已开始等待再取消父任务，检查两层均已退出。时延取整数毫秒，报告的 0 表示不足一毫秒。任务组消费者在组内只负责读取结果、传播首错和取消，提交仍在原主体任务。取消仅能请求其他任务退出，不会中断不协作的任务或让任意阻塞主体自动返回。

上下文容量通过已链接镜像中两个 Tu 符号偏移 4 的 UInt32 独立读取，512 是调用方分配的异步上下文容量，不是全部子调用的栈与临时内存上限。tools/async_sdk_probe.py 针对 iOS 18 生成原生泛型 SDK 调用，以 iOS 16 编译独立实现，输出 LLVM IR、arm64 传参与代理容量。独立编译的优化可能不同于完整模块，应以最终镜像容量为准。脚本不链接、不运行任何新增库。

032_compile 实际生成 TjTu 调用，先从该符号偏移 4 取分配长度。调用点把错误缓冲区、Self 元数据、迭代器见证传入 x3、x4、x5。实现接收顺序为 Self 元数据、见证、错误缓冲区。runtime2.s 以 x9 暂存 x3，再将 x4、x5、x9 分别写入 x3、x4、x5。结果地址 x0、执行器参数 x1/x2、swiftself 和异步上下文不变。独立实现 144 字节，代理 512 字节，与 028_build 的库一致。此项只证明当前 SDK 编译代码的传参和容量。

Scroll 的几何与阶段回调改为在 updateUIView 中更新引用，避免从渲染线程执行的 body 改写 UIKit 队列已持有的数据。目标准入规则和回调以不可变环境值在图中传递，可见集合与列表顺序合并在主队列。UIKit 自身的 KVO 与手势通知依赖调用方遵守主线程要求。

034_daily 的独立宿主确认新版 async 10/10，两个兄弟任务取消延迟均报告 2 ms。body 和 parent 都观测到子任务取消，前者向调用者保留原错误。targets 2/2、tabrows 4/4、daily 16/16，键盘、内容增长、切换会话后恢复三处底部偏差均小于 0.001 点。scroll 为 13/14，使用的是引入 safeAreaInset 前的快照。该次从窗口创建到宿主赋值约 187 ms，高于预期的单步 50 ms，冷启动首个 SwiftUI 窗口的系统开销仍有波动。

034 的编译器继续提示四个 ShapeStyle 实现所推断的 Resolved 为 Never，其一致性要求来自 iOS 17。Swift 5 模式下可编译，不能据此推断 Swift 6 严格模式可用。iOS 16 的协议缺少此要求，预留的关联描述符保持为空。当前路径使用 _apply 或 Symbols17.swift 里的颜色降级逻辑，未加入对新版槽位的调用。

036_border 的 scroll 首次 14/14。原生 safeAreaInset 让底边距从 34 变为 70，贴底目标从 2426 变为 2462。手动回看 2032，追加消息后仍在原处。两次跳转 ID 15 都到达 673，两次底边命令都到达 2606。可见性及末次几何值均符合预期。该次独立宿主在后续 border 渲染时崩溃，只有已完成的 scroll 能单独验收。

041_all 在应用内的 tabrows 4、targets 2、tabs 6、async 10、backfill 7、abi 7、modifiers 5、toolbar 2、witness 3 项均通过。scroll 13/14，首次边缘命令检查时仍在 ID 15 的偏移 673，内容高 3344。第二次边缘命令检查时内容高 3380，偏移达到 2606。两次命令之间缺少时序记录，尚不能确定是调度延迟还是布局丢失。改为每步操作返回后再等待 0.32 秒，记录每个检查和该测试列表实际偏移、内容尺寸的 KVO 时间。未放宽偏移判据或增加重试。

042_fixture 的旧版 scroll 在 8670 ms 才完成 UIWindow 初始化，9191 ms 完成空宿主，9333 ms 可见，9743 ms 超时结束。未进入内容赋值，无法检验任何滚动行为。改动后把宿主开销与内容预算分开，保留总耗时跟踪。即使内容在 7.7 秒内通过，宿主开销仍可能让整个测试超过 8 秒，或使后续测试交叠。该项限制不能据内容通过抹去。

050_conform 独立宿主 scroll 14/14，daily 16/16。1074 ms 开始赋内容，1850 ms 找到列表，再过 4366 ms 到达最后一步。首次边缘请求后 21 ms 内容高 3344，28 ms 偏移变为 2570，30 ms 高度修正为 3380，35 ms 偏移到达 2606。第二次请求对应高度和偏移为 3232、2458、3380、2606，末次 geometry 偏移 2606，共 17 次回调。041 的 3344 与偏移 673 能对应首次高度变化但偏移未写入的短暂状态，缺少当时时序，无法断言该解释是唯一原因。

049_integrated 在原应用进程测试窗口内完成 tabrows、targets、tabs、async、backfill、abi、scroll、modifiers、toolbar、witness 共 60/60，另有 daily 16/16。首次边缘命令后 3 ms 高度 3344，6 ms 偏移 2570，13 ms 到达 2606。第二次 10 ms 到达同一终点。两个异步取消均记录 0 ms，表示毫秒截断后不足 1 ms。该次使用切换按钮一致性之前的常规构建。

## 013_survey 关联类型失败

013_survey 的 survey.tsv、survey_stderr.txt 与 survey_status.txt 只覆盖部分扫描。以下位置为模拟器进程中的独立查询，不能直接认作欢迎页或日常聊天触发的崩溃。

| 查询 | 观测 | 归因及限制 |
| --- | --- | --- |
| S3/MAIN/962 | DotCallDestination 对 _IntentValue 的 Specification，cd +0x7b8d8，swift_getAssociatedTypeWitness 中止 | TypeDecoder.h:1312 报 Node kind 205。相同实体在 S4 也有参数包解析失败。 |
| S4/MAIN/322 | rec +0x7c4d8，mn +0x8cafa，长度 23，解析返回 NULL | 已解析的名称指向 G16Specification，参数含 DotCallDestination、DotCallPersonResolver 和 QPG 后缀。G_Resolver.swift 确实使用 each R。系统解码器对参数包的限制是首要嫌疑。 |
| S3/ChatGPT/3713 | LabeledSeriesChartView 的 SwiftUI.View.Body，cd +0x967e240 | 查询关联类型时出现相同的 Node kind 205，尚未进入绘图。原始名称含二进制符号引用，stderr 未保留全名。 |
| S3/ChatGPT/3715 | ScatterChartView 的 SwiftUI.View.Body，cd +0x967e2e0 | 同样在关联类型解码时中止。BuilderTuple 的参数包值得检查，仍缺少从两条 Body 到该具体类型的直接证据。 |

另有两条 DotCallDestination 相关的 NULLPROTO，指向弱导入的 UnionValue、UnionValueCasesProviding。它们不足以解释上述三次相同的解码中止。另行记录的 43 次 SIGSEGV 主要发生在调查程序构造关联一致性主体时，应在修正查询上下文后重新计数。

019_device 的 libGPTCompat16.dylib 经 nlist 核对，BuilderTuple 的类型描述符与 AxisContent、ChartContent、AxisMark 三个一致性描述符均与 CCChartTuple 的对应地址相等，Specification 的类型与一致性描述符也分别等于 G16Specification 的地址。该库自行定义 swift_allocateMetadataPack、swift_allocateWitnessTablePack。因而现有证据指向运行时解码阶段，增补同名导出无法修复该类问题。013 未证明任何一条失败可以安全忽略。

尚不能安全提供通用替代。CCChartTuple 是 frozen 类型，调用方可直接构造包含全部元素的元组。把它替换成空对象或改写 Body 为 EmptyView 会失去值布局、释放操作与见证的一致性。对单解析器 Specification 也必须验证外层泛型上下文、Output、实际解析器、迭代和一致性约束，仅靠名称字符串裁剪不足以证明 ABI 成立。保留现有实现和 37 个空描述符，等待覆盖更多具体实例及关联类型的调查结果。

## 021_survey 复测

调查程序改用真实 Array 类型上下文后，完成 12618 个关联类型和 7883 个关联一致性查询。记录停在单元 7/41 的第 60180 项，共有 11 行异常。之前集中发生的跨协议主体解析错误在已覆盖范围内不再出现。MAIN 的两项弱协议、两项 IntentModes、Specification 的两项异常和原有两条图表记录仍在。此外增加三行。

| S3/ChatGPT 查询 | 类型及描述符 | 直接证据 |
| --- | --- | --- |
| 12177 | HistoryVerticalToolbarTopActions，+0x9772998 | SwiftUI.View.Body，ResolveAsSymbolicReference +60，错误地址 0 |
| 32010 | CloudBrowserTrackpad，+0x999dfc0 | 同上 |
| 60179 | StockWidgetChart，+0x9bcf9b8 | SwiftUI.View.Body，TypeDecoder.h:1312，Node kind 205 |

前两项均通过元数据和协议一致性查询，在 Swift 运行时的关联类型慢路径中解码符号引用时崩溃。空的弱导入是候选原因，仅凭页面名称不能归因于特定工具栏实现。第三项的症状与前两种图表相同。tools/assoc_context.py 仅读取原始框架内五个指定 View.Body 的反射记录，统计参数包标记并列出公开导入清单命中项。静态 weak 标志需结合动态槽值判断，不能单独视为 NULL。用 019_device 库按相同布局核对，198 组记录共 316 项，恰到关联类型段末尾。具体应用记录以 CI 输出为准。

## 027_universe 的关联类型证据

027 完成全部 51 个单元。以下结论同时对照 assoc_context.txt 中未修改框架的反射记录和 survey.tsv 中运行时实际使用的见证类型。调查强制解析了界面可能不会调用的代码，工作流完成不代表这些异常已经消失。

| S3/ChatGPT | 静态名称与引用 | 动态结果 |
| --- | --- | --- |
| 3713 | +0xa479e62，距名称开头 0xda 为强引用 BuilderTuple，1 个 QP | 同一名称，使用 CCChartTuple，Node kind 205 |
| 3715 | +0xa47a0e4，0xd4 为同一引用，1 个 QP | 同上 |
| 60179 | +0xad1fc14，0x84 为同一引用，2 个 QP | 同上 |
| 12177 | +0xa692e98，0x6 为 View.buttonSizing 的弱导入不透明返回类型 | 同一名称，符号为空，另有 2 项相关 S4 NULLREF |
| 32010 | +0xab0abe2，0x9f 为 ConcentricRectangle 的弱类型引用 | 同一名称，符号为空，另有 15 项相关 S4 NULLREF |

MAIN/962 的 Specification 同样指向 +0x8cafa，与 S4/MAIN/322 完全相同。另有 41 个 S4 NULLRESULT 的显示名称包含 CCChartTuple。名称与参数包的直接关系现在已经确认。现有 iOS 16 运行时解码限制仍在，未改变任何参数包存储或解析器。OpenAIXPlat/36 的 GlassPillRow 另有两个弱依赖 GlassEffectContainer 与 glassEffect。未在 000_fetch_gptci4 的欢迎页视图树中发现上述历史工具栏、云浏览器、GlassPillRow 或 FloatingButtonStyle。没有依据确认登录态中的版本分支，不能宣称这些路径不可达。弱引用仍为空。

### ButtonBorderShape

S3/ChatGPT/109809 查询 FloatingButtonStyle.Body 报不满足 Shape 约束。14 项含 ButtonBorderShape 的 S4 NULLRESULT 中，最小实例 114891 和 114892 分别为 _ShapeView<ButtonBorderShape, Material> 与 _ShapeView<ButtonBorderShape, Color>。原实现直接导出 Mc 并填充 WP，未加入系统一致性目录。故即使程序按导入地址调用表可行，按 Shape 约束查表的运行时仍可能失败。另有 4 个含 FloatingButtonStyle 的上层名称独立依赖 Glass 或 _TaskValueModifier2，修复 Shape 不能消除后者。

早期试验仅在模拟器显式开启 CC_BORDER_REGISTER=1 时执行。先完成原有布局比较和槽位填充，再核对静态描述符的协议、类型、见证地址与非空槽。发现已有系统一致性时保留原状。只有上述条件和相对地址宽度均满足，才请求注册这一条静态记录，并要求再次查询返回同一张 WP。border 通过动态 Shape 转换、路径边界与中心点、单独测试窗口的红色中心像素验证。注册会影响当前进程对该类型的一致性查询，不能证明其他继承协议的所有用途都正确。设备版本从未开启此手工注册方案。

035_types 的 S3/109809 中止与 14 项 S4 ButtonBorderShape NULLRESULT 全部消失。ChatGPT 的 S4 NULLRESULT 从 71 降至 57。全体从 104 降至 92，因为本库新增两个仅 1 和 6 字节的短匹配。还有 6 项相关 S4 NULLREF 和 1 项 S3 SIGSEGV，均由独立弱导入引起。

036_border 第一版只注册 Shape，查找、动态转换和 80×44 路径均通过。将 _ShapeView 挂入窗口后进程因信号 11 退出。GPTCompat16.log 报告错误地址为 0，pc 位于 libswiftCore+0x2e3258，lr 为 +0x2e9c84，与 027 记录的关联类型慢路径相符。调查通过不保证真正渲染安全。后续实验由 CC_BORDER_TEST 条件编译真实 ButtonBorderShape 的 Animatable 一致性，改用编译器生成的 EmptyAnimatableData 关联类型及继承槽，增加 animation 检查。该编译条件限定为显式指定边框实验的模拟器构建。

042_fixture 使用编译器生成的 ButtonBorderShape: Animatable，动态继承表的槽 1 为原类型的 Animatable，槽 2 仍是渲染代理的 View。5/5 通过，EmptyAnimatableData、路径和真实渲染的红色中心像素均得到验证。成功仅限该组合，单独将原值转换为 View 和作为 SwiftUI.View 泛型参数的场景仍待核查。

048_compile 从本地 SDK 和独立小样例核对要求。Shape 继承 Sendable、Animatable、View，省略 iOS 17 新增的 layoutDirectionBehavior 后有 path、role、sizeThatFits 三个非隔离方法。View 和 body 标注 MainActor 与 preconcurrency，三个静态图入口为 nonisolated。图参数和返回类型未冻结。Path 冻结，arm64 路径函数仍间接返回并用四个 double 接受矩形。ProposedViewSize 冻结，按 width、height 两个可选 CGFloat 声明。

后续 CC_BORDER_TEST 试验由编译器生成原类型的三个协议一致性。构建时跳过手工汇编描述符，链接时依据既有别名规则匹配描述符。Path 只在真实 SDK 模块构造，View 采用 Shape 的默认实现与 _ShapeView<Self, ForegroundStyle> 关联类型。此路径不再注册自制协议记录，也不复制代理方法槽。lookup 要求运行时查询和应用导入的 Mc 位于本库且同址，同时核对两项继承协议和三个方法槽。另测动态 View、真实 body、默认 ShapeRole.fill、80×44 尺寸、泛型 Shape 红色及直接 View 绿色两种中心像素。普通构建的原有路径保持不动。

052_verify 的独立模拟器编译将 SDK 的真实 Shape 小样例与最小声明生成的 arm64 LLVM IR 做逐项核对。3 个旧版 Shape 方法、4 个 View 入口、4 个 Animatable 入口及路径桥共 12/12 的参数类型序列、swiftself、sret 和返回传递一致。sizeThatFits 对应双 double 返回和 i64、i8、i64、i8 参数。该核对不判断返回缓冲区实际内容或图执行语义。046_checks、048_compile、052_verify 的常规构建按大小写比较全部 1436 项，均为直接导出 81、别名 1112、运行时填充 5、保留为空 238，别名两端和填表来源均未变。052 的试验代码只参与 IR 核对。

050_conform 的完整试验分支通过 border 10/10 与 witness 3/3，五张生成表共 20 槽、原类型 Shape 一张 5 槽、72 项公开 WP 共 379 槽均无无效项。原先 1112 条别名无变更，唯一新增的别名将 _$s7SwiftUI17ButtonBorderShapeVAA0E0AAMc 指向 _$s7SwiftUI17ButtonBorderShapeVAA0E015GPTCompat16ConfMc。故 1436 项为直接导出 80、别名 1113、填表 5、空值 238。051_resolve 的 S3 共 13 条失败，未再出现 109809。相关 S4 中 14 条 NULLRESULT 全部消失，仍有 6 条独立 NULLREF。

据此移除手工注册、见证槽复制、代理类型与试验开关，汇编文件仅留迁移说明。当前模拟器用 CC_SELFTEST=scroll,witness,abi,border 即可。body 还改用仅要求 View 的泛型入口，避免直接调用 Shape 的扩展实现。编译过程在两平台检查 12 项入口，形态不合退出 1，缺失或无法核对退出 2。

编译器生成的外来类型一致性在载入映像时生效。运行中用版本分支跳过函数不能撤销 Swift 的一致性注册。此改动仅适用于目标明确为 iOS 16 的兼容库。不得把同一补丁用在已经提供这类一致性的高版本系统。应复核目标平台的 SDK 声明、入口 ABI、实际导入与动态查表的描述符一致性、图渲染及保留空值。若签名或表不合，应停止交付该构建。旧代理路径无法充分支持动态类型解析，不能据其基础查表曾通过而推定可安全恢复。

054_device 完成设备库编译、签名比较 12/12 和链接，随后离线单测因仍期待 17 项 G_* 手写导出失败。实际为 16 项，第 17 项已转入编译器别名。现同时检查离线示例和实际构建的 aliases.txt，要求配对唯一、两个符号均公开且没有再生成同名见证表。054 的库按 Mach-O 符号表复核确认新旧两个 Mc 名共用一个地址，72 项公开 WP，224+10 项均有导出，34+3 和 201 项仍为空，陷阱 0。未见测试入口、手工注册 API、旧见证缓存和代理类型。该结果只验证设备库静态产物。

057_device 修正单测后通过。两平台通用的签名检查在设备目标为 12/12，两个 Mc 同址，别名及全部保留空项与 054 相同，未见残留注册、测试或旧代理名称。异步原生 SDK 的 TjTu 引用仍可见，兼容实现上下文要求为 144 字节，跳板预留 512 字节。未生成 IPA，未在设备运行。

### 异步相关名称的只读跟踪

027 的 104 个 S4 NULLRESULT 分布为 MAIN 1、ChatGPT 71、LinkKit 32。ChatGPT 内有 49 项名称含 Chart，14 项含 ButtonBorderShape，剩余 8 项包括 3 个 Objective-C 协议引用、2 个短字节串、1 个视图后缀和以下 2 个相邻记录。

| 查询 | 类型记录 | 名称及长度 | 结果 |
| --- | --- | --- | --- |
| S4/ChatGPT/115627 | +0x9fb0618 | +0xaf05862，25 | AsyncAlgorithms.Disconnected 泛型参数含从 Result<Void, Error> 到 Void 的回调，类型查找返回空 |
| S4/ChatGPT/115628 | +0x9fb0620 | +0xaf05882，31 | 相同前缀再结合协议存在类型组成元组，类型查找返回空 |
| S5/ChatGPT/41243 | Queue.AsyncSerialQueue.QueueTask 描述符 +0xb51795c | operation 字段，yyYaKYAc | 3 个字段仅此项未能解析 |

前两项是调查器在只读常量区匹配的 V2 记录，长度为正，名称位于类型引用区，符号长度与记录一致。这两处名称有共同结构，不能按长度直接排除。035_types、051_resolve 和 056_survey 都再次出现全部三项，未记录缺失导入或信号。调查没有调用回调，不能证明提交或取消路径必然触发。S5 只尝试按类型上下文解析字段名称。QueueTask 的非泛型类型查询没有被列为失败，不能由此推断操作闭包本身不可执行。

runtime2.s 已将强导入 swift_getExtendedFunctionTypeMetadata 降级到旧版接口，省略额外类型标记。该路径与 S5 直接从编码字符串取类型的入口不同，后者不会自动受益。未通过删减闭包标记或代换另一种元数据来掩盖空结果。自测 async 验证的任务组和迭代器不直接构造这两种业务类型，实际使用风险仍需调用点或相应操作的运行证据。

## 联合回归复现

通过 `sim.yml` 复现时，为每轮选择不同的 tag，关闭自动点按，设置 `taps=none`。以下各行是单独一次运行的 extra。第一行是 068_combined 的应用内组件测试，wait 为 260、dump_at 为 251。第二行是 070_hostgate 与 074_hostmain 的独立宿主，wait 为 100、dump_at 为 91。宿主不需要原应用资源。

```text
CC_SELFTEST=lazy,lazyread,obs,obsnav,obssheet,tabrows,targets,tabs,async,backfill,abi,scroll,objc,modifiers,toolbar,witness,objclife,composer,daily,border CC_SAFETY_TEST=1 CC_QUICK=1
CC_TEST_HOST=1 CC_SELFTEST=rotation,webstore,objclife CC_SAFETY_TEST=1 CC_OBJC_INV=1 CC_OBJC_INV_AT=5 CC_OBSTEST=1s CC_OBS_AFTER=38
```

应用内 20 组用例预期 226 项，另加安全检查 24 项。独立宿主的轮转、存储、生命周期与安全检查预期分别为 1、8、8 和 24 项，另查 Objective-C 清单、状态刷新和完整流式输出。两轮的结果文件是 `checks.txt` 和 `fixture_checks.txt`。用例数须与指定测试清单对照。通用脚本核实每组报告的通过数与逐条记录一致、成功完成且没有失败，不在脚本中重复硬编码每个组件的预期项数。

069_checks 的单元测试覆盖逐条记录缺失、计数不符、显式失败、重复和格式不全的完成标记、旧日志中的未审阅消息、场景启动不全及进程退出。自该次起，独立宿主也使用 `tools/sim_report.py`，按自己的场景和进程名称检查。此前轮次仍须回看逐项结果。

068_combined 中 20 组用例加安全检查共 250/250 项通过，原始记录与预期分组数量、完成标志一致。滚动测得初始偏移和底部均为 2,142 pt。输入框与离线会话的最后一步分别在 5,818 ms 和 4,119 ms。见证表复核的三组槽位数为 20、5、379，无无效项。与 055、058 分轮结果有重复，不能把这些次数相加计算覆盖率。
