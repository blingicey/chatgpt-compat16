# Claude 1.261223.19 · iOS 16.6.1 交接

**交付结论**　Claude 1.261223.19 在 iOS 16.4 模拟器全新安装后显示正常未登录欢迎页，另一次启动完成前后台切换。三次正常欢迎页运行均未见崩溃或 trap。设备构建为 `cb040_device`（51934464569，8e78c5e）。[由 lead 执行设备打包](gpt/claude_package.md)。未制作 IPA，未验证 iPhone XS Max 上的 16.6.1、登录、登录后界面及可选功能。

- 与设备构建同源的首屏证据为 `cb039_welcome` 51934448195。前两次为 `cb034_welcome` 51931213359 和 `cb035_welcome_cycle` 51931951190。截图及日志保留在本地 `.ci/results/<请求>/sim-result/`，不进入仓库。
- 同一设备库覆盖本分支 Claude 与 ChatGPT 328 的 9 份报告。Claude 37 项 P0 和 168 项 P1 都有真实导出，仍有 90 个 P2 陷阱和 257 个不同的未导出数据目标。不要由首屏通过推断整个应用可用。合并其他 profile 后需用更新的报告并集重验。
- 交接优先看文末的未登录对照、共享改动与设备交付。以下按阶段记录，旧构建中的缺口与阻塞已保留供复查。

## Phase 1 · 基线记录

分支 `wip/gpt-claude` 从 s13 的 `9a9b704` 起步。第一阶段只运行了独立测试宿主，没有运行 Claude，没有验证首屏、应用进程的 ABI 或 iPhone XS Max。没有处理登录、凭据或设备证明，没有联系厂商服务。后续验证见下文。

- [profile](apps/claude/app.env) 和 [补丁输入及报告](apps/claude/data/) 保留主程序和三个框架。工作副本在本地忽略目录 `.ci/local/`，原件在树外。不要把工作副本、IPA、资源或 CI 二进制放进提交。
- [全应用调查](gpt/claude_survey.md) 包含启动顺序、各缺失库的版本分支、绑定、同名类型和 ABI 检查。[运行时](gpt/claude_runtime.md) 补充见证表与并发，[系统配置与 ObjC](gpt/claude_kit.md) 补充资源、清单和选择器证据。
- [逐符号分类](gpt/claude_classification.tsv) 从 1,724 个原始缺失绑定（1,196 强、528 弱）和 18 个主动改绑得到 1,742 行、1,726 个不同名字。已有支持 762，旧实现待别名 70，新增 P0/P1/P2/P3 分别为 36/168/272/373，留空 54，改走 Darwin 7。MAIN 原始缺失与 s13 导出重合 716，其中 errno、stderr 转为系统重定位，714 仍列 s13。原始另 290 个 relocated 不重复计入。
- 本地用原工具打补丁后复查 14,562 项导入，名称、库序号指向和强弱均符合预期。以 16.5 tbd 离线复查绝对路径导入未见剩余缺口。@rpath、加载命令、系统实际版本差异需另查。报告按名称合并有 733 F、27 A、607 D。

## 一套库中的新增实现

| 文件（均在 shim/） | 做了什么 | 降级或未验证项 |
|---|---|---|
| ClaudeRuntime.swift、.c、.s、ClaudeRuntimeSync.c | Swift 任务与执行器、异步序列、原子引用、地址等待与唤醒 | 仅按实际观察到的布局和调用形式适配。未复现任意非可复制泛型、执行器调度保证或跨进程等待。 |
| ClaudeKit.swift、.m | 配置版 JSON 解码、日期与标量、系统常量、UIKit、无障碍和硬件可用性 | 未验证解码器子类派发，日期边界和帧时序近似。只写日历请求返回不支持。 |
| ClaudeSystem.swift | WidgetCenter 当前配置、空控件、AppIntents 描述与失败路径、选择器模式、相机硬件事件 | 保留普通照片选择器，不触发硬件事件。只在有系统支持的路径查询，远程启动信息返回 nil。 |
| ClaudeUIView.swift、ClaudeUIText.swift、ClaudeUIGraphics.swift | 列表间距和环境、控件样式、图形、文本、日期与呈现 | 文本由系统绘制，自定义布局为空，s13 Run.Element 与 SDK RunSlice 不同。时间取快照，网格渐变退为线性，录屏状态不订阅变化。 |

另附四个 T_Claude*.swift 自测。第一阶段只在 `tools/aliases.py` 末段追加映射，未改原 shim、构建工具、工作流或旧数据。已有 Section 跨库构造、Observation 桥、LazyState、延迟窗口和 onChange 继续共用 s13 实现。没有因为静态出现符号就改动已有路径。

## 已见的 relay 回执

| 请求 | run / commit | 实际结果 |
|---|---|---|
| cb001_build | 51914906746 / c52265e | 首次编译失败，AutomaticControlGroupStyle 的构造器不可见，改为 .automatic。 |
| cb002_host | 51915112798 / b829795 | iOS 16.4 独立宿主初版 44/44。 |
| cb003_build | 51915131363 / 8e01327 | 设备库编译成功。 |
| cb004_host | 51915636237 / 482d57f | 扩充版四份 DONE 合计 53/53，fixture_checks 失败 0。running.txt 为 org.compat16.fixture，截图为 Local component tests。 |
| cb005_build | 51915910972 / 70e8f0c | 同一套源码，和 cb004 之间只改状态。设备库 4,981 个导出，相对 s13 新增 449、丢失 0。构建读取旧 ChatGPT 报告，758 F/A、0 桩、0 缺失导出。missing_data.txt 仍为旧集合 238 项。 |

cb004 的环境为 `CC_TEST_HOST=1` 和 `CC_SELFTEST=claudesystem,claude_runtime,claudekit,claudeui`。四项依次为 7/7、16/16、20/20、10/10。测试直接调用兼容实现。SDK 构建保留 Job 过时和 enqueue 重载等警告。宿主通过不证明链接别名、真实业务流或硬件行为。

### 合并前负结果与复查方法

以下两条命令记录第一阶段时的检查。旧构建缺少 Claude 别名，第二条当时退出 1。后来增加了主动改绑，当前复核请使用文末的最终构建和检查命令。

```text
python gpt/verify_claude.py
python gpt/verify_claude.py --device .ci/results/cb005_build/gptcompat16/iphoneos
```

第一条已通过，核对四套表、报告、分类和 Atomic 路由。第二条实测缺 344 个不同的必要导出，其中 248 F、12 A，另有 84 个属于其余必要项。必要集合取全部 F/A、所有 P0/P1、ALIAS、s13 以及 direct 的并集。当前无关键桩、无意外覆盖 NULL。Phase 2 已扩展检查器，复读实际设备库及别名。D 中允许空的弱地址需要逐项判断，不能按统一函数桩处理。

204 个新增 P0/P1 绑定中，27 个直接命中，165 个仅有本地预配对，1 个 Text.LayoutKey 的 PreferenceKey WP 待由 Mc 解析，6 个数据和 5 个函数或异步入口未被本地解名工具配对。优先看 TaskExecutor、withTaskExecutorPreference、AsyncDropFirstSequence.Iterator.next 和 Tu。P2 有 90 个未配对 F/A，不能把有导出等同于可以执行。P3 的局部检查和同族推断不能证明所有访问都受保护。

## Phase 2 · 联合构建与补丁

Profiles 于 `398fd64` 合并。以下结果取代第一阶段的阻塞和预配对结论。第一阶段原始报告与 cb005 的 344 个缺口只用于对比。

- `c97be4a` 的 tools/patch_bin.py 补入三个缺失的 Swift 库路径。四份原件经同一补丁流程重做，只有 MAIN 的报告多三条弱加载，分别为 libswiftXPC、libswift_math 和 libswift_signal。复读 14,562 个导入和三份随包库，16.5 缓存中没有剩余绝对路径强导入缺口。GMAPS 强加载的 GLKit 未列入该缓存。
- `75ae01e` 用 apps/claude/app.env 的 VERSION 校验原件。tools/app_profile.py 验证可选配置。tools/sim_bundle.sh、tools/sim_run.sh、tools/make_ipa.ps1 和 tools/compat_plist.py 共用剔除、最低版本和隐私文案规则，保留 Claude 的文档共享设置。没有修改其他应用的数据。
- `e8815e8` 的 shim/Tabs18.swift 给 TypographicBounds、DrawingOptions 补 @frozen。保留旧的整数下标导出，实际 Collection 见证改走 ClaudeUIText.swift 的 RunSlice。直接复读 __swift5_assocty，51917579094 在 +0xefb44 仍为 Int 和 Slice<Run>，51917991298 在 +0xf039c 的 Element 和 SubSequence 均为 RunSlice，RunSlice 自身 +0xef6dc 同样正确。保留原生文本绘制和空布局，未实现字形遍历。

### 设备构建证据

| 请求 | run | 结果 |
|---|---|---|
| cb007_build | 51917579094 | 首次合并 9 份报告，1,053 个 F/A 中 963 个真实实现、90 个桩，缺失导出 0。328 基线检查通过。 |
| cb010_build，cb011_fetch | 51917991298 | 中继第一次取件出现 PermissionError。用同一 run 重取确认构建成功，未算作两次。修正 RunSlice 后原有导出丢失 0。 |
| cb009_host | 51917922564 | Swift 6.1.2 对自测 emptySlice 的双重泛型约束报 Malformed rewrite rule。0a96841 分开核对类型，未降低断言。 |

`python gpt/verify_claude.py --device .ci/results/cb011_fetch/gptcompat16/iphoneos` 从 pass0、最终库、compile.txt、stubs.s 及导出清单交叉复查。按映像的 F/A 目标为 MAIN 760、GMAPS 4、BRIDGE 3、LINK 2，缺失均为 0。合并 Claude 同名目标后 934 个别名的源和目标同节同址，83 个 pass0 直出，3 个 WP 缓冲区有 Mc 来源，90 个 P2 桩，257 个 D 保持未导出。21 个有实现的 Tu 记录指向对应函数，帧大小非零。P0/P1、ALIAS 均无缺失、无桩。所列 NULL 无意外导出。另以 `python gpt/check_exports.py` 复核固定 328 基线。

**已知功能边界。** 90 个桩全在 MAIN，含 84 F 与 6 A。按库归属为 HealthKit 和 Vision 各 21，CryptoKit 13，libswiftXPC 9，WidgetKit 8，AuthenticationServices 5，Network 与 _AppIntents_SwiftUI 各 3，_AuthenticationServices_SwiftUI 2，LocalAuthentication、ActivityKit、PencilKit、_StoreKit_SwiftUI、libswiftWebKit 各 1。若调用仍会 trap。另有 49 个原始强数据引用属于 P2 且补丁后留空。XPC 的一条客户端建连路径实测有 26.0 分支，详见[运行时调查](gpt/claude_runtime.md)。未将其他反射或访问一并视为安全。

## Phase 2 · 启动和回归记录

### 六项参数包

1. `cb008_launch` 51917795420 在系统 16.4 成功启动主进程，进入 Claude +0x8010，随后经 +0x3166954 处的调用路径崩溃。虽然栈中有 ClosedRange.Index，复读 +0x3166ad4 对应的导入实际为 Optional.Ma。传入的类型来自 +0x3ed1f52，225 字节，包含六项 ChatFeatures 变长参数包。不能从这个栈推断 ClosedRange 本身有缺陷。
2. `cb016_pack` 51920119231 的日志到了 instantiate feature tuple，在 checkTransitiveCompleteness 读 0x6，x21 指向 +0x425ef04。六项长度正好为 6。推断旧版把第一个键当成元数据指针。调整 tools/patch_bin.py，仅当 genuine 文件旁有同键 pack 表时才检查相应的泛型结构体。apps/claude/data/pack_MAIN.tsv 选 +0x425eed8 的 ChatFeatures，清除 Swift 5.7 会当作额外参数数目的新标志和参数包类型标记。没有删除五个缓存键。
3. `cb020_shape` 51921853923 记录 complete=1 和两次 +0x3ed1f75 resolved=1。随后系统 swift_getAssociatedTypeWitnessSlowImpl 在取 WiredAppScope:AppWiring 的 Root 时中止，日志为 Node kind 205。系统内部查表不经过应用导入的解名入口。
4. `shim/ClaudePack.c` 复用应用的六个元数据访问器、六个一致性和两个 modifier 见证包。向旧运行时传入已经构造好的 CardsChatFeature 类型。相同实参的直接调用经 swift_getGenericMetadata 共用进程期存储。shim/mangled.c 沿用原有的相对地址重定位和缓存，匹配后将完整的 47 字节类型子表达式替换为泛型参数 x，修正删除的十个替换槽。RootScene 的 AN、A2_、A0_、AY 变为 x、AT、AR、AO。另一条 TupleView 名称的 AfP 变为 AFx。程序入口在 +0x8010 先请求 WiredAppScope 元数据，再于 +0x8030 取 AppWiring 见证。此次在二者之间，将模板 +0x4d21398 中两个带标记的原名分别换成刚解析的 Root 和具体 feature 类型，只在原值完全匹配时写入。

该实现绑定 1.261223.19 的具体映像布局。换版本必须重新核对。主程序 28 处同型六项组合可识别，不覆盖空包、所有 Qp 关联类型或其他泛型参数包。没有替换根视图或应用业务逻辑。tools/sim_run.sh 改用批量 replatform，另支持显式 CC_LAUNCH_ONLY=1 跳过完整统一日志及 SwiftUI 反查，仍采集生命周期、进程输出、崩溃报告、截图和兼容层诊断。

### 增量验证

- `cb012_host` 51918345114 已核对独立宿主四份 DONE 和 fixture_checks，claudesystem 8/8、claude_runtime 16/16、claudekit 20/20、claudeui 12/12，总计 56/56。GLKit 在模拟器可加载，RunSlice 的布局断言和 Text.LayoutKey 的 WP 首指针通过。
- `cb017_build` 51921029849 和 `cb021_build` 51922535176 联合构建通过。自 64831ae 起 MAIN 还强制绑定 swift_getGenericMetadata，故以新数字为准。分类 1,743 行、1,727 个名字，新增 P0 合计 37。MAIN 的 F/A 从 760 增到 761，设备库全部 F/A 共 1,054，964 真实、90 个桩。Claude 934 个别名、84 个直出、3 个 WP 来源，90 个桩和 257 个空数据。逐映像缺失导出仍为 0。
- 复核方法为 `python gpt/verify_claude.py --main .ci/local/MAIN.patched --device .ci/results/cb021_build/gptcompat16/iphoneos`。脚本核对描述符、六组一致性、AppWiring 见证及 28 个具体名称，也检查设备库别名地址、空数据、桩和异步记录。

| 独立宿主 | 请求和 run | 结果 |
|---|---|---|
| c | cb014_c 51919550300，cb022_c 51923194748 | 分别 60/60。 |
| d | cb015_d 51919817891，cb023_d 51923212897 | 分别 85/85，含 safety 24 项。 |
| g | cb013_g 51918457845 | 6 项失败。obspressure 仅完成两次慢渲染，快写显示 8/12，burst 末值 170，两套检查超过 8 秒。tabdescriptor 的别名、解析和挂载均通过。 |
| g | cb018_g 51921142487 | 原顺序和阈值 98/98。慢渲染 18 次，快写 12/12，burst 末值 180、held=0。第一次失败的原因未证实。 |
| h | cb019_h 51921262507 | 138/138，obsonce 65、onchange17 27、codexfocus 46。 |

每组均以 `CC_TEST_HOST=1` 运行，按各自 fixture_checks 和 DONE 核对，未跨运行累计。c、d 末次运行在 528044d，g、h 在 85f2451。与 8e78c5e 对照，后续 shim 变更包括 Claude 映像特定处理、模拟器诊断、Metal 性能查询及无障碍参数类型和对应 Claude 自测。没有将不同提交的回执视为同一次最终构建测试。

### 主程序到达未登录界面

- cb024_root 51924047146，提交 351f1cd，iOS 16.4。使用原始声明精简的模拟器签名、CC_BARE=1、CC_QUICK=1、CC_LAUNCH_ONLY=1、无点击。等待参数为 41 秒。stderr 记录 AppWiring root=1 feature=1。running.txt 确认进程存活，checks.txt 为 0 项失败，未发现崩溃摘要或缺少 API 的 trap。最终截图为 Couldn’t load、Try again 和重新登录入口。仅证明可渲染错误页，未据此判定正常欢迎页到达。系统记录首次 Keychain 状态 -34018，单凭这一项不能确定页面原因。
- cb025_build 51924478745，提交 90acc1c。对应 AppWiring 修复的设备构建已用 verify_claude.py 和 check_exports.py 复核。934 个别名、84 个直出、3 个 WP 来源及剩余桩和未导出数据计数同 cb021。MAIN 761、GMAPS 4、BRIDGE 3、LINK 2 个 F/A 均无缺失。

### 未登录页面和诊断对照

| 请求 | run | 观察 |
|---|---|---|
| cb026_groups、cb028_containers | 51925661799、51925721758 | 在模拟器上同时保留原包应用组、钥匙串组，前者还保留应用与团队标识。两次启动均为 Taskgated Invalid Signature，SIGKILL。不能以此归因给某一个键，也不代表设备签名结果。 |
| cb027_retry | 51925679989 | 同轮安排前后台和重试，仅返回一张时间线截图，脚本提前退出。没有证据判定重试已发生或应用崩溃。 |
| cb029_retry | 51928031354 | 未登录错误页的 Try again 记录 activated=1。约 21 秒后，私有 SwiftUI 层级调试开始，随后 AttributeGraph 中止。 |
| cb030_cycle | 51928098273 | 同一进程完成切换，仍为错误页。请求漏设 CC_SELFTEST=scene，未生成 lifecycle.txt，工作流的场景断言失败。 |
| cb031_group_only | 51928661009 | 新模拟器只沿用原包声明的应用组，shot_20.png 首次看到正常欢迎页。随后进入 viewdebug，栈含 AG::swift::metadata::append_description。此轮失败。 |
| cb032_retry | 51929674958 | 与 cb029 同一点击和采样时序，仍未带应用组，关闭私有 SwiftUI 调试。Try again 的 SwiftUI.AccessibilityNode 报 activated=1，最终仍为 Couldn’t load。UIKit 和进程检查通过，无缺失 API 陷阱。 |
| cb033_scene | 51930460983 | 未带原应用组，通过 3/3。cycle.txt 记录前后同一进程，lifecycle.txt 在 ready、background、active 三次均为 value=37 resets=0。最终截图仍为错误页。 |
| cb034_welcome | 51931213359 | 438dc9f，iOS 16.4，全新安装。按 profile 保留原应用组，关闭额外诊断，无点击。shot_10.png 和 screen.png 都是 Claude 标志、插画和 The AI for problem solvers，插画帧不同。启动和结束 PID 一致，checks.txt 失败 0，未见崩溃或 trap。 |
| cb035_welcome_cycle | 51931951190 | 438dc9f，iOS 16.4，启用 UIKit 诊断，无点击。cycle.txt、launch.txt 与 running.txt 确认同一进程，日志有 didEnterBackground、willEnterForeground、didActivate。scene 3/3，最终截图为正常欢迎页，未见崩溃或 trap。 |
| cb039_welcome | 51934448195 | 8e78c5e，iOS 16.4。以 cb034 相同参数复查最终源码。shot_10.png 是启动标志，shot_20.png 和 screen.png 已显示正常欢迎页，插画帧不同。启动与结束 PID 相同，checks.txt 失败 0，未见崩溃或 trap。 |

三次正常欢迎页运行各记录 22 次参数包解析，17 个不同偏移，全部 resolved=1。AppWiring 两个槽均为 1。cb035 的 shot_10.png 是临时测试视图，其 lifecycle.txt 在 ready、background、active 三次均为 value=37 resets=0。这一值只验证测试视图的状态保留。应用本身的界面以移除测试视图后的 screen.png 为准。

复现时用 sim.yml，app=claude，taps=none，不传 ent_keys。cb034 的 wait=63、dump_at=51、extra 为 `CC_BARE=1 CC_QUICK=1 CC_LAUNCH_ONLY=1`。cb035 的 wait=79、dump_at=62、extra 为 `CC_QUICK=1 CC_SCENE_CYCLE=1 CC_SELFTEST=scene`。使用各自独立的 tag。未登录错误页的重试测试来自早期未保留原应用组的提交。

模拟器在全新安装中复用原清单的共享容器声明后页面发生变化。签名组合、界面和进程状态均有直接证据，具体是哪一次容器读取影响界面仍属推断。没有修改应用状态、凭据或证明，没有进入登录流程。欢迎页可见的其余入口为登录、邮箱和外部条款链接，未触碰。该页的测试止于渲染和应用生命周期，未把错误页的重试结果计为正常欢迎页交互。

### ObjC 运行时复查

- cb036_objc 51932867257 用 Claude 的 20,401 个 selector 散列进行 iOS 18.6 和 16.4 盘点。16.4 上缺 11 个强导入类、5 个弱导入类。结果经 tools/objc_gap.py cand 生成 [候选表](apps/claude/data/objc_candidates.tsv)。静态命中类名和 selector 的 114 个 M 候选中，41 个未见于 328 的 M 表。详见[系统配置调查](gpt/claude_kit.md)，候选表不代表每个方法都会被调用或均已实现。
- cb037_device 51933589572，188b811，联合链接和初版导出检查成功。运行时盘点随后证实 NSProcessInfo 的 Metal 性能查询使用有符号整数，旧实现错误地用了对象。8e78c5e 在 shim/ClaudeKit.m 改为 NSInteger，保持“不支持”返回值，同时把无障碍 direct-touch 选项回调改为与 Q 编码一致的 NSUInteger。shim/T_ClaudeKit.swift 对应的宿主检查增加参数类型验证。
- gpt/verify_claude.py 现在检查这两个整数存储位置和数值，即 Metal 查询使用的本地占位常量和无障碍按钮 trait。新检查会拒绝 cb037 和此前的对象常量，文中旧构建记录是各自当时的结果。
- cb038_host 51934430634，8e78c5e。四个 Claude 自测分别为 claude_runtime 16/16、claudekit 20/20、claudesystem 8/8、claudeui 12/12。fixture_checks.txt 为 0 项失败。修订后的类型断言通过，记录 gaming bits=2047，GLKit 加载成功，runSlice 为 48/4。

### 合并时的共享改动补充

- tools/app_profile.py 增加可选 SIM_APP_GROUPS 和 SKIP_SWIFTUI_VIEWDEBUG。tools/sim_run.sh 只对选择前一项的 profile 从原件读取 com.apple.security.application-groups，缺少声明直接报错，不保存组值到代码或请求。未对其他 profile 默认开启。后一项关闭私有图遍历和 SWIFTUI_VIEW_DEBUG，仍可在普通模式收集 UIKit 层级及无障碍点击。shim/CompatObjC.m 仅调整模拟器诊断中的 cc_find_hosts。两条调试路径同时关闭，现有对照不能区分两者各自的影响。
- tools/sim_run.sh 记录 cycle.txt，切后台或回前台失败、进程更换均保留诊断并返回非零。场景状态检查另需 CC_SELFTEST=scene。shim/SimRoute.m 的 CC_ERRORS_ONLY 仅在模拟器显式启用时记录抛错，跳过路由、账户与网络跟踪。正常欢迎页测试不用该开关。
- tools/selcallers.py 在整个 __objc_stubs 均为 adrp x1、ldr x1、b 时识别 12 字节短桩，其余沿用 32 字节。tools/objc_gap.py 跳过配置中明确剔除的框架。用原件重跑，Claude 与此前手工校正的 20,401 条 H 行完全一致，328 与仓库原表的非注释行一致。新增的 apps/claude/data/objc_app_objc.tsv 仅含选择器散列和系统导入信息。

## 设备交付

选用 `cb040_device` 51934464569 的 `.ci/results/cb040_device/gptcompat16/iphoneos/`，源码 8e78c5e。与 438dc9f 相比，兼容库有下文列出的两处 ObjC 参数类型修正。不要混入 pass0 或模拟器库。参见[设备包操作](gpt/claude_package.md)中的 PowerShell 7 命令、加载位置和清单变更。

1. 从原包按 apps/claude/app.env 的 BINARIES 处理 Claude、ClaudeGoogleMapsBridge、ClaudeLinkKitBridge 和 LinkKit，依次使用 MAIN、GMAPS、BRIDGE、LINK 各自的 genuine 和 relocated 两张 TSV。仅 MAIN 读取同目录的 pack_MAIN.tsv。只替换各自原路径的可执行文件。
2. Frameworks 加入同一构建的 libGPTCompat16.dylib、libswiftObservation.dylib、libswiftSynchronization.dylib。去掉 Sentry.framework、Watch、PlugIns 和 Extensions。将失去手表、系统分享、通知扩展、小组件、控件、相关实时活动和 widgetHelper 扩展。
3. 主程序及两个桥的 MinimumOSVersion 设为 16.0，LinkKit 保持 15.0。补旧日历与提醒事项用途键及 37 份本地化。保留原 URL、场景、后台和文件共享设置，写入设备构建标签与 Observation 默认开关。签名检查应保留原应用组。

### 最终产物核验

- 联合构建成功。9 份报告的 1,054 个 F/A 中 964 个真实实现、90 个桩，缺失 0。5,345 个导出包含 s13 全部 4,532 项。ChatGPT 328 的 758 个 F/A 无缺失、无桩，check_exports.py 报 failures 0。原 37 个 NULL 描述符检查通过。compile.txt 仍有 Never 的 ShapeStyle 可用性、Job 过时及 sysroot 等警告，未验证 Swift 6 语言模式。
- Claude 的 MAIN、GMAPS、BRIDGE、LINK 分别为 761、4、3、2 个 F/A，全部覆盖。对 Claude 的 1,368 个不同目标核得同址别名 934、直出 84、有来源的 WP 3、桩 90、未导出 D 257。P0/P1、ALIAS 均无桩。P2 仅原强数据转弱且留空就有 49 条。不要将 0 缺失导出解释为所有数据可读。
- 本地按打包文档复跑至 make_ipa.ps1 之前的补丁校验，四份报告逐行一致，四个补丁的 SHA-256 与前次相同。复读 28 个类型引用、6 对描述符与一致性、AppWiring 模板。对照原始 14,562 项导入和三库，16.5 tbd 缓存未见剩余绝对路径强导入缺失，主兼容库仍有 35 个弱缺失。GMAPS 的 GLKit 加载另见上文。
- 本地 unittest 的 25 项里 23 项通过，另两项需 build/ 下的链接产物而跳过。直接从 cb040 复查 328 基线和 ButtonBorderShape 一致性别名的节号与地址，均匹配。可复验以下两条命令。

```text
python gpt/verify_claude.py --main .ci/local/MAIN.patched --device .ci/results/cb040_device/gptcompat16/iphoneos
python gpt/check_exports.py .ci/results/cb040_device/gptcompat16/iphoneos
```

设备安装需核对原包共享容器声明。包中不带 Watch、PlugIns、Extensions 和空的 Sentry.framework。未制作或部署 IPA。
