# 登录后聊天路径独立审计

审计基线为 0559091。证据来自源码、原始导入表、16.5 tbd 和 Xcode 16.4 接口，没有运行设备。按对日常使用的影响及触发机会排序。下文的现象是静态预测。对负责人维护的文件只列修法。

以下分支数取自原始 ChatGPT.framework 的 __text，按直接 B/BL 到导入桩计数。统计覆盖整个镜像，只用来衡量影响面，不能证明某个页面必然触发。

## 1　流式文本可能停止刷新，输入焦点和列表锚点可能一起丢失

- vendor/Observation/ObservationRegistrar.swift:322–325、349–352 传递 context.id 与 keyPath.hashValue。obs_support.c:84–109、164–181 把当前属性为空且栈上出现 AttributeGraph 的读取记为 ROOT。138–161 的限流只看属性哈希，3 秒内第 3 次永久禁用，此后所有实例共用这一结果。211–246 在刷新前移除订阅。普通 AG 弱引用和 lazy token 走独立分支，风险限于只有 ROOT 依赖的视图。CGF 有 1,585 处 Bindable.wrappedValue.getter、344 处动态成员绑定和 795 处新版 onChange 直接分支。
- shim/SwiftUIScene.swift:57–59、82–91 对所有 live 的窗口递增 rebuild，.id 改变整个子树身份。快速更新前几次可能反复重建、重启 task、丢失输入法组合状态，此后被禁用的字段反而不动。
- 修法是区分 (context, keyPath, host)，将无归属读绑定到最近的局部可观察宿主，按帧合并 objectWillChange，保留视图 identity。只在连续重入时短暂退避，退出后重订阅。验证时让两个会话同一字段分别以 10 Hz 更新，记录订阅类别、代数、显示的最后片段、焦点和滚动位置。

## 2　新消息和键盘改变布局时可能不再贴底

- shim/Scroll.swift:57–67、368–397 的 serial 是值内计数，重新构造位置可复用序号，apply 用序号去重。330 的 updateUIView 为空，415–466 的默认锚点和边距配置可能继续用首次闭包。489 的目标可见性回调不发事件，另一个 View.onScrollVisibilityChange 在 shim/SwiftUIView.swift 也直接返回 self。两者分别有 4、14 处直接分支，另有 68 处 contentMargins、42 处 onScrollGeometryChange、38 处 defaultScrollAnchor 和 26 处 scrollPosition。shim/SwiftUIView.swift:98 的 scrollTargetLayout 直接传回原视图。
- 在原地复用 probe 时更新配置，拆下旧回调，分开记录外部命令和用户拖动回写，比较目标及命令代数。布局后只在更新前已贴底且没有拖动时追随内容。测长答复、手动回看、收起键盘、同位置重试和切换对话。

## 3　列表复用后可能带入前一条消息的状态

- shim/SwiftUIObs.swift:114–165 以截掉 seed 的属性 ID 和可变 self 地址查全局强引用字典，未见淘汰。attr 为 0 时只剩临时地址。复用地址可命中另一实例的同类型 box，反过来地址变化也会重复初始化。旧 owner 失效时写入不能触发新视图。CGF 有 234 处 LazyState 初始化、1,789 处 getter、1,113 处 setter、539 处 projectedValue 直接分支。
- 保持 storage、location 两个存储字段不变，用动态属性生命周期管理 box。用完整弱属性及稳定字段位置做键，属性失效就清理，对没有属性的读写另设宿主。测连续滚动后返回、同类型消息行以及设置页反复进出时 box 数量。

## 4　后台写入的最后一次变更可能漏报

- obs_support.c:174–184、234–246 的 nentries 写在锁内，_cc_obs_has_any 在锁外读普通 long。ObservationRegistrar.swift:350 遇零跳过整次通知。并发下缺少同步，统计变量也有跨线程写。失效链表只在对应键突变时清除，已消失的行可能长期滞留。
- 去掉未加锁的快速判断，直接在 reg_lock 内摘链，主线程按帧批量失效。定期淘汰无效弱属性，随 registrar 销毁清理 context。将计数器改为原子或仅主线程写。测后台结束流、切后台再前台和快速删除会话。

## 5　异步序列和取消路径的 ABI 边界

- shim/mangled.c:177、184 只在关联描述符为 NULL 时给旧协议补 any Error。shim/runtime2.s 的 next(isolation:) 调度和 shim/AsyncIter.swift 的强制转换依赖这个约定。若给 Swift 16 系统协议新增独立的 Tl/Tn/Tq 地址，运行时可能按错误的相对槽位读取见证。不能仅为了降低 missing_data 数量填非空指针。
- shim/Concurrency6.swift:101–112 把 discarding group 转成普通单指针 throwing group，等 body 返回才 drain。若子任务先失败且 body 在等待取消，取消传播可能过晚。74、86 的 as! 也依赖 Failure 与实际错误一致。保留 NULL 特判。report_CGF.txt 已重定向 swift_getAssociatedTypeWitness 和 swift_getAssociatedConformanceWitness，分别有 1,339 和 721 处直接分支，含普通协议，不能全部归因于 Failure。清单中只有 Failure 两个描述符有直接 GOT 读取，其余预留的 35 项没有相邻取址命中。用明确的第一错误通知和兄弟任务取消来实现丢弃组，测首个子任务失败、无限流中止、发送后点停止。未测寄存器约定及 0x200 异步上下文容量。

## 6　设置页外观切换和工具栏缺项

- shim/UIKitTraits.swift:252–272 注册时直接返回占位 token，未保存或调用 handler。CGF 在 UIView 和 UIViewController 上分别有 26 和 13 处注册调用。即使 traitOverrides 的 style 能传至 overrideUserInterfaceStyle，依赖新回调的颜色、文字大小、横竖屏布局仍可能不更新。保留弱宿主、关心的 trait 集合、handler 和上次 collection，使用现有 16.x 变化通知比较新旧值并清理 token。
- shim/Misc17.swift:463–468 的 LimitedAvailabilityToolbarContent 只存一个空对象，body 始终是 EmptyView。SwiftUI:6644–6650 的 storage 是实际内容盒。即使两个引用都是一个字宽，擦除时仍丢掉按钮。CGF 有 28 处 erasing 调用，不能由此断言可用性分支都能进入。用类型擦除盒保留可呈现的 ToolbarItem 和动作，核对设置页、附件预览的完成及返回按钮。
- shim/Containers17.swift:11–41 的 trait 以 Value 类型分桶，每次从空字典写一次，多项同类型键可能覆盖，tag 和 hasTag 也始终为 nil/false。应在继承字典中按键身份合并，验收两个 Bool 键及同类型多标签选择。

## 7　环境对象或依赖的图宿主不匹配时直接退出

- shim/SwiftUIObs.swift:57–65、83–87 用精确静态类型查字典，非可选缺项会 fatalError。shim/SwiftUIScene.swift:44–76 用字符串前缀和内容名筛宿主，再把首地址解释为 AnyView。若设置页另开 UIHostingController 或根内容类型改变，注入可能中断。169–178 对 UIColor、UIImage 的可失败初始化也强制解包。
- 逐个 presentation 边界传递同一个环境 store，按宿主身份安装，优先使用显式类型投影。资源缺失时使用系统颜色和空图，按资源名做一次性诊断。没有证据表明某个指定资源必定缺失。

## 8　见证表导出成功仍可能没有有效槽

- shim/WitnessFill.c:10、24–39 声明弱表只有一个元素，循环依赖链接期更大的强表。跳过 generic、非直接描述符或查无一致性时没有诊断，超过 63 个要求直接截断。某些运行时表还依赖表前私有数据，简单复制正偏移不保证可重定位。
- 把弱存储拆到另一翻译单元，遍历处只声明 extern 数组。为每项核查元数据、协议、要求数、首指针与实际被调用的槽，在 CI 报告无法填充的名字。特别验证导出表的第二项以后和跨模块的 Charts。已有导出名只证明存在地址。

## 9　接口布局和外观抽查

- 未发现以下 frozen 克隆的存储顺序偏差。shim/Tabs18.swift:45 的 TupleView 与 SwiftUI:8960–8965 一致，242 的 renderer、314 的 base/Int、320 的 lhs/rhs/Bool 分别对应 SwiftUICore:11256、5951、10502。SwiftUI:8814–8819 的 TabContent 有 Body.TabValue 同型要求，克隆去掉了它，需在跨模块 Tab 的 ForEach 上核对关联类型。Tabs18.swift:54 存在不可求值的 Never body，调用方必须只访问 _identifiedView。
- 另外核对了 Scroll.swift:30、571 和 Animation17.swift:242 的枚举顺序，与 SwiftUICore:590、14121 及 SwiftUI:5231 一致。ShapeViews.swift:8、22 的 view 和 shape/view 对应 SwiftUICore:15786、15828 一带。Containers17.swift:31 的 keyPath/value 及 Misc17.swift:472 的 value/transform 顺序与 SwiftUICore:10948、15505 一致。后者遗漏 _GraphInputsModifier，且 479 的实现没有比较 Value，会把 transform 应用到无关事务。建议只在值变化时变换事务，测输入时列表动画是否被重置。
- 即使布局正确，Tabs18.swift:245 的文字渲染器透传，317 忽略层级，设置页或聊天的强调层次可能消失。用截图比较富文本强调、禁用态和渲染器输出，按 iOS 16 文本样式降级。
- shim/ObjC17.m:84–93 的文本输入选项 setter 不保存，滚动动画状态恒假。96、196 的 tabs 始终为空且 initWithTabs: 忽略参数，若设置页使用这条 UIKit 路径会丢控制器。建议维护者在旧控制器上保留选项及映射，分别核对 UIKit 与 SwiftUI 路径。未修改 ObjC 类、选择器、符号渲染或模拟器。

## 10　视觉效果反馈循环及显式终止路径

- shim/Scroll.swift:609–625 在应用效果的内容背景上测全局 frame，把 GeometryProxy 回写到 State。若位移依赖变换后的 frame，下一轮测量可能继续移动。CGF 至少有 14 处 VisualEffect.offset(x:y:) 直接分支。使用稳定的外层未变换参考框，对齐像素并去重。527–529 的 _makeVisualEffect 仍显式 fatalError，现有自定义 modifier 绕过了它，未确认系统或其他调用者会直接进入。改为转交 body 并用真实图输入，避免额外陷阱。

## 尚未检查

没有登录会话、真实键盘、设备日志、Xcode 编译产物或运行期 VWT。无法确认具体页面的分支命中、ARC、私有 AttributeGraph 签名和真实系统小版本差异。检查范围是上面的高频路径及代表性结构，未穷举每个 frozen 类型和每条协议要求。
