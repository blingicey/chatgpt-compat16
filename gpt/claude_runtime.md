# Claude 1.261223.19 的 Swift 运行时边界

地址均为相对各自 Mach-O 的 __TEXT 偏移，默认指 MAIN。标为“二进制实证”的条目来自原始导入、chained fixups、arm64 指令、Swift 描述符或明确注明的补丁后产物。标为“推断”的条目给出兼容策略和仍需核实的风险。静态引用次数不代表真实执行次数。

## 未登录启动所需的六项参数包

- **CI 实证**　启动时已经用到 ChatFeatures。51917795420 在 Optional 元数据构造失败，51920119231 在参数包完整性检查失败，51921853923 在 AppWiring 关联类型解析中止。51924047146 报告 AppWiring root=1 feature=1 并显示未登录错误页。JOB B 当时只处理六项参数包和 AppWiring 的两个关联类型，具体布局与后续欢迎页验证见[交接](../HANDOFF_claude.md)。

### 其他泛型路径的静态风险

- **二进制实证**　按 Swift symbolic reference 宽度跳过相对地址后，MAIN 的 __swift5_typeref 有 16 个名称含 Qp，GMAPS、BRIDGE、LINK 各 0 个。MAIN 的例子包括 +0x3e26cf0 的 xxQp_t、+0x3e26d68 的 xxQp_QP 和 +0x3e2d642 的 xSgxQp_t。__swift5_fieldmd +0x44aabfc 将第一个名称用于 ClaudeTranscriptUI.ChatFeatures.features。+0x4487608 对应 ClaudeTranscriptUI.ExactlyOne。+0x3e4f09c 还涉及 SQLiteData.QueryCursor。
- **二进制实证**　ChatFeatures 对 ChatFeature 的一致性描述符在 +0x39b4760，见证模板位于 +0x4c98620。以下各槽原始地址的最低位为 1，扣除标记后均指向带 Qp 的名称。

| 见证槽 | 名称地址 | 关联类型中可见的结构 |
| --- | --- | --- |
| +0x4c98650 | +0x3e90e22 | ChatFeatures.Item |
| +0x4c98658 | +0x3e4e2d8 | TupleView，ItemView 可选项的参数包 |
| +0x4c98660 | +0x3e9f8a6 | ExactlyOne，Action 参数包 |
| +0x4c98668 | +0x3ea293a | ExactlyOne，Destination 参数包 |
| +0x4c98670 | +0x3e51e7c | TupleView，DestinationView 可选项的参数包 |

- **二进制实证**　同一模板 +0x4c98638、+0x4c98640 分别经 +0x3ec7f70、+0x3ec7f78 的相对引用到 +0x57829c、+0x578270。两处取 +0x42e8550、+0x42e84e0 的 opaque 描述符，跳到 +0x693ba8，在 +0x693c1c 调 swift_getOpaqueTypeConformance2。描述符 +0x42e85b8 和 +0x42e8548 的字段指向上述两个 TupleView 名称。
### JOB E 在 16.2 和 16.4 的处理

**普通聊天**　ChatsDestinationView +0x3fb5048 经 ChatView +0x3fb2130 到 ChatViewContent +0x3faf8f8。Body 见证 +0x3faf918 引用 +0x3e66934，里面有 ChatMessages、ChatOverlays 和可选的 ItemView。+0x5854e4 的 getter 接收原始状态，转到 +0x5a67e0。+0x5a6964 在尚未选择卡片内容时请求第 7 槽，+0x5a6974 构造 Optional。+0x4c567d0 的 Cards 见证转发至 ChatFeatures。由此不能用“未选择某项功能”排除旧 Swift 对 Qp 的解析。

- 先从六个原始类型和 ChatFeature 见证取各自的五种关联类型。+0x6235cc 先取各项的视图，再调用 Optional、元组和 TupleView 访问器。兼容层按同样的顺序取得两个真实 TupleView 及其 View 一致性。Item 使用 +0x425ef50。两个 ExactlyOne 分别接收各元素的 Action 和 Destination。后者使用原始 +0x4233dfc。Hashable 及 Equatable 使用原始 +0x3f83510 和 +0x3f3ce28，条件参数由各 Destination 的 Hashable 见证组成。
- 五种类型和三个一致性只写入该参数组合的实例化表。原表、Cards 的转发与其他参数组合分离。对 +0x42e84e0 和 +0x42e8550 的 *2 入口单独分派，其他调用仍交回旧 Swift。原始 Root 的两个 AppWiring 见证继续使用同一 Cards 类型。静态地址和表头须匹配该版本，不能直接移植到更新的应用。
- 旧 Swift 按指针缓存泛型。类型包、见证包和键数组分别按长度、逐项指针内容驻留，去掉输入指针的最低位标志。旧版本会把参数包长度当作类型、把 flags 当作额外参数个数。对应值类型保留实际键数，跳过长度的类型完整性遍历。两条条件一致性记录去掉插入的 8 字节形状后重新定位 1 和 4 个 resilient witnesses。
- 旧版 swift_checkMetadataState 会重新从已分配的元数据读取键。缓存键和实例中的长度都保留原始值。零项 ChatFeatures、Item 和 ExactlyOne 用 +0x7300、+0x7380 和 +0x7400 的独立描述符。六项 Action 以完整的已驻留元素向量识别，使用 +0x7480。仅为这些组合重新定位原有描述符，保留应用的实例化、完成函数及字段偏移。这样可避免旧缓存比较不同长度时解引用 0 或 6，也不依赖旧版把不同元素数组识别为不同的一致性。空 ChatFeatures 见证填好后，单独登记它对 ChatFeature 的一致性，供 Swift 内部解析 SettingsFlow 等泛型要求。未覆盖所有克隆类型的其他动态转换。
- 空参数使用独立的零项实例。+0x3fc63e8 与 +0x40fb1a8 转到的两个 Body 名称同时供底层不透明类型使用。保留相同的替换序号，通过一个常规单参数描述符的访问器返回空实例。压缩池中另有四项。查询游标的八项使用独立入口，由元素的 QueryOutput 建立旧系统可解码的父类。图表的 25 项和 1 个捕获引用改用单个元组作为参数，图表内容及坐标标记可缺失。新增描述符均位于 MAIN 原有代码段的空余位置，补丁会先核对长度、空闲范围和重定位目标。
- **范围**　仅对指定编译产物的访问器、关联类型和相关名称适配。剩余反射字段、捕获上下文、LINK 的 FinanceKit 谓词、系统内部对其他名称的解析仍可能失败。模拟器探针只解析类型，不能调用缺少真实模型和环境的聊天视图实例。没有构造账户或聊天记录。运行结果见[交接中的下限记录](../HANDOFF_claude.md)。

## 运行时特性和可用性分支

- **二进制实证**　+0x39149f0 接收平台与版本三元组，+0x3914a60 调 __availability_version_check。下文 iOS 版本来自平台 2 的实参和后继条件跳转。部分调用经过代码合并产生的跳表。+0x86bd68 读返回地址前一条指令，以低 17 位乘 4 加 +0x86bd7c 得到下一跳。+0x8c4d7c 以 w16 的字节偏移加 +0x8c4d88 跳转。
- **二进制实证**　swift_runtimeSupportsNoncopyableTypes 为弱导入。43 个相邻 ADRP/LDR 引用中 41 处紧接 CBZ/CBNZ，另两处 +0x909e90 和 +0x90db44 后接 CMP/CSEL。例 +0x8eceb4 检测指针，空时转 +0x8ecec0 取 Void。swift_coroFrameAlloc 也是弱导入，+0x30e7764 检查其地址，空时 +0x30e7768 跳 malloc。
- **推断**　保持特性检测为空。不能向客户端宣告系统支持 ~Copyable。无法由此证明任何嵌套泛型的反射都安全，亦未穷尽所有协程分配器。
- **二进制实证**　可见 swift_willThrowTypedImpl 和 swift_getExtendedFunctionTypeMetadata 的直接引用，例如 +0x22138 和 +0x11269c。AsyncDropFirstSequence.Iterator.next(isolation:) 和 withTaskExecutorPreference 都导入函数与 Tu 异步记录，签名带有 typed throws。
- **推断**　s13 runtime2.s 对调试钩子直接返回，扩展元数据去掉扩展位后交旧的 GlobalActor 入口，类型反射会丢失具体抛错类型与附加隔离信息。AsyncIteratorProtocol/AsyncSequence 的 Failure 需求描述符继续为空，由 mangled.c 在旧协议基址下按 any Error 回答，因此仍须核对具体错误类型。
- **二进制实证**　扫描 MAIN 的 7,021 项 __swift5_proto，16 个一致性描述符含 0x80000 位。跳过条件要求、弹性见证和泛型见证区后，这 16 项均有指向 ScM 和 MainActor 对 GlobalActor 的一致性描述符的尾部记录。涉及 ClaudeConversation.ObservableMessage 对 Identifiable（+0x3f9ed60）和 ClaudeMarkdownUI.ClaudeMarkdownView 对 Equatable（+0x40583d8）等。swift_conformsToProtocolWithExecutionContext 在 +0x298bc、+0x2ade8 被判空，swift_conformsToProtocolCommon 在 +0x2ae60 被判空。
- **推断**　弱检测应保留空值。运行时未提供新版隔离一致性的执行上下文校验。不能从普通协议查找成功推断在错误线程调用是安全的。
- **二进制实证**　Int128/UInt128 的缺口为三种解码容器协议合计 10 个 Tq 和 10 个默认实现。旧兼容库已导出后 10 个。UTF8Span 两个弱函数只找到 __const +0x49a1eb8、+0x49a1ec0 绑定，未找到直接 stub 调用。未见独立 Span 元数据导入。
- **推断**　iOS 16 的旧协议忽略不存在的 Tq。G_Codable.swift 将 Int64/UInt64 扩展为 128 位，不能按原生 128 位范围解码。UTF8Span 无已证实的版本分支，保留弱空并列作 P2 未决。间接使用仍可能失败。

## 并发和观察

- **二进制实证**　swift_task_localValueGet/Push/Pop 和 TaskLocal.get 仍为系统入口。withValue(operation:isolation:file:line:) 已有 Concurrency6.swift 实现。MAIN 另有 swift_task_isCurrentExecutor、swift_getAssociatedTypeWitness 和 swift_getAssociatedConformanceWitness 的强绑定改向兼容库。
- **二进制实证**　补丁后 MAIN 五张 Executor/SerialExecutor 弹性表中，旧 enqueue 和 ExecutorJob 目标相同。GRDB.DispatchQueueExecutor 两张表 +0x401bcb8、+0x401d020 进入 +0xd6d4，跳 +0x2bd314，在 +0x2bd31c 无条件调用弱符号 Job.init(ExecutorJob)，然后调用已有 UnownedJob.init(Job)。ClaudeCoreUIBase.DecodingExecutor 的 Executor 表 +0x41543d8 进入 +0xbd483c，另有一张独立 TaskExecutor 表 +0x4154448。ClaudeWidgetScript.ScriptThread 两张表 +0x4154410、+0x4154b68 指向 +0x13f3c88。SerialExecutor 的 isSameExclusiveExecutionContext、checkIsolated、isIsolatingCurrentContext 默认方法引用见于新需求的见证路径。
- **推断**　ClaudeRuntime.s 为 Job 转换提供单指针恒等实现，弱函数不会列入 report 的 F 清单，必须独立查导出。只有旧协议没有的需求可留空，TaskExecutor 的新协议、基协议和方法描述符要整体生成别名。普通队列使用 UnownedSerialExecutor(ordinary:)。withTaskExecutorPreference 执行原操作但不安装偏好，swift_job_run_on_task_executor 在当前线程以通用执行器运行，不能保持自定义调度策略。任务优先级提升只保留原优先级。
- **二进制实证**　MAIN 有 78 个对 withDiscardingTaskGroup 的直接分支和 7 个 cancelAll 分支。startOnMainActor 两个重载分别有 30 个非抛错和 3 个抛错直接分支。+0x112470 判断 iOS 26 失败进入 +0x1124a0 的旧版 startOnMainActor 路径。+0x239090、+0x23d8f0 判断 iOS 26 失败也走 startOnMainActor，新分支则可调用 swift_task_isCurrentExecutorWithFlags 与 swift_task_immediate。+0x252b78 判断 iOS 26 后在 +0x252bd8 注册优先级处理器，+0x2529e4 有对应移除调用。
- **二进制实证**　+0x23d358 检查 iOS 18.4 后在 +0x23d534 使用 swift_task_deinitOnExecutor，否则先检查 pthread_main_np。+0x179d8a0 和 +0x179d9c0 的帮助函数 +0x130c4e0 也传入 18.4。+0x26efc8 检查 iOS 27 失败时在 +0x26f018 调 swift_task_isCancelled，成功则 +0x26efd8 调带 Flags 的版本。另两个检查 +0x123bc18、+0xa9d518 经跳表到 +0xa0ecd0，+0x2cb7bdc 也调用该帮助函数，传入 iOS 27.0。MAIN 的 20 处 checked continuation 新版 Tu 访问及 LINK 的 3 处（含两次 throwing）前均有 iOS 18 判断和 CBZ，例如 MAIN +0x36d08c8、LINK +0x3e060 / +0xb708c / +0x13b9bc。
- **推断**　CCDiscardingTaskGroup 按 lib__Concurrency.swiftinterface 的单指针字段适配旧 TaskGroup<Void>，以保活子任务防止提交结束前排空器提前退出。客户端的内联 addTask 仍操作系统组。主 actor 任务保留操作、结果和错误，不能保证调用返回前开始。上述弱函数保护分支是已查到的实例，不能推及所有间接跳转。
- **二进制实证**　9 个强 Observation 导入由随包库覆盖，另外 8 个弱导入属于 Observations 序列。+0x3c8d34 检查 iOS 26，失败时 +0x3c8d54 返回，成功时 +0x3c8da0 调 +0x3ae6e8，随后 +0x3ae77c 取 Observations.Iterator 元数据。+0x3e3f694 存在可选迭代器的符号引用。另一处 +0x3d5484 在元数据初始化中读取该类型。另一路 +0x3bac8c 用 ClaudeBox._BoxRegistrar 的 Subject 元数据（+0x4719a90）和 Void 循环创建 512 个 AnyKeyPath，写入地址由 +0x4d7eb60 保存的表。+0x2937a0 读取这张表，在 +0x2937c8 调 ObservationRegistrar.access。
- **推断**　保留 Observations 弱空，只能确认上述控制流。若其他入口在较低系统版本触发元数据初始化，仍有风险。ClaudeRuntime.swift 以根类型、值类型和偏移生成可比较的键，保持键身份，不支持按原偏移投影到应用类型。ObservationRegistrar.Context.didSet 在存在 valueObservers 时会对 subject 求值，仍需验证实际注册方式。

## 存储、等待和跨进程依赖

- **二进制实证**　Synchronization 4 个 Mutex/_Cell 导入由现有随包库导出。另有 7 个 Atomic 目标。+0x3e81c82、+0x3ed1d24 的标称符号引用均为 Atomic<Bool>。AtomicLazyReference.load 在 +0x858c4、+0x15dea0，storeIfNil 在 +0x3abbcc，x20 指向存储。+0x16616d0 / +0x16616d8 取 AtomicRepresentable 需求基址和关联类型描述符，+0x166172c 调 decodeAtomicRepresentation。
- **推断**　lib_Synchronization.swiftinterface 第 9、38、229、856 行分别描述 Atomic、Bool 的 UInt8 表示、AtomicLazyReference 单个 Unmanaged 可选指针和 AtomicRepresentable 的要求。JOB B 的 Atomic 布局只满足大小。JOB E 在 +0x16616cc 确认调用方还会取元数据第 2、3 字。现在 AtomicVMn 指向带约束的 CCAtomicStorage，Bool 使用 UInt8 并提供真实的协议见证。保留旧 CCAtomic 供 AtomicLazyReference 的独立指针存储使用。没有复现 ~Copyable、任意 Value 的 AtomicRepresentation 或全部额外枚举标记。引用通过原地址上的原子 CAS 安装，胜者由存储持有，返回值另获一次引用，失败时释放未安装对象。析构依赖客户端的内联代码。
- **二进制实证**　os_sync_wait_on_address 在 +0x362bb40、+0x36336d0，带超时版在 +0x362bb64，wake_any / wake_all 在 +0x361e078、+0x361e084。调用使用 4 字节、flags 为 0，超时调用还传入时钟值 32。
- **推断**　ClaudeRuntimeSync.c 用单进程地址登记和条件变量实现，超时按相对纳秒处理。不支持进程共享、其他时钟或内核的调度优先级保证。
- **二进制实证**　15 个 XPC 强导入对应 XPCSession、XPCDictionary、XPCPeerHandler。+0x4158e48 为 ClaudeWidgetScript.WidgetHelperService.Handler 的 XPCPeerHandler 一致性，+0x2b55eb8 调 ExtensionFoundation 的 makeXPCSession，+0x2b56000 调 activate。补丁后 MAIN 的 libswiftXPC、libswift_math 和 libswift_signal 仍是强加载命令。七个 Darwin 重定位目标均在 16.5 的 libswiftDarwin.tbd。
- **推断**　扩展不随包时不实现跨进程服务，不能据此假定所有主进程调用都不可达。即便重定位了具体符号，缺失库的强加载命令也会妨碍启动。需在 profiles 合并后重新检查这些命令和间接引入的符号。

## 验证

- **CI 实证**　独立宿主 cb002_host，run 51915112798，claude_runtime 14/14。覆盖区间、键身份、拒绝构造 Never、主 actor 返回和抛错、执行器引用、异步迭代、提交、取消以及 C 原子引用函数。ABI 检查依次为 AtomicLazyReference 8、DiscardingTaskGroup 8、UnownedTaskExecutor 16、执行器存在类型 16 字节。
- **CI 实证**　独立宿主 cb004_host，run 51915636237，claude_runtime 16/16。新增 job 的 dlsym 命中，sync 返回 0，覆盖值已变、超时、不相关地址、唤醒一个与唤醒全部。未实际执行应用的 GRDB 见证。
- **CI 实证**　cb003_build 51915131363 和 cb005_build 51915910972 设备库构建成功。后者 exported.txt 已见 Job.init(ExecutorJob)、两个优先级入口、四个 os_sync 函数和 swift_job_run_on_task_executor。编译保留 Job 过时以及同类同时实现三个 enqueue 重载的告警。
- **推断**　宿主绕过应用导入表。测试直接调用兼容函数，不证明实际应用的协议表分发、Never 静态见证调用约定、任意错误泛型、原子引用的汇编入口或最终别名解析正确。真实别名清单、异步入口和桩的产物检查见下节和交接文档。

## Phase 2 补充核验

- **设备产物实证。** 联合构建 51917579094 中，Swift 核心、并发、Observation、Synchronization 和 libSystem.B 的 113 个必要原名均导出。67 项与对应别名源地址相同，46 项由 pass0 直接提供。检查了 15 项异步记录的相对入口和帧大小。Sch 协议 5 个槽依次为基协议、三个 enqueue、asUnowned。对应 Claude +0x4154448 的 TaskExecutor 见证表。+0x2fdeb94 和 +0x2fdebf4 均最终跳至 +0xef5504，暂未对这张表增加补丁。
- **应用二进制实证。** +0x374f80 构造 WidgetHelper 并存入异步回调，+0x2b05f24 通过 +0xc0b8d0 检查 iOS 26.0，旧系统在 +0x2b05f2c 至 +0x2b05f44 准备 WidgetHelper.Failure，tag 为 0，抛错返回。新路径 +0x2b05f58 取 ExtensionProcess 元数据，+0x2cfd864 取 AppExtensionPoint，+0x2cfd8b8 及 +0x2cfd8dc 配置 Monitor。监视器回调经 +0x2f2d57c、+0x2b19670、+0x2e4ae54、+0x2f393d8 至 +0x2b55e40，再建立 XPC 会话并设置回调。+0x4158e48 为服务侧一致性，+0x4158e60 和 +0x4158e68 使用 XPCDictionary 类型引用 +0x3e7e18e。
- **推断。** 该客户端的建连路径受版本保护，服务侧的反射、其他回调与元数据求值不由这一条比较保证。分类仍保留 XPC 的 P2 风险。
