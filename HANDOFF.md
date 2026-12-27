# ChatGPT 1.2026.328 → iOS 16 兼容层 交接文档（2026-12-04）

## 目标与范围
- 用户 iPhone：iOS 16.6.1，roothide 越狱 + TrollStore。ChatGPT 新版 1.2026.328（min iOS 18，SDK 27.2）要在 iOS 16 跑。
- 旧版 1.2024.325（min 16.4）能用、不被强制更新 → 这是实验项目，用户已知成功率不高。
- **当前任务 = 阶段 1：在云端 iOS 16.4 模拟器里让 App 显示出第一个界面（登录页/欢迎页）。到达后停下、截图、汇报，由用户决定是否进阶段 2。**
- 先例：Clova Note 3.1.0（min 17）已成功移植（`D:\AI\clovanote\compat16`，仓库 jackiejtr/clovanote-compat16），思路相同但规模小得多。

## 位置
- 工作目录 `D:\AI\chatgpt\`：`new\x\Payload\ChatGPT.app`（解包的新版，各 Mach-O 旁有 `*.imports.txt`）、`old325`/`old200`（旧版对照）、`ifaces\`（Xcode 16.4 SDK 的 .swiftinterface + `targets_demangled.tsv` = 全部缺失符号的 demangle 表）、`simres\`（上次模拟器结果）。
- 仓库 `D:\AI\chatgpt\compat16` = **公开** GitHub `blingicey/chatgpt-compat16`（12/05 从 jackiejtr 迁来，旧号 Actions 额度用完；公开仓库 macOS 运行器免费）。原始解密 IPA 只放**私有** `blingicey/chatgpt-compat16-assets` 的 release `orig`，sim_run.sh 用仓库 secret `ASSETS_TOKEN`（只读该私有仓库的 fine-grained token）下载。**解密 IPA / 打补丁后的二进制绝不能进公开仓库或 artifact。**`n- build-compat（设备版 dylib）改为只手动触发：`gh workflow run build-compat`；sim-run 推送即跑、自带模拟器版构建。
- 原始 IPA：`G:\내 드라이브\com.openai.chat-1.2026.328-Decrypted.ipa`；`D:\AI\chatgpt\orig.ipa`。
- iOS 16.5 SDK tbd 缓存：`D:\AI\clovanote\sdk16.5`（theos/sdks；WebKit/JSC/AuthenticationServices 在 `System/Cryptexes/OS/` 下）。

## 原理（三层）
1. **改二进制** `tools/patch_bin.py <in> <out> data/genuine_K.tsv data/relocated_K.tsv --report data/report_K.txt`
   （K = MAIN/CGF/XPLAT/EXP/FIN，对应 ChatGPT、ChatGPT.framework、OpenAIXPlat、ExperianIDVerifySDK、ChatGPTFinanceExperianImplementation）
   - minos→16；清 `SG_READ_ONLY`（iOS16 objc 要写 `__objc_protorefs`）。
   - Observation/Synchronization 加载路径改 `@rpath/`（我们自带）；iOS16 不存在的框架与 `libswift_errno/_stdio` 改弱加载。
   - relocated（iOS16 有、但在别的库）→ 改序号到那个库（必要时追加 LC_LOAD_DYLIB）。
   - genuine：数据符号（描述符/元数据/WP/Mc/ObjC 类/常量）→ 弱绑定到兼容库（没导出就是 NULL）；函数/异步函数指针 → 强绑定到兼容库。
   - `__StaticArrayStorage` 导入名就地改成 `__EmptyArrayStorage`。Executor/SerialExecutor 见证 enqueue(UnownedJob)→enqueue(ExecutorJob)。
   - 分析：`tools/macho_scan.py <app>`（生成 imports.txt）→ `tools/missing3.py <imports.txt> <tbd缓存> data/K`（按两级命名空间，生成 K_genuine/K_relocated.tsv，需改名为 genuine_K/relocated_K）。**再生成数据后必须重跑 patch_bin 生成 report_K.txt 并提交**（CI 用 report 决定桩/别名）。
2. **自带库**（CI `tools/build.sh`，`PLATFORM=iphoneos|iphonesimulator`）
   - `libswiftObservation.dylib`：Swift 6.1.2 源码（vendor/Observation）+ `obs_support.c` 代替 C++。
   - `libswiftSynchronization.dylib`：自写 Mutex/_Cell/_MutexHandle，**故意 Copyable**（iOS16 运行时无法实例化 ~Copyable 泛型，Mutex<T> 解析返回 NULL）。
   - `libGPTCompat16.dylib`：`shim/*.swift`（**-enable-library-evolution**，自定义 struct 按间接传参，与 SDK 弹性类型 ABI 一致；需要内联布局的类型要 `@frozen`）、`CompatObjC.m`、`runtime.s/runtime2.s`（*2 运行时入口转发、ExtendedFunctionTypeMetadata 等）、`missing.c`（陷阱）。
   - 构建：pass0 链接 → `tools/aliases.py`（demangle 规范化 + `SUBS` 原类型→CC 类型 配对，生成 `-alias_list`）→ `tools/gen_stubs.py` 给剩余 F/A 目标生成**陷阱桩** → 最终链接。
   - 陷阱桩被调用时：abort reason / `__crash_info` / 统一日志 / `Documents/GPTCompat16_missing.log` 写 `GPTCompat16 missing API: $s...`。
3. **云端模拟器闭环**（`.github/workflows/sim.yml`，push 到 shim/vendor/tools/data 自动触发）
   - macos-15 + Xcode 16.4；`xcodebuild -downloadPlatform iOS -buildVersion 20E247` 免登录装 iOS 16.4 运行时。
   - `tools/sim_run.sh`：下载 release orig → 打补丁 → 拷入模拟器版 dylib → plist 改 iPhoneSimulator → `tools/replatform.py`（平台 2→7）→ **不带 entitlements** 的 ad-hoc 签名（带了会 Taskgated Invalid Signature）→ iPhone 14 / iOS 16.4 启动 WAIT=45 秒 → artifact `sim-result`（ips、crash_summary、missing log、log.txt、screen.png）。
   - 看结果：`gh run view <id> --log` 搜 `== summary`；或 `gh run download <id> -n sim-result`。
   - 本地反查崩溃点：`tools/triage.py out/CGF.patched <偏移hex> --back 0x100`（标出 GOT 导入名；注意它每次解析全部 fixup，偶尔很慢）；`tools/mangled_at.py <macho> <vmaddr>` 解码混淆名（设 `PYTHONIOENCODING=utf-8`）。
   - 结果里的 `ChatGPT` 帧：偏移 > 0x1000000 的是 ChatGPT.framework，小偏移是主程序。

## 进度（已过关）
1. 签名 ✔ 2. dyld 绑定 ✔ 3. objc map_images ✔ 4. Mutex<T> ✔ 5. DispatchSerialQueue（init / Attributes / asUnownedSerialExecutor）✔
6. SwiftUI：Bindable(CCBindable)、Environment(Observable)/.environment(obj)、WindowGroup(id:title:)、onChange(initial:)、onGeometryChange、一批恒等修饰符（shim/SwiftUIObs/View/Scene.swift）✔
7. UIKit trait 系统（UITraitDefinition / UIMutableTraits / traitOverrides / registerForTraitChanges，shim/UIKitTraits.swift）✔
8. 运行时：`\x0c` ObjC 协议符号引用 → iOS16 解不出返回 NULL；shim/mangled.c 包 swift_getTypeByMangledNameInContext(*InMetadataState) 改写成文本形式 ✔
9. AsyncIteratorProtocol.next(isolation:) 派发桩（runtime2.s 汇编换寄存器→AsyncIter.swift）+ Failure 关联类型（mangled.c 包 swift_getAssociatedType/ConformanceWitness）✔；Concurrency6.swift：withTaskGroup(isolation:) 等 ✔
10. WidgetKit.ControlCenter、FinanceKit、MarketplaceKit 替身、StoreKit 若干 getter、URL(string:encodingInvalidCharacters:) ✔
11. **当前状态（12/04 sim-run 47374607125）**：不再崩溃，进程稳定运行 30s+，网络/Statsig 正常；但**画面全白**。
    视图树诊断（CompatObjC.m，仅模拟器，启动 15s 后打 `[GPTCompat16][ui]`）：UIHostingController<ModifiedContent<AnyView,RootModifier>> 下只有一块白底 _UIGraphicsView，即 SwiftUI body 渲染为空。
    切深色/切回强制刷新环境 → 仍白（不能排除 Observation，但未证实）。

## 12/05 白屏排查进展
- **Observation→SwiftUI 桥已写好**（vendor/Observation/obs_support.c + ObservationRegistrar.swift）：access() 在 body 求值时用 AGGraphGetCurrentAttribute 记下属性（AGCreateWeakAttribute 弱引用），didSet() 用 AGGraphInvalidateValue 作废并让所有 _UIHostingView setNeedsLayout。AG 符号 iOS16 能解析（agstate=1）。效果尚未验证。
- 计数显示整次运行只有 7 次 @Observable 读取、全不在 body 内 → 白屏**不是** Observation 引起，根视图在更早处就短路成空。
- 下一步：SwiftUI 视图树 JSON（CompatObjC.m 的 cc_dump_swiftui，已改为 dlsym 准确名 `$s7SwiftUI14_UIHostingViewC14_viewDebugDataSayAA01_dF0O0G0VGyF` / `$s7SwiftUI10_ViewDebugO14serializedDatay10Foundation0F0VSgSayAcFVGFZ`；sim_run.sh 会把 tmp/viewdebug.json 收进 sim-result），看根 AnyView 里到底是什么视图，再对症补。
- 12/05：旧号 Actions 额度用完 → 已迁到 blingicey 公开仓库（见“位置”）。
- **白屏根因已解**：iOS16 WindowGroup 在 init 时就求值 content（读取不被跟踪）。shim/SwiftUIScene.swift 的 CCLazyWindowContent 保存闭包、用 lazy token 求值；变更时 obs_support.c 调 dlsym `cc_lazy_refresh(token)` 重算并替换根 UIHostingController 的 rootView（存储类型名匹配才换）。
- 之后连续回填：SwiftUI.LazyState（CCLazyState，布局须同 Apple：storage{value, initially} + location，否则 vwt size 检查 brk）、AppIntents IntentParameter iOS18 初始化器（本方 `cc_` 标签防自递归，aliases.py 映回；`_const` 在 norm 里去掉）、AppShortcut(shortTitle:)、AppShortcutsBuilder、IntentParameterDependency/IntentProjection（恒 nil）。
- **12/05 晚 当前状态**：不再崩溃（补了 IndexedEntity）。根内容已换成 shim/SwiftUIScene.swift 的 CCLazyHost（ObservableObject 驱动重算；SwiftUI 会把 init 时的旧内容推回一次，0.5s 定时器检测后重装），falseContent 分支正常显示、opacity=1。
  但画面仍白：RootViewModel（15s 时由 cc_lazy_dump 打 `[lazydump]`）`_state = .authRecovery`、`didSetUpAppState = true`、`registeredUserRuntime = nil` → 卡在首次启动的会话恢复。
  怀疑钥匙串：原 entitlements 有 keychain-access-groups `2DC432GLL2.com.openai.shared` / `2DC432GLL2.group.com.openai.chat`。sim_run.sh 用 SIM_ENT_KEYS 选择签入哪些键（默认只 keychain-access-groups + app group）。已知：签全套原 entitlements、或带 application-identifier+team-identifier → 模拟器拒绝启动（No such process）。只签 keychain 组的那轮结果待看。
- 诊断工具（模拟器）：sim-result 里 concurrency.txt（swift-inspect dump-concurrency，任务挂在哪个 CGF 偏移）、sample.txt（线程栈）、images.txt（各模块加载基址，换算 CGF 偏移用）、viewdebug.json（scratchpad 的 vd.py/vd3.py/vdtypes.py 解析）。主线程正常空转，非死锁。
- 并行新路线：网页版封装 App 见 `D:\AI\chatgpt\web16\HANDOFF.md`。
- 注意：主程序（MAIN）里也有 swift_getTypeByMangledNameInContext 调用，缺的 iOS17/18 类型描述符 → GOT 为 NULL → ResolveAsSymbolicReference 段错误。用 scratchpad 的 mname2.py 解出名字再补替身。

## 白屏排查方向（备选）
- A. Observation 桥：iOS16 SwiftUI 不跟踪 @Observable，根状态从“加载中”变“就绪”后不重绘。方案：重定向 ObservationRegistrar.access/withMutation（同 mangled.c 手法），body 求值期间记录读取，变更时让对应宿主重算（需找 SwiftUI/AttributeGraph 失效入口，如 AGGraphInvalidateAllValues）。
- B. 先定位根视图逻辑：IDA 找 RootModifier / App.body 对应 CGF 函数，看首屏是哪个分支、依赖哪个状态；确认是 A 还是某个恒等修饰符/弱导入 NULL 造成空视图。
- C. 补 SwiftUI 调试：调 _UIHostingView 内部 makeViewDebugData 拿 SwiftUI 视图树 JSON。

## 逐 API 回填流程（阶段 1 用过）
- 每轮：看 missing API → 查 `D:\AI\chatgpt\ifaces\SwiftUI.swiftinterface` 原声明（是否 @frozen、字段、泛型约束）→ 在 `shim/` 写同构 `CC` 类型 / 同名扩展 → `aliases.py` 的 `SUBS` 加映射（必要时 `MODS` 加模块）→ push → 等 sim-run。
- **批量**：同一 API 族一次补齐（用 `targets_demangled.tsv` 查同类符号），减少轮数。
- 重点预计：`Bindable`、`Environment(Observable)`/`.environment(obj)`、`onChange(of:initial:)`、`containerRelativeFrame`、`contentMargins`、`scrollPosition` 等启动界面常用修饰符；Clova 的 `D:\AI\clovanote\compat16\shim\Compat16.swift` 有可复用实现（onChange、Transition、CoordinateSpace、StrokeShapeView、Text.foregroundStyle、trait 系列）。
- 修饰符（`some View` 返回）可先做“恒等实现”（返回 self 或最接近的 iOS16 写法）以求先跑起来。
- 已知大坑（阶段 2 才处理）：iOS16 SwiftUI 不跟踪 @Observable → 界面可能不刷新。
- 设备版 IPA：`tools/make_ipa.ps1 -Tag sN`（用 `out\*.patched` + `dl\` 里 CI 设备版 dylib；build.yml 产物路径 build/iphoneos/）。阶段 1 不需要给用户装真机。

## 约定
- 聊天回复中文、简洁；本机命令用 PowerShell 7；工作目录在 D 盘。
- 提交信息结尾加 `Co-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>`。
- 长时间/烧钱任务停之前先问用户。到达阶段 1 目标即停并汇报（附截图）。

## 2026-12-05 晚：阶段 1 达成（首屏）
- sim-run 47497265000：iOS 16.4 模拟器显示登录欢迎页（Continue with Apple / Google / Log in or sign up / Skip），无崩溃。截图 `docs/stage1_first_screen.png`。
- 本轮新增回填：
  - `ToolbarItemPlacement.topBarLeading/topBarTrailing`（SwiftUIView.swift）。
  - `CustomHoverEffect` / `AutomaticHoverEffect` / `View.hoverEffect(_:isEnabled:)`（no-op，SwiftUIView.swift + aliases）。
  - `StrokeShapeView` / `StrokeBorderShapeView` 按 SDK 真实 @frozen 布局重写：分别是 `{ view }` / `{ shape, view }`，view = `ModifiedContent<_ShapeView<_StrokedShape<…>, Style>, _BackgroundModifier<Background>>`（iOS 16 内部类型布局相同）。之前按公开属性猜字段顺序 → 拷贝时把 Double 当指针崩。
- 教训：iOS 17+ 的 @frozen 类型必须对照 SDK 接口文件的**存储属性**，公开属性常是 @_alwaysEmitIntoClient 计算属性。
  `dump-ifaces` 工作流已加 SwiftUICore；接口文件在 `D:\AI\chatgpt\ifaces\SwiftUICore.swiftinterface`。
- 已知问题（阶段 2）：
  - 首屏 root rebuild 30 次（ROOT 兜底在动画/状态变化时整树重建，状态会丢）→ 需要把 nil-attribute 读取映射回真实属性。
  - logo 动画只显示一角（可能是动画中间帧或 Canvas/路径相关 API），待查。
  - 登录流程（Apple/Google/邮箱）、对话页、设置等后续页面会继续碰到 iOS 17/18 API。

## 2026-12-05 晚：阶段 2 开工
- 模拟器自动化：`CC_TAPS="秒:标签;…"`（无障碍激活，启动时开 AX）、每 10 秒截图 shot_NN.png、`CC_DUMP_AT`、`CC_FAKE_DC`（实验用，默认 0）。sim.yml 有对应 inputs，默认点 20:Skip。
- 诊断：`[kp]` 行（ROOT 读取的属性名 / 触发重建的属性）、`[state]` 行（每次 root rebuild 时 RootViewModel._state）。
- ROOT 重建死循环已断：同一属性 3 秒内触发 3 次重建就拉黑（LoginViewModel.deviceAccountLookup 就是这种：task 里读写）。首屏重建 30+ → 6 次。
- Skip（免登录）在模拟器：healthCheck → loggedOut，不发网络请求；不是 DeviceCheck/AppAttest（伪造 isSupported 无变化）。原因未明，模拟器里无账号无法继续 → 转真机测试。
- 真机包 s2：本地 patch_bin（out\*.patched）+ build-compat 设备版 dylib（dl\）+ make_ipa -Tag s2 → `D:\AI\chatgpt\ChatGPT_1.2026.328_ios16compat_s2.ipa`（170 MB，G 盘根也有）。App 本体只在本地打包，不传公开仓库。

## 12/06 s4（批次 1–4 + witness table）
- 新 shim：Scroll / Animation17 / Containers17 / Misc17 / Keyframes17 / Tabs18（CC* 由 aliases.py AUTO 按名映射）；shim/conf + shim/fake 用假 SwiftUI 接口补 iOS17 的 KeyEquivalent:Hashable、Double/CGFloat:Animatable。
- witness table：app 直接引用 SwiftUI 静态 WP；我们对外部协议的一致性只有运行时表 → aliases.py 生成 build/wp.s（按目标名导出 512B 缓冲 + 表），shim/WitnessFill.c 构造函数 swift_conformsToProtocol 后拷入。
- 统计：aliased 871，NULL data 337（SwiftUI 剩余基本是 iOS 26 #available 门控项 + MapKit/AppIntents 等）。
- 真机包 s4：D:\AI\chatgpt\ChatGPT_1.2026.328_ios16compat_s4.ipa（G 盘封装夹已放）。

## 12/06 s5（批次 5）
- 新增 shim/Batch5.swift（AsyncThrowingStream.makeStream、AttributedString.CharacterView._count/_index/_distance、String(_characters:)/_validate、Accessibility Announcement.post、Color.mix + Gradient.ColorSpace）和 shim/Batch5.c（Darwin errno/stderr、ExecutorJob.init、PHPickerConfiguration iOS17 属性、prefersNonBlinkingTextInsertionIndicator）。
- 修 aliases.py：GPTCompat16.withAnimation 映射回 SwiftUI（之前错映到 Swift，一直是陷阱桩）。
- 统计：aliased 885，陷阱桩 161（剩下多为 MapKit/Charts/StoreKit/HealthKit/Int128 Codable/Symbols 动效），NULL data 336。
- 模拟器：首屏、点“Log in or sign up”出邮箱登录页均无崩溃；Skip 仍回登录页（同前，模拟器无法继续）。
- 真机包 s5：D:\AI\chatgpt\ChatGPT_1.2026.328_ios16compat_s5.ipa（G 盘封装夹已放）。

## 12/07 s6 / s7（6 代理审计后的修复）
- 审计原文（本地，不入库）：D:\AI\chatgpt\audit_20261207\audit1.txt（Scroll / Animation17 / Misc17+Batch5 / Keyframes17+Containers）、audit2.txt（Tabs18 / 近似符号+ips 分诊）。每条带证据和修法。
- 已修（s6）：
  - **Tab / ListSectionSpacing 类型分裂**：iOS 16.5 的 SwiftUI 已经（以 SPI）导出这两个名字，app 的 Ma/Mn、default/compact 绑到系统类型而 init/Mc 绑到我们的 CC 类型 → 布局不一致。data/genuine_CGF.tsv 加 6 行强制走我们的（AUTO 规则“CC 类型只给 iOS 16 没有的名字”对这两个不成立，以后新增 CC 类型要先查 iOS 16 tbd）。
  - POSIXErrorCode init(rawValue:)/rawValue：iOS 16 libswiftDarwin 本来就有 → 从 genuine 挪到 relocated_CGF.tsv。
  - shim/Symbols17.swift：Symbols 模块 11 个目标（SymbolEffect 协议替身、ReplaceSymbolEffect、AutomaticSymbolEffect、SymbolEffectOptions、ContentTransition.symbolEffect → .opacity、UIImageView.setSymbolImage → 交叉淡入）+ Color.init(可解析 ShapeStyle)（@_silgen_name 直接导出，取存储属性里的 Color）。
  - Spring.update：deltaTime 非有限/≤0 直接返回，>10 s 直接到目标。
  - Scroll 探针：改 IoU>0.25、由近及远、最多重试 20 次带退避（原来按 frame 距离 <40，贴安全区/键盘弹出时配不上并每圈 runloop 重试）；减速 tick 条件写反已改。
  - PHPickerConfiguration.Selection 的 continuous / continuousAndOrdered case tag（→ default / ordered）。
- 已修（s7）：ControlSize.extraLarge case tag（→ large）、NWPath.UnsatisfiedReason.vpnInactive（越界值，永不相等）、_RegexFactory.ignoreCapturesInTypedOutput（23 个调用点原是陷阱桩）、UIPopoverPresentationControllerSourceItem.frame(in:)。
- **审计里还没做的（按优先级）**：
  1. withThrowingDiscardingTaskGroup(returning:isolation:body:) + cancelAll 陷阱桩（Concurrency6.swift）。
  2. AnnouncementPriorityAttribute（WC/Ma/N/Mc 全缺；带优先级的无障碍播报会崩）。
  3. 图片预览 zoom 转场：2 陷阱桩 + 2 个 NULL ObjC 类。
  4. OpenAIXPlat：std::make_exception_ptr 依赖的两个 libc++ 新入口（要新建 C++ shim）。
  5. Date.AnchoredRelativeFormatStyle / Date.FormatStyle.Attributed；RangeSet（7 桩 + 4 NULL）。
  6. 其余 NULL enum-case：Calendar.Component.isLeapMonth（tag 需对照 iOS 16 Foundation 核对）、StoreKit 几个（带 payload，编号规则不同）。
  7. Scroll 行为类：contentMargins / defaultScrollAnchor 参数只在 makeUIView 捕获一次；scrollPosition 重新赋值被 serial 判重吞掉、edge 只应用一次、一律 animated；visualEffect 在已施加效果内测几何（反馈环）；可见性回调空实现；scrollTargetBehavior 只有 paging。
  8. 外观类：View.colorEffect 直接返回 self（登录页背景纯色、指示点成方块）；HierarchicalShapeStyleModifier 忽略 level；phaseAnimator 固定 0.45 s；completion 固定 0.4 s；ContainerValues 按值类型做 key；Transaction 自定义 key 丢弃；_ValueTransactionModifier 每次事务都跑 transform。
- **Logo 只画出一角（诊断完，未修）**：sim-run 47751730063 的 `[GPTCompat16][sym]`：`OpenAI/Symbols/openai-logo-regular-lg` 是 templateVersion 7 的自定义符号，CUINamedVectorGlyph pointSize=120 时 CGPath bbox 约 2118×2099（没按字号缩放），UIKit 和 CoreUI 两条路径渲出来都只有右上一角 → iOS 16 CoreUI 不认新版符号模板的坐标比例，预计 `OpenAI/Symbols/*` 全部受影响；`OpenAI/Icons/*`（普通矢量图）正常。修法方向：hook CUINamedVectorGlyph 的 CGPath/drawInContext:，按 pointSize/模板单位自己缩放。诊断代码在 CompatObjC.m 的 cc_dump_symbol 和 sim_run.sh 的 assets_logo 段。
- **s7 的模拟器验证**：sim-run 47756951888（对应 s7 的提交）12/07 14:55 停工时还在跑，下次先看它的结果（首屏 + 登录页有没有回归），再让用户真机测 s7；有回归就退回 s6 / s5。
- **第 7 批（本地分支 `wip/batch7`，没推、没编过）**：withThrowingDiscardingTaskGroup + cancelAll 替身（Concurrency6.swift，SUBS 加 Swift.ThrowingDiscardingTaskGroup）、colorEffect 对 dotBall shader 加圆形 mask（流式指示点原来是实心方块）。下次 `git merge wip/batch7` 后推送（会触发 sim-run）再 `gh workflow run build.yml` 出 s8。

## 12/24–12/25 s8（整类清零 + 云端验证后一次出包）
- 起因：s7 真机黑屏约 6 秒后闪退。真机上已有登录状态，启动直接进聊天主界面；模拟器没有账号只到登录页，主界面代码从没在云端跑过。之后的做法改为：整类问题清零，云端验证过再出包。
- 范围：只修兼容问题。不做“在模拟器里离线进入登录后界面”这条线（已放弃，登录后的界面只能在真机上验）。
- 分工：主导在 `wt_lead`（分支 wip/lead）；协作方在 `wt_gpt`（分支 wip/gpt，`gpt/STATUS.md` 有逐条记录和对应的云端请求名）。审查结论在 `wt_gpt\.ci\handoff\lead_review.md`、`lead_triage.md`（本地，不入库）。
- s8 = wip/lead `80b2401`，真机库 = build run 51634662646。出包前：缺失导出 0；对 iOS 16.5 SDK 强符号缺失 0；模拟器 5 组回归全过（run 51634666963 / 51634671197 / 51634675656 / 51634679948 / 51634684097）。
- 本轮主要改动：
  - **图表闪退**（`shim/ChartGuard.c`、`ChartPlaceholder.swift`）：LabeledSeriesChartView、ScatterChartView、StockWidgetChart、SiteTrafficAnalyticsChart 的 body 类型带参数包，iOS 16 运行时解不了类型名，一出现就闪退。启动后把这 4 个视图的 View 见证表里 Body、Body: View、body getter 三个槽换成占位视图（显示“此图表在 iOS 16 上无法显示”）。槽位下标从 `SwiftUI.View` 协议描述符算出，不写死。
  - **Observation 刷新桥**（`vendor/Observation/obs_support.c`、`shim/ObsDyn.swift`、`SwiftUIScene.swift`）：属性刷新只在 SwiftUI action 里做（pump）；窗口内容和根重建不碰图存储，直接送；pump 约 0.9 秒没取走就直接送并记日志，连续 3 批后只等 150 ms；后台线程里的读取按线程登记；根冷却期保留订阅并补一次尾刷新；自写回不再循环；根内容被 SwiftUI 推回初始值时，在 run loop 的 -1000 和 CA 提交前（1,999,999）各修一次。
  - **滚动**（`shim/Scroll.swift`）：贴边请求在内容、视口、边距变化后保持，用户接管即停；普通栈和懒加载栈内的行标识回写。
  - **ObjC / 安全网**：未知选择器只对标准 UIResponder 转发实现兜底；异常原因脱敏后进日志；WKWebsiteDataStore(forIdentifier:)、ASWebAuthenticationSession HTTPS 回调、Map 新构造器、Storefront 布局检查等。
  - **私有 UIScrollView 调用**（`shim/Private16.m`）：系统缺才补空实现；模拟器实测 16.4 本来就有。
- **已知限制**：
  - 6 个 `default.metallib` 是 Metal 3.2 / iOS 18 编的。iOS 16 上库能加载，但建渲染管线被拒（language version 3.2）。改版本标记无效（之后变成 10–30 秒后的 internal error）。App 自己有容错。`shim/Metal16.m` 只记日志，不改行为：语音背景、orbit 动画、头像特效不显示。
  - 延迟刷新不带调用方的显式动画事务（withAnimation 包住的 @Observable 改动直接跳到终值）。
  - Map 的标注、路线、选择、位置跟随不支持；ASWebAuthenticationSession 的 HTTPS 回调不会自动结束。
- **真机日志**：文件 App → 我的 iPhone → ChatGPT → `GPTCompat16.log`。先看：`chart guard: 4 of 4 chart views replaced`、`obs resolve …`、`obs stats …`（unmask_fail、root、drain_direct 是否增长）、`obs: no SwiftUI action took a refresh …`、`lazy window content N: host installed (k), content appeared m times`（m 跟着 k 增长 = 界面被重置过）、`metal: …`。
- 自测约定：`cc_selftest_<name>()`，`CC_SELFTEST=a,b`；输出 `<tmp>/cc_out/selftest_<name>.txt`，行首 `PASS ` / `FAIL `，末行 `DONE <name> pass=N fail=M`。全量清单见上面 5 个 run 的输入。

### 12/25 凌晨 s8 第二版（覆盖了云盘里的第一版）
- 第二次审查（3 个读者看 `8be358e` 快照）没有崩溃级问题，但滚动有一批行为回退。清单在 `wt_gpt\.ci\handoff\lead_review2.md`（本地，不入库），协作方逐条修前/修后的云端记录在 `gpt/STATUS.md`。
- s8 第二版 = wip/lead `73c5e85`（合入 wip/gpt `d3054e0`），真机库 = build run 51657930060。缺失导出 0；对 iOS 16.5 SDK 强符号缺失 0。模拟器 5 组回归全过：51657934552（22 组）/ 51657938702（21 组）/ 51657942812（6 组）/ 51657946810（7 组）/ 51657951248（直接启动）。
- 与第一版（`80b2401`）相比，包里只有 `libGPTCompat16.dylib` 和 `libswiftObservation.dylib` 两个文件不同。第一版本地留底：`D:\AI\chatgpt\ChatGPT_1.2026.328_ios16compat_s8_first_80b2401.ipa`、`dl_s8_first\`。
- 这一版改了什么：
  - **滚动定位只跟用户手势走**（`shim/Scroll.swift` 的 `CCPositionReader`）：初次布局和程序滚动都不回写绑定；只在用户拖动（含减速）期间位置变了才取样，取的是锚点处那一行（扣掉安全区/工具栏遮挡），不再一律取最上面一行。
  - 回到同一个界面不再重放上次的定位；`defaultScrollAnchor` 回来时用当前位置，不再跳回初始锚点。
  - 贴边保持：别的来源把列表滚离边缘后就放手，之后内容变高不再拉回。
  - `scrollTargetLayout()` 的栈结构不再随监听器有无而变（第一次 `scrollTo(id:)` 不再重建整张列表）；行用自己的 ID 类型打标签；带 `Section` 或固定节头的栈原样交还；条件分支的 `ForEach` 沿用它自己的 ID key path。
  - `viewAligned`：识别不出行的容器不做对齐；内容两端、比视口还大的行内部都可以停。
  - 可见行回调按探针真正所属的 UIScrollView 过滤，嵌套滚动不串台。
  - **Map**（`shim/G_MapView.swift`）：iOS 17 写法的 Map 现在真的画出地图（原来 body 是空的）。
  - **图表防护**（`shim/ChartGuard.c`）：改到 `UIApplicationDidFinishLaunchingNotification` 就装，早于第一个界面。
  - Observation：根重建的尾刷新在订阅释放或被另一次全窗重建覆盖后取消；后台线程新建 WebKit 存储被拒时只记一行日志。
- 没做 / 没验证：R2-SCR-11（长列表上的开销优化，只做了一部分）、R2-SCR-13（没有原生对照）；真实的滚动条拖动、点状态栏回顶、VoiceOver、iOS 16.6.1 真机行为都没验过。条件分支 `ForEach` 的路径依赖 iOS 16 的 `ForEach` 内部字段名，读不到就走原来的通用路径（不记日志）。栈本身的 `root` / `content` 字段读不到时才整个交还原容器，并在日志记一行 `scroll stack layout unavailable, using original container`。
- 真机日志多看两行：`[webstore] refused new off-main store`、`scroll stack layout unavailable, using original container`。

### 12/25 07:29 s8 第三版（覆盖了云盘里的第二版）
- 第三次审查（3 个读者 + 每部分 1 个反驳者，看 `0804f32..73c5e85`）：没有崩溃、没有卡死、没有自激循环。确认 1 个要修的滚动问题和几处小回退。清单在 `wt_gpt\.ci\handoff\lead_review3.md`，全部结果在 `D:\AI\chatgpt\scratch_p\review3_all.json`（本地，不入库）。
- s8 第三版 = wip/lead `b1cf719`，真机库 = build run 51675772625。缺失导出 0；对 iOS 16.5 SDK 强符号缺失 0。回归：`42692d8` 上 51672126161（22 组）/ 51672129838（21 组）/ 51672136941（7 组）/ 51672140810（启动）全过；`b1cf719`（只比 `42692d8` 多改一个模拟器测试文件）上 51675776218（独立宿主 8 组）/ 51675780037（启动）全过。51672133340 里 obs、rootloop 两个超时是那台机器卡顿（平时 0.3 秒的初始化用了 14 秒），重跑通过。
- 与第二版相比，包里仍只有 `libGPTCompat16.dylib`、`libswiftObservation.dylib` 不同。留底：`D:\AI\chatgpt\ChatGPT_1.2026.328_ios16compat_s8_second_73c5e85.ipa`、`dl_s8_second\`（第一版留底见上一节）。
- 这一版改了什么：
  - **带动画的 `scrollTo(edge:)` 不再丢掉贴边保持**（`Scroll.swift` 的 `Box.correct`）：原来动画第一帧就被当成“别人滚走了”，之后回复变长不再跟随。现在只有已经贴在边上的列表被滚离时才放手。
  - **同一个修饰符下换了新的 UIScrollView**：新视图会拿到当前位置（edge / id 都是）；回到同一个视图仍然什么都不重放。
  - **没人监听的 `scrollTargetLayout()` 栈原样不动**（`CCScrollTargets.body` 恢复 `!listeners.isEmpty`）。`ScrollPosition(edge:)` 实际是 `idType: Never`，没有监听器；这种列表和只带 paging / 自定义 behavior 的轮播，不再被套一层 AnyView 和逐行探针。代价：没带 id 类型的 position 第一次收到带 id 的请求时，列表会重建一次（R2-SCR-9，记为已知限制）。
  - 找不到滚动视图的探针不再每次刷新都把重试次数清零。
  - 行没有 App 自己的 id 时，按类型记一行日志：`scroll row has no app id (<类型>), jump by id unavailable`。
  - **整窗重建不再自己喂自己**（`obs_support.c`）：重建会让内容里的 onAppear / task 重跑，如果它们又写了触发重建的那个键，延迟重建会无限循环（每 3 秒 3 次）。现在紧跟着自己那次延迟重建开始的一波写入，不再挂下一次延迟重建。另加总闸：5 秒内最多 20 次整窗重建，超过的跳过并记日志 `obs: 20 whole-window rebuilds in N s, the next ones are skipped`。修前/修后对比：run 51671779840（修前：armed=1、400 次）/ 51671783847（修后：5 次后停、20 次封顶）。自测 `rootloop`、`rootstorm`。
- 第三次审查里没修、记为已知限制的：
  - 条件分支的行（`if/else`、body 是条件的行结构体）放在 TupleView 里时，iOS 16 会抹掉行 id，`scrollTo(id:)` 跳不过去（ROW-4，旧问题；这版只加了上面那行日志，真机日志里出现再处理）。
  - 有监听器的列表，每个元素一个 AnyView，SwiftUI 可能要逐个访问元素（ROW-1，没在长列表上量过）；每个已加载行有 3 个 KVO 观察，每帧量一次（ROW-2）。
  - `defaultScrollAnchor(.bottom)`：手指按在列表上不动时来了新内容会脱钩（POS-5）；离开窗口期间几何变了，回来后不再贴底（POS-3）。
  - viewAligned 对齐后，scrollPosition 绑定可能差一行（ROW-3）。
  - iOS 16 的 Map 挂上去时会自己写一次 position 绑定（MISC-1）；automatic / userLocation 位置给的是世界地图（MISC-4）。
  - 上面那个“不再挂下一次延迟重建”的规则，对根层读的、连续写入的键，最后一个值可能要等下一次写入才显示（只有 `obs stats` 的 root > 0 时才相关；模拟器所有记录里 root 都是 0）。
- 真机日志再多看两行：`scroll row has no app id`、`obs: 20 whole-window rebuilds`。
- main 还是 `0559091`，等真机反馈后再把 wip/lead 合进去。

### 12/25 16:11 s9（新文件名，s8 第三版仍留在云盘）
- s9 = wip/lead `c8e82fb`，真机库 = build run 51741584602。**这次 5 个 App 二进制也重新打了补丁**（`D:\AI\chatgpt\out_s9\*.patched`，各只改 1 字节的绑定；旧表能逐字节复现 `compat16\out`）。打包命令：`make_ipa.ps1 -Tag s9 -Dl D:\AI\chatgpt\dl_s9\iphoneos -Patched D:\AI\chatgpt\out_s9`。
- 回归（都在 `c8e82fb`）：a 51741643276（22 组）、b 51741628867（21 组）、d 51741657985、f 51741599125（新自测 16 组）、不带调试启动 51741613283、独立宿主 51741687923（8 组）全过。独立宿主另一次 51741672964 的 obs / rootcancel 超时是测试宿主里系统第一次本地化查询偶尔要 11–26 秒（平时 0.3 秒，stderr 里 `obs start` 到 `CFBundleDevelopmentRegion` 警告之间），与代码无关；普通启动 51741702359 是那台机器没建出模拟器。
- **真机风险审计**（8 个方向，每条有第二人反驳，结果在 `scratch_p\audit_all.json`）后改的：
  - `swift_task_isCurrentExecutor` 不再靠 dyld interpose：`data/genuine_*.tsv` 各加一行，App 二进制直接强绑定到兼容库导出的同名函数（`shim/ConcurrencyCompat.c`，写法同 `swift_getAssociatedTypeWitness`）。原因：真机 dyld 只有签名策略允许时才应用 interpose 表，不允许时没有任何提示，而启动 4 秒内就会用到这个兜底。`tools/build.sh` 加了导出检查。
  - 钥匙串（`shim/KeychainCompat.c`，仍是 interpose）：先原样调用，只有系统回 -34018 才去掉分组重试。真机保留原权限时就是直通，能读到旧版 App 存的登录状态。如果上一个包在真机上 interpose 生效并登录过，这版可能要重新登录一次。
  - `shim/SwiftUIScene.swift`：整窗内容没装上时，日志写出根控制器类型（`lazy window content N: not installed, root controller …`）。
  - 整窗重建总闸按“真正的重建”计数，不按请求数（一批 20 个键以前会误触发）。
  - 地图：系统把 App 给的区域按视图比例放宽后回写的那一次不再传给 App（`G_MapView.swift` `isFit`）。
  - `tools/sim_run.sh`：extra 里给 `CC_BARE=1` 就不带 SwiftUI 调试模式、无障碍自动化、点击和界面导出启动（真机就是这样）。以前所有 App 启动都带这些。
  - 新自测 `traits`：聊天页 viewDidLoad 里 `UITraitCollection(mutations:)` 的整段（s7 真机崩在它中间，后半段以前没跑过）。
- **GPT 第 5 轮（滚动，wip/gpt `a564e53`）**：底部静止触摸期间来新内容，松手后继续跟随；离窗期间内容变了，回来仍贴边；viewAligned 对齐后绑定指向对齐的行；列表静止时不重复逐行测量。条件行按 id 跳转没有稳妥做法，没动。独立复查只有一条小的（行在偏移/尺寸都不变时被挤动，可见性可能晚一拍）。
- **GPT 第 6 轮（登录后会碰到的近似实现，wip/gpt `dd60539`）**：修了 13 项，完整排序清单（fixed / left）在 `wt_gpt\gpt\STATUS.md` “R5 日常聊天兼容性审计”。主要：`ForEach(subviews:/sections:)` 拆静态子项和分节、containerValue、动态标签页按 App 的键路径区分页、URL 宽松解析只修裸 %、条件无障碍修饰符、文本菜单配置、相对时间大小写、自定义输入框选区高亮、手势位置。
  - 复查后我改回 / 调整的：`containerRelativeFrame` **保持自然尺寸**（按滚动视图尺寸计算的实现留着但不启用：iOS 16 的 ScrollView 交叉轴跟内容走，量出来的尺寸会反过来喂自己，懒加载行每次复用还会晚一帧变尺寸；自测走 `ccContainerRelativeFrame`）；nil 的分节页眉 / 页脚算空；同一样式重复写 traitOverrides 仍会应用；标签页 id 重复时退回按位置。
- 真机日志新增要看的行：
  - `executor check: bound to the compat library, system entry found`（必须有；`missing` 就有问题）
  - `keychain: calls pass through unchanged`（interpose 生效且权限在）/ `keychain: access group not allowed here`（权限不在）/ 两行都没有（真机没应用 interpose，行为与旧版一致）
  - `lazy window content N: host installed (k)`；没有它而有 `not installed, root controller …` = 私有名字对不上
  - `missing selector …`（兜底接住的缺失方法，逐条补）、`obs stats … root=`、`obs: 20 whole-window rebuilds`
- 审计里记下、没改的：兜底网第一次上真机（缺方法返回 0 而不是崩，结构体返回值不填）；UIUpdateLink 替身每帧都跑；真机启动本身就要约 6 秒；推送 / CarPlay / 后台启动路径没验过；Observation 桥依赖的私有 AttributeGraph 行为只在 16.4 模拟器上证过。
- main 还是 `0559091`。
- 16:25 补充：沿 s7 崩溃点往后做了静态追踪（聊天页 `MessagesViewController` 的 viewDidLoad `+0x5c542f8..0x5c549b8`、其余生命周期方法、两处 UIUpdateLink、特征相关调用；脚本在 `scratch_p\audit\next_*`）。没有找到下一个会崩的点：用到的选择器 iOS 16 都有或已补，弱绑定为 NULL 的几个新符号都在 iOS 26 可用性判断后面。没覆盖：间接调用、稍后才跑的闭包。记下两条行为限制：(1) `registerForTraitChanges` 的回调只从 `traitCollectionDidChange:` 和 `setOverrideUserInterfaceStyle:` 两个钩子发，系统切深色 / 改字号时普通 UIView 上的回调可能不触发（聊天控制器自己那几个应该会触发）；(2) App 自定义的 trait 在 iOS 16 不向下传，也不和 SwiftUI 环境互通，读的一方拿到默认值（14 个自定义 trait 里 13 个是这种，含会话样式类的）。

### 12/25 19:55 s10（真机 s9 反馈后的修复）
- 真机 s9：能登录、进主界面；发消息、进 Codex 闪退。日志 `scratch_p\s9logs\GPTCompat16.log.txt`：`fatal signal=5 pc=ChatGPT+0x88517c` 和 `+0x409b838`（两处同因）。启动、钥匙串直通、executor 绑定都正常。
- **根因**：App 用 iOS 26 SDK 编译，`SwiftUI.Section` 的构造被内联进 App：`if #available(iOS 26) { Section.create(...) } else { unsafeBitCast((header, content, footer, Binding<Bool>?), to: Section.self) }`。iOS 16 的 Section 没有 isExpanded 字段（实测 64 字节对 81），unsafeBitCast 的等长检查失败 → brk。全 App 所有 Section（138+ 处）都中。模拟器没登录走不到任何 Section，所以之前没发现。
- **修法**：App 眼里的 Section 换成兼容库的 `CCSection`（`shim/Section17.swift`，四字段，布局等于那个元组），`data/genuine_CGF.tsv` 加 4 行（Mn、Ma、View 的 Mc、init(header:content:)）、`genuine_XPLAT.tsv` 加 1 行（Mn），`data/report_*.txt` 重新生成（CI 靠 report 生成别名）。**CGF、XPLAT 必须重新打补丁**：`D:\AI\chatgpt\out_s10`。
- **坑（云端自测抓到）**：兼容库用系统类型的符号名导出别名后，库内自己对 `SwiftUI.Section` 的引用在链接时也会绑到别名（即替身），造成 body 无限递归。所以 **libGPTCompat16 里不能出现 SwiftUI.Section**：真正的 Section 在 `libswiftSynchronization` 里构造（`vendor/Synchronization/SystemSection.swift`，`cc_real_section`，用 `@_silgen_name` 跨库调用，返回 AnyView）；`tools/build.sh` 加了两道检查（pass0 不得引用 `7SwiftUI7SectionV`；四个名字必须是别名）。以后给任何“iOS 16 已有的系统类型”做替身都要这样处理。
- isExpanded 被忽略（分区始终展开）。
- s10 = wip/lead `af8898d`，build 51770714004，`dl_s10`。回归：a 51770775293、b 51770757813、c 51770806004、d 51770791170、不带调试启动 51770740838 全过；新自测组 51770726313 里 15 组过（`sectionLayout standIn=81 tuple=81 system=64`、`sectionCast`），剩下那条“rowreview”是我写错了测试名（实际叫 rowalign / rowidentity，在 a 组里过了，其中用替身 Section 渲染了带吸顶页眉的列表）。
- 同类扫描（`scratch_p\audit\s10_*`）：全二进制 1700 多处带大小检查的转换，只有 Section 有问题；ForEach 的回退是 ForEach→ForEach（只换 Content），LazyState 对的是我们自己的 CCLazyState，TimelineView.Context 两边同型。弱空符号：查到的调用都在 iOS 26 判断后面；有一批只经数据指针引用的 iOS 26 设计接口（glassEffect、safeAreaBar、contentMargins 的新重载等，CGF 0x8f8f2c8、0x8f9f7bc、0x4c616a4、0x76bd3f8 一带）没追到判断位置，未证实安全。XPLAT 没做这一项。
- 真机日志新行：`section stand-in in use: layout ok, system 64 app 81`（第一次渲染 Section 时）。

## s11 (2026-12-25 22:xx KST) — lag fixes + crash diagnostics; Codex crash NOT fixed

Device feedback on s10: chat works; opening Codex crashes; app sluggish overall.

- Codex crash (s10): SIGBUS, pc in libswiftCore metadata pool, `_swift_release_dealloc` <- SwiftUI+0x29aa4 <- SwiftUI+0x3661c x3
  <- `AG::Node::destroy` <- `AGGraphInvalidate` <- SwiftUI <- UIView layout. x0 = 0x155038008 (not an object; first word is a
  metadata-pool pointer). Record: scratch_p/s10logs/ChatGPT-2026-12-25-201234.ips. No app or compat frame on the stack.
- Ruled out by static analysis (medium confidence): the Observation bridge's 4-byte writes; CCSection value witnesses and
  ownership at the Codex/chat sites; all 22 @frozen stand-in layouts; no exported stand-in is used only by Codex code.
- Not reproduced in the simulator: self-test `sectionmenu` (CCSection in toolbar Menu / Menu / contextMenu, menus presented,
  flipped, torn down) passes with the current stand-in.
- Parked, untested: CCSection as a primitive view forwarding to the real Section (scratch_p/section_primitive.patch).
- s11 therefore ships: (1) lag fixes (per-key-path buckets in obs_support.c, cached root content, O(1) repair fast path,
  shared window box, passive UIUpdateLink, cheaper render walk, `perf 10s` log line); (2) fatal-signal log with `fatal frames`,
  `fatal regs`, `fatal regs2`, `fatal mem x0`, `fatal type` (names of Swift value types found in registers / frames).
  Next step: read `fatal type` lines from the device log after one Codex crash.
- Cloud: build 51783731345 ok; a/b/d/bare pass on 4b5481f; a-f pass on 0de153e (lag fixes); sectionmenu pass.
- IPA: ChatGPT_1.2026.328_ios16compat_s11.ipa, 178,900,506 B, sha256 0846557ac9618dbc, dl_s11/gptcompat16/iphoneos + out_s10.
- Note: iOS may keep a prewarmed process with the previous build's code; swipe the app away after installing.

## s12 (2026-12-26 KST, branch wip/lag) — lag diagnostics and back-pressure, Tab descriptor rebind; no IPA yet

Everything below is verified in the iOS 16.4 simulator only. No device build was packaged from this branch.

- **listSectionSpacing rebind** (from wip/lead `074c1b2`): the app's call of `View.listSectionSpacing` was bound to iOS 16
  SwiftUI, whose function of that name returns something else than the SDK's inlinable body the app expects (the key path
  word stayed unset and was released when the Codex home list value was destroyed). `data/genuine_CGF.tsv` row, answered by
  the compat library. Self-test `listspacing`. This is the candidate cause of the s10/s11 Codex crash; unconfirmed on device.
- **Push diagnostics** (from wip/lead `2402f43`, `shim/Push16.m`, self-test `push` in `shim/T_Push.m`): passive only. Log
  lines `push: app hooks …`, `push: center hooks …`, `push: adaptor hooks …`, `push: aps-environment=…`,
  `push: authorization=…`, `push: token length=N` / `push: failure domain=… code=…`, `push: delivered total=… remote=…`,
  `push: summary register=… unregister=… token=… failure=… remote=…`. No registration or authorization call is made by us.
- **Back-pressure** (`vendor/Observation/obs_support.c`, switch `GPTCompat16ObsBackpressure` / `CC_OBS_BACKPRESSURE`, default
  on, shown as `backpressure=1` in the `obs resolve` line): the render after a refresh is timed (from the hosting-view walk to
  the end of that run-loop pass, or from the refresh to the end of its pass, whichever is longer). After a render of one
  frame (16 ms) or more, the next refresh is not requested before render end + min(cost, 100 ms); a refresh is never held
  longer than 350 ms in total; cheaper renders cause no wait. Nothing is dropped: writes join the held batch. Window and
  root entries are never held.
  - Fix in this round: with several hot properties every pass has a walk and a refresh, and the timed render never ended
    (nothing measured, nothing held — the s11 device shape of 1.13 refreshes per pass). The render now ends with the pass of
    its walk and the later refresh's render is timed next (`bp_walked`). Self-test `obspressure` case `multi.*` (three models,
    three 20 ms bodies, one write at the end of every pass): fails before the fix (run 51819904265: timed=1 held=0, 66
    evaluations back to back), passes after (run 51819946156: timed=14 held=12, median idle 1.07 x the render).
- **Single evaluation**: the first forced update of a body evaluates it once (was twice). Self-test `obsqueue` (`self runs=1`).
- **Counters** (`_cc_obs_perf2`, two extra lines every 10 s, at most 240 perf lines per launch):
  `perf 10s mut=… hit=… main=… body=… lay=… link=… self=… new=… once=… held=… held_ms=… rend=… rend_ms=… rend_max=… direct=… bp=…`
  and `perf 10s top <Type.property>:<hits> …`.
  - `mut` all observed writes, `hit` writes that had a reader; `main` / `body` / `lay` / `link` count hits only: on the main
    thread, during a body evaluation, between a walk and the end of its pass, inside a passive UIUpdateLink handler.
  - `held` / `held_ms` refreshes postponed by back-pressure and for how long; `rend` / `rend_ms` / `rend_max` timed renders.
  - Reading it: a still screen with `drain>0` in the first perf line means something keeps writing; `lay` or `link` close to
    `hit` names the source; `top` names the properties (`kp<hash>` when no name was available; hashes differ per launch).
    `held=0 rend=0` under load would mean back-pressure is not engaging.
  - `link` was never non-zero in the simulator (no passive link runs there): compiled, not exercised.
- **Log file**: the launch line ends with `lib=<commit> <build time> obs=<commit> <build time>` (both libraries; `obs=?` = an
  old Observation library). When the build tag (`GPTCompat16Build`) differs from the last `launch build=` in the file, the
  old file is renamed to `GPTCompat16.prev.log` (an older prev.log is overwritten) and a new one is started. Self-test `logtag`.
- **Tab descriptor rebind**: ChatGPT.framework took the opaque type descriptor of `Tab._identifiedView`
  (`_$s7SwiftUI3TabVAASHRzAA4ViewR_AaDR0_rlE011_identifiedD0QrvpQOMQ`) from iOS 16 SwiftUI (which exports that name for its
  own SPI Tab) while the values come from the stand-in `CCTab`. Used by the two-tab Health sync diagnostics screen. One row in
  `data/genuine_CGF.tsv`, `data/report_CGF.txt` regenerated; `tools/aliases.py` pairs it with the stand-in's descriptor without
  changes (device build: exported, not in `missing_data.txt`, no trap stub). **ChatGPT.framework must be patched again** before
  the next IPA (one more weak bind; the s10 patched binary still has the system bind). Self-test `tabdescriptor` (the name is
  this library's descriptor, resolves to the getter's type, a two-tab TabView mounts, switches, is torn down).
- `Color.mix(with:by:in:)`: the app passes a system `Gradient.ColorSpace` to an implementation typed with the stand-in; the
  parameter is never read (comment in `shim/Batch5.swift`). Exported name unchanged.
- Audit and review records (local): `scratch_p\s12\wf_lag_split.json`, `scratch_p\s12\split\`, `scratch_p\s12\splitverify\`.
- Cloud, all on `e76ccfd` (code; later commits change this file only), taps=none, artifacts in `scratch_p\s12\final_ci\<run>`:
  build 51821964762 (missing exports 0); a 51821967966 (22); b 51821971026 (20 + safety); c 51821974003 (8; attempt 2,
  attempt 1: `trailing` timed out with the main thread blocked 3.8 s, drain=0); d 51821977176 (6); bare launch 51821980336;
  f 51821983550 (15); g 51821986798 (6: sectionmenu, listspacing, push, obspressure, logtag, tabdescriptor; attempt 2,
  attempt 1: the first menu presentation of `sectionmenu` took 64 s on that machine, everything after it was normal).
  Logged-out app runs a / b / bare: launch line carries lib= and obs=, no fatal line, push hooks installed.
- Open, test host only: `tabrows` as a later test of the standalone host sometimes blocks the main thread for seconds while
  its window mounts (5.4 / 8.3 / 31.8 s in one pass, drain=0), then all its timed checks fire at once and three fail. Seen
  after `tabdescriptor` (51820475524, 51827271041) and after `listspacing` without it (51828937672); passes alone
  (51827264447, and 51826022583 on `a5209f8`), after `tabs` (51827267694), after `tabdescriptor` (51828934200) and in the
  app-process group b. `tabrows` had not been run in the host before; cause not identified. Keep it in group b.
- Not proven: any of this on iOS 16.6.1; whether back-pressure removes the lag (it only spaces refreshes; the cause is to
  be read from the `perf 10s mut` / `top` lines of the next device log); the real two-install sequence of the log rename.

## s13（2026-12-26 KST，wip/gpt）Codex 输入焦点

**真机结论待定。** iPhone XS Max / iOS 16.6.1 上，s12 每次新进 Codex 点输入框无键盘，切回桌面再回来恢复，普通聊天正常。没有这次的设备日志。以下证据来自 iOS 16.4 独立宿主，自测直接执行占位文字的轻点回调，没有走应用内的触摸命中或登录后界面。

### 已复现并修复的兼容性问题

- `shim/SwiftUIView.swift` 的 `onChange(of:initial:)` 旧实现把 iOS 17 的回调直接交给 iOS 16 的 `onChange(of:perform:)`。后者使用变化前的闭包。新实现让被观察的值携带对应回调，判等只比较值，从旧闭包取旧值，从本次投递取新值和回调。两种重载共享这条路径。首次出现仍从 `onAppear` 触发一次，传入相同的两个值。
- `shim/T_OnChange17.swift` 同输入对照，修前 `aee3d7f` / 51896169358 为 16/27，修后 `4d78e90` / 51896342041 为 27/27。0 → 1 时捕获的 a 从 0 纠正到 1。测试屏幕的无参数闭包曾在键盘状态变成 true 时错误清焦，修后保持。使用新值参数的对照组修前就通过。两次 `codexfocus` 均为 35/35，故不能据此认定真机根因。
- 历史 51891907949 实际跑的是 g 组，唯一失败为 `obspressure` 的 deadline。前三项 spaced / held / final 已通过，耗时 10,195 ms，日志中相邻主线程最长单轮分别 3,512 / 3,822 ms。该次未跑完后续断言。保留原限时与断言。

### 复现范围和取舍

- `shim/T_CodexFocus.swift` 的旧版 `a3efee1` 三组各 35/35。51891049672 为默认，51892087813 关闭背压，51892097232 关闭首次单次求值。首次、重进、延迟投递、并发写入都实际获得焦点。原检查点只等 0.5 秒，曾在窗口拆除时才收到 didShow，不能把之前的 willShow 当作键盘已显示。
- 复核 `0x31b8e04`、`0x31b8eb0` 和 `0x31b8ecc` 后按两个绑定的偏移 0x6c、0x70 建模，第二个观察 isComposing。第三个 Bool 在 draft worktree progress 比较附近，其完整条件及两个 publisher 仍是假设。复核 `0x3118fb8` 后为常驻输入框增加稳定的 `ObjectIdentifier?` 和占位覆盖层，保留兼容层动画和事务、异步单次请求、同值跳过通知、LazyState 和 scenePhase。新增外部预建绑定、同值连点、主动结束编辑的阳性对照。检查拆窗前的 didShow 和屏幕内键盘高度。
- `shim/T_ObsOnce.swift` 历史 51890407584、51891674900 均为 63/63。Binding 初始化可能立即调用 getter，因此将额外的 Bool 绑定放在所有 body 外创建，只有 representable 的 updateUIView 使用 wrappedValue，单独投递首写并取首次强制更新和单次求值的计数差。
- `vendor/Observation/obs_support.c` 不改设备上的 `force_body` 或背压逻辑，`CC_OBS_ONCE` 仅在模拟器编译。未加定时强制刷新。一次注册读取不能证明某个子视图是否需要更新，超时也不能区分已卸载、已主动清焦和真正漏刷。没有证据证明额外求值无副作用。兼容层不代应用请求焦点或重写状态。

### 最终代码和证据

- 最终代码 `3e94771`，build.yml **51898727447**。758 个 F/A 目标全部有实现，桩、缺失导出、设备自测入口均为 0。`missing_data.txt` 的 238 项与 s12 build 51821964762 完全相同。`data/*.tsv` 和 `data/report_*.txt` 没有变化。沿用 **s12** 的应用补丁，替换本次构建的兼容库和 Observation 库。未制作或部署 IPA。
- h 组 **51898904640**，`obsonce` 65/65、`onchange17` 27/27、`codexfocus` 46/46。隔离首写的 first=1、once=1、calls=1、seen=1。五种场景在挂载期间均只有一次成功的 become，willShow=1、didShow=1，屏幕内高度 336 pt。首次写到 updateUIView 5.8 ms，到异步块 19.9 ms，become 返回时已经 2,134.5 ms，主线程恢复后 2,144.8 ms 才采到第一响应者。自测在轮询时先看是否成功再检查超时，不能据此保证 2 秒内完成。其他四种场景的 become 在 16.2–69.1 ms 返回。预建绑定的第二次等值写入无通知，主动把 isComposing 改为 false 后只清焦一次，日志能区分两种写入来源。
- 先前 51897184012 和 51897673890 在独立 UIKit 宿主的第一个 SwiftUI 图创建前构造 Binding，getter 经 Observation 访问 AttributeGraph 时崩溃（+0x2614c）。参照 `T_ObsDefects.swift` 的 rootloop 先加载一个无读者的 UIHostingController，再于 body 外构造 Binding。没有改变生产刷新行为。这是宿主初始化限制，未证明图创建前的任意 Observation 读取安全。
- 最终版对照，51902363861 关闭首次单次求值、51902731856 关闭背压，`codexfocus` 均为 46/46。首次强制更新 5 个属性，单次求值计数在默认、关闭单次求值、关闭背压三种配置下依次为 5、0、5。三次共 15 个场景全部在拆窗前收到 didShow，键盘高度均为 336 pt。
- 设备诊断涉及 `shim/FocusDiag.m`、`shim/SwiftUIView.swift`、`vendor/Observation/ObservationRegistrar.swift`、`vendor/Observation/obs_support.c`。首次测试原诊断 51896184759 为 53/53，去除文本长度读取和触点坐标日志、增加来源和封顶测试后的 51897876957 为 55/55。两个模拟器测试文件仍有 Swift 5 模式下的 Sendable 警告，未进入设备库。

### 回归边界

所有请求都通过本地中继，sim.yml 均为 `taps=none`，同时最多 3 个。以下各行不跨组累加。最终代码的设备构建先于这些模拟器请求。

| 项目 | run | 结果 |
|---|---|---|
| c · 独立宿主 | 51899020180 | 8 组 60/60。含 obsqueue、trailing、rootloop、rootstorm。 |
| d · 独立宿主 | 51899354121 | 6 组和 safety 共 85/85。 |
| g · 独立宿主 | 51900063357 | **97/98**。只有 obspressure.burst 失败，见下。 |
| h · 独立宿主 | 51898904640 | 3 组 138/138。 |
| h · 诊断专用进程 | 51900312085 | focusdiag 55/55。99 个模拟事件全部原样转发，400 条事件、7 条上限提示和 1 条安装行。故意耗尽次数，单独运行。 |

- g 的 burst 要求最后显示 180 且延后不超过两次。实际 180、延后 3 次共 173 ms。cheap 的 12 次写入全到且没有延后，multi 三项全过。上个代码版本 `210bc2e` 的 51898042874 g 为 98/98，burst 延后 0 次。这两版仅 `T_ObsOnce.swift`、`T_CodexFocus.swift` 不同，g 没有执行它们。两次相邻 perf 统计中 walk_max_ms 分别为 14.59 和 0.19。不能据此确定因果，保留原断言和失败记录。s12 只记载了 sectionmenu / trailing 超时，本次 burst 断言失败不在允许重跑的范围内。
- 复核 `scratch_p/s12/finalreview_evidence/log_*.txt` 后确认 c、d、g 的用例、顺序和 extra 与 s12 相同，d 的 wait/dump_at 为原始 109/103 秒。c 和 g 本轮分别用了 125/119、131/125 秒，原始值分别为 133/127、130/120 秒。独立宿主不执行应用 UI dump，两组都有完整的 DONE。没有按原秒数复验。
- **应用进程回归未放行。** a、b、bare、f 需要启动真实应用。`tools/sim_run.sh` 的应用路径没有启动前断网保证。之前独立宿主 51810964187 的 sandbox_init 报缺 libsandbox.1.dylib，outboundDenied=0。本轮没有得到中继隔离确认或临时限制 CI 出站的授权，未启动应用，未尝试登录或访问厂商。下面仅为独立宿主补充证据，不能替代应用进程回归。

按 s9 记录的首次本地化停顿和独立宿主首帧超时，每组补充测试仅按相同参数复验一次。表中为实际输出的通过和失败数，超时后未执行的断言不计。复验仍有失败，不能将这些结果全部归因于机器负载。

| 独立宿主补充范围 | 首次 | 复验 |
|---|---|---|
| a 的 19/22 组，缺 sceneprompt、chart、metal16，scene 未切后台 | 51901682833，121 通过、4 失败。lazyread、obs、renderread、scroll 超时。 | 51903495151，133 通过、6 失败。obs 耗时 53.234 秒，scroll 超时。obssheet 首次未挂载，更新及标签仍为 0，预期 3，随后超时。 |
| b 的 20 组及 safety | 51900693666，222 通过、1 失败。obs 耗时 48.592 秒。 | 51903174743，249 通过、2 失败。obs 36/36，obsnav 耗时 10.020 秒，targets.first 得到空数组，预期 [0, 1, 2, 3]。第二次定位通过。 |
| f 的 15 组 | 51901145006，132 通过、1 失败。scrollsettle 在首项检查前耗时 10.705 秒。 | 51903806342，134 通过、1 失败。scrollsettle 7/7，tabreplacement 在首项检查前耗时 32.572 秒，上限 8 秒。 |

### 真机验证和日志判读

1. 安装后划掉旧进程再打开，确认 `GPTCompat16.log` 的 launch 行里 `lib=` 和 `obs=` 对应本次构建。先新进 Codex，静置约 3 秒，轻点一次底部输入框，再等 3 秒。若无键盘，返回桌面再切回，记录是否恢复。退出 Codex 重新进入复测，再对照普通聊天。无需输入内容。
2. 在“文件 → 我的 iPhone → ChatGPT → GPTCompat16.log”里从 `focus: hooks` 开始，按 `t=` 毫秒和 `#` 序号看这一段。序号在调用前分配，返回行可能晚于嵌套通知。目标输入框的 `dlg=` 含 `CodexRemoteComposerTextView`，普通聊天可能使用同一 UITextView 类。
3. `write=chatFieldIsFocused source=other readers=1` 表示焦点属性发生了可观察写入且有读者排队，不保证已执行 updateUIView。若随后 `tap-no-keyboard` 中 `become=+0` 且无目标 become 行，优先查绑定、刷新或异步条件。readers=0 表示本次没有排入读者，可能已合并。第二次等值点击可以没有新写入。连第一次写入都没有时，需查手势、同值、其他焦点源或名称不可用。
4. `become ... ret=0` 看 `shouldBegin ... answer=`、win/key、edit、app、window 和 scene。返回 1 且 first=1 却没有有效的 `keyboard didShow` 时，核对结束帧、是否立即 hide、resign 或 editing end，并比较重新激活前后。只有 willShow 不表示键盘已显示。
5. 若同一段中出现第二次 `write=chatFieldIsFocused source=onChange`，结合首次请求、后续 resign / editing end 判断是否由兼容回调同步清焦。source=initial 为初始回调，other 只表示在同步回调之外。记录不读取焦点值，异步写入不沿用来源，`composerBoolUnknown` 表示运行时不能识别属性名，不能单凭它认定清焦。
6. `shim/FocusDiag.m` 观察原调用及通知。单进程上限 400 条事件，另有安装行和各类一次上限提示。单击后 1.5 秒仍未收到 didShow 才查找输入框，查找间隔至少 3 秒，最多查 6,000 个视图，每个连续相同输入框最多 3 张快照。快照是按时间关联，计数覆盖整个进程，不能证明手势命中目标。没有读取输入内容、文本长度或记录触点坐标。诊断没有主动切换窗口、调用响应者或改写应用状态。

## profiles

多应用入口由中继 196_profiles 推送到 `7e34eab`，操作方法见 [gpt/PROFILES_READY.md](gpt/PROFILES_READY.md)。`apps/<app>/app.env` 定义包目录、可执行文件、bundle ID、原包标签、目标相对路径，可选 VERSION 检查版本。原 data 的 17 个文件平移到 apps/chatgpt328/data，内容与 9a9b704 按 LF 比较相同。新增应用各自维护 genuine、relocated 和 report，ObjC 清单也按应用选择。

默认 `APP=chatgpt328`。工作流输入 `app`、PowerShell 的 `-App` 和本地环境变量 APP 对应同一个配置。每次 build 都用全部 `apps/*/data/report_*.txt` 并集生成别名及桩。sim 和 ref 按选定配置取得 orig.ipa 和目标，独立宿主不取原包。328 的旧调用 `./tools/make_ipa.ps1 -Tag s13 -Dl <dir> -Patched <dir>` 仍适用，已有同名输出不会覆盖。Claude 的配置和验证由 JOB B 负责，以下结果仅涵盖本分支列出的应用。

### 只迁移配置时的 328 回归

`971e2bb` 的设备构建 51914869544 与 51898727447 的 iphoneos/exported.txt 集合完全相同，共 4,532 个。758 个函数与异步指针全部有实现，两次均无桩、无缺失导出，238 个 NULL 名称也完全相同。328 以更新后的 patch_bin 重做后，MAIN、CGF、XPLAT、EXP、FIN 的 SHA-256 逐件与 out_s12 相同。保留已提交的原始报告，重做报告的三处历史分类差异见 [导入说明](docs/imports342.md)。

| 328 独立宿主 | run | 通过断言 |
|---|---:|---:|
| c | 51914886321 | 60/60 |
| d（含 safety） | 51914902981 | 85/85 |
| g | 51915067594 | 98/98 |
| h | 51915977232 | 138/138 |

## 342

原包标签 `chatgpt-1.2026.342`，配置 `APP=chatgpt342`。从本版原始缺项和实际导入重新决定 23 处强制改绑和 2 处迁移到 libswiftDarwin。五个补丁共回读 21,199 条导入，有 530 条迁移、10 处 Executor 见证改指、4 处数组存储改名。补齐 PaperKit 缺库规则。五件均清除 SG_READ_ONLY，最低系统 16.0。15,567 条系统绑定通过 16.5 tbd 核对。三个未按符号引用的库在本地缺 tbd，详见 [生成与回读](docs/imports342.md)。

- [逐符号清单](docs/symbols342.tsv) 的 251 项中，22 项复用已有实现，73 项补充实现，2 项迁移，154 项保留弱空。另列 XPLAT 按钮位和两个 Swift 弱 TL。未补齐前的 51916294759 编译日志显示 818 个 F/A 中有 48 个桩，22 项复用均可在原别名中找到。该次宿主未能启动，没有运行时断言。51917258789 和 51917286511 因 Shape 协议要求编译失败，改为复用 CCSizedShape 后设备构建 51917444537 通过。
- [Swift 同名类型与 s8 至 s13 逐项证据](docs/split342.md) 覆盖 8,899 个去重的系统 Swift 名称。未在系统签名中找到被替换的 383 种类型。Section init、Tab._identifiedView 描述符、listSectionSpacing 六处调用、关联见证、图表目标和 onChange 等按 342 的位置复核。静态匹配无法证明所有间接传递、布局、焦点和运行时改写都正确。
- [媒体分支证据](docs/media342.md) 和 [ObjC 对照](docs/objc_gap.md) 记录了版本判断、接收者和局限。51916443566 扫描 179 个框架。16.4 与 18.6 各查询 15,205 项。保留弱空的判断只覆盖已追踪入口。16 无 Vision 前景分割引擎，按调用方处理的空结果降级。文本使用系统绘制，旧调色板和无障碍快照功能有限。未证明新版媒体常量能驱动 16 上的相同编解码行为。

### 342 独立验证

- 51917461120 在独立宿主排除 Picker 与无障碍补丁，objc342 有 1 项通过、9 项失败。51917476886 启用实现后，同一测试进入更多分支，19/19 通过，ui342 14/14、vision342 9/9。该轮整体失败，std342 为 8/9，取消后仍接收任务，日志为 `rejected=false count=10`。
- 51917672577 的 objc 与 objc342 合计 54/54。核查 988/988 方法、35/35 类，17 个强导入类均解析，18 个弱类仍缺。292 项必查方法中 262 个替代、9 个系统、1 个动态、20 个已审查 GAP。严格 verify 仍以 1 退出。未审查 GAP 和 ABI 错误为 0，210 个替代方法有编码并匹配，另 52 个无参考。候选接收者和范围见 [ObjC 说明](docs/objc_gap.md)。
- 51918392946 设备构建通过。修订前的独立宿主 c 51918700196 为 60/60，d 51918847426 为 85/85。随后给非抛出式 withDiscardingTaskGroup 加同步取消处理，覆盖提交和等待子任务的区间。51919446917 在原断言上记录 `rejected=true count=9`，新增普通 TaskGroup.cancelAll 对照也拒绝提交。std342 10/10、objc342 19/19、ui342 14/14、vision342 9/9，合计 52/52。此项证明所测路径的行为变化，无法确定系统运行库内部原因。
- 设备库取 `928cda5` 的 **51919067458**。328 与 342 并集 818 个 F/A，0 桩、0 缺失导出。共 4,830 个导出，51898727447 的旧导出全部保留。342 有 811 个 F/A、782 个 D，相对 328 多出 60 个 F/A 和 102 个 D。304 个空数据槽包含原 238 个和新增 66 个弱项，保留的 37 个强描述符仍为空。用 gpt/check_exports.py 与 gpt/check_342.py --baseline 核验，并在本地对三套设备库的强系统导入检查 16.5 tbd，未发现缺失。此后测试提交中代码与该设备构建相同，仅文档有变化。

### 最终宿主与首屏

四组均选 `app=chatgpt342`，在 iOS 16.4 独立宿主运行。c、d、g 使用 s12 的原始用例、顺序、开关及秒数，h 按 s13。复验未改断言和时间上限。

| 组 | wait / dump_at 秒 | run 与实际结果 |
|---|---|---|
| c | 133 / 127 | 51920297489，60/60 |
| d | 109 / 103 | 51920330827 的 async 在 sdkControl 后触发 8 秒 deadline，日志为 checks=7955ms，共 76 项通过、1 项失败。51921822803 复验 85/85，含 async 13/13 和 safety 24/24 |
| g | 130 / 120 | 51920470171 的 sectionmenu 在首项前触发 24 秒 deadline，94 项通过、1 项失败。51922396928 的 sectionmenu 4/4，但 tabdescriptor 在 8.054 秒触发 8 秒 deadline，95 项通过、1 项失败。51923853988 同参数整组 98/98 |
| h | 96 / 90 | 51921538350，138/138，含 obsonce 65/65、onchange17 27/27、codexfocus 46/46 |

超时后的未执行断言不计。现有证据不能定位三次超时的原因。h 验证的是独立宿主中的输入焦点场景。

**首屏 51923075716**。iOS 16.4 模拟器运行 342 原包按配置生成的补丁，wait 60、dump_at 54、taps=none、CC_QUICK=1。最终截图为未登录欢迎页，与第 20、30、40、50 秒截图逐字节一致。运行记录仍有应用进程，检查为 0 失败，未见崩溃、trap 或缺失符号。GPTCompat16.log 确认四个图表目标均替换为占位，六个 Metal 3.2 库均被标记超出系统支持范围。图表及特效仍有降级。

### 342 应用进程回归

复用 s12 的 wait、dump_at 和 extra。所有运行都传入 taps=none。a、b、f 的自测在应用进程内验证兼容组件。e 关闭调试、自动化和自测，只观察启动及存活。应用启动验证限未登录状态。

| 组 | wait / dump_at 秒 | run | 结果 |
|---|---|---|---|
| a | 236 / 230 | 51924645112 | 22 组 183/183，含前后台切换。最终为欢迎页上的通知权限提示，未作选择 |
| b | 260 / 251 | 51924663159 | 含 safety 共 21 组 256/256，最终为欢迎页 |
| e（bare） | 60 / 54 | 51926711128 | CC_BARE=1，关闭 UI dump，无自测，60 秒时仍在欢迎页 |
| f | 200 / 194 | 51927104989 | 15 组 139/139，含 tabreplacement 5/5，最终为欢迎页 |

a、b、f 合计 578 项断言全部通过。四次的进程存活记录均存在，检查未报告失败，未见崩溃、trap 或缺符号日志。b、e、f 的最终截图与首屏 51923075716 比较，像素差异仅在底部系统 Home 指示条区域。e、a、b 使用 f624508，f 使用 cc747dd，均已比对版本差异，运行时代码和应用配置与设备构建 928cda5 一致。

a 的 metal16 自测 3/3 检查库数量、标签和系统拒绝。新 Voice 包的 objectDustVertex 与 objectDissolveFragment 组合实际也被拒绝，错误为 Metal 3.2 不兼容本系统。这个结果只验证了失败条件，未验证调用方的降级体验。

### 设备包输入

以下命令供 lead 在本机 PowerShell 7 执行，要求 Python 3 可用。按 s13 之后暂拟标签 s14，未制作 IPA。已用 compat_plist.py --check 只读确认两个 Payload 的版本和应用标识，make_ipa.ps1 通过 PowerShell 7 语法解析。

```powershell
pwsh.exe -NoProfile -File D:\AI\chatgpt\wt_gpt\tools\make_ipa.ps1 -App chatgpt342 -Tag s14 -Src D:\AI\chatgpt\v342\x\Payload -Patched D:\AI\chatgpt\wt_gpt\.ci\local\chatgpt342 -Dl D:\AI\chatgpt\wt_gpt\.ci\results\213_cancel_build\gptcompat16\iphoneos -OutDir D:\AI\chatgpt
```

- 从上述 Patched 目录取 MAIN.patched、CGF.patched、XPLAT.patched、EXP.patched、FIN.patched，按 apps/chatgpt342/app.env 的五个映像路径替换。补丁仅存于本工作树的忽略目录。不能沿用 328 补丁。
- 从构建 51919067458 的 gptcompat16/iphoneos 取 libGPTCompat16.dylib、libswiftObservation.dylib、libswiftSynchronization.dylib，排除 pass0.dylib 和模拟器库。八个输入的本地校验表为 `.ci/local/chatgpt342/inputs-51919067458.sha256`。若合并 JOB B 后改用新构建，需另核对合并后的共享导出和回归，本节结果只覆盖 JOB A。
- 预计输出 `D:\AI\chatgpt\ChatGPT_1.2026.342_ios16compat_s14.ipa`。真机 iOS 16.6.1、arm64e、签名、硬件渲染与交互均未验证。范围仅含兼容性，应用进程测试保持未登录且无脚本点击。
