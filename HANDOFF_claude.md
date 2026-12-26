# Claude 1.261223.19 · iOS 16.6.1 交接

## 截止 Phase 1

分支 `wip/gpt-claude` 从 s13 的 `9a9b704` 起步。等 JOB A 的 profiles 合并，**当前产物不可打包**。只运行了独立测试宿主，没有运行 Claude，没有验证首屏、应用进程的 ABI 或 iPhone XS Max。没有处理登录、凭据或设备证明，没有联系厂商服务。继续工作需由 lead 通知。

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

另附四个 T_Claude*.swift 自测。只在 `tools/aliases.py` 末段追加映射，未改原 shim、构建工具、工作流或旧数据。已有 Section 跨库构造、Observation 桥、LazyState、延迟窗口和 onChange 继续共用 s13 实现。没有因为静态出现符号就改动已有路径。

## 已见的 relay 回执

| 请求 | run / commit | 实际结果 |
|---|---|---|
| cb001_build | 51914906746 / c52265e | 首次编译失败，AutomaticControlGroupStyle 的构造器不可见，改为 .automatic。 |
| cb002_host | 51915112798 / b829795 | iOS 16.4 独立宿主初版 44/44。 |
| cb003_build | 51915131363 / 8e01327 | 设备库编译成功。 |
| cb004_host | 51915636237 / 482d57f | 扩充版四份 DONE 合计 53/53，fixture_checks 失败 0。running.txt 为 org.compat16.fixture，截图为 Local component tests。 |
| cb005_build | 51915910972 / 70e8f0c | 同一套源码，和 cb004 之间只改状态。设备库 4,981 个导出，相对 s13 新增 449、丢失 0。构建读取旧 ChatGPT 报告，758 F/A、0 桩、0 缺失导出。missing_data.txt 仍为旧集合 238 项。 |

cb004 的环境为 `CC_TEST_HOST=1` 和 `CC_SELFTEST=claudesystem,claude_runtime,claudekit,claudeui`。四项依次为 7/7、16/16、20/20、10/10。测试直接调用兼容实现。SDK 构建保留 Job 过时和 enqueue 重载等警告。宿主通过不证明链接别名、真实业务流或硬件行为。

### 当前负结果与复查方法

在工作树根用 Python 3 执行以下命令。第二条特意用合并前的旧目标构建检查 Claude，预期退出 1。合并后替换成新产物路径。

```text
python gpt/verify_claude.py
python gpt/verify_claude.py --device .ci/results/cb005_build/gptcompat16/iphoneos
```

第一条已通过，核对四套表、报告、分类和 Atomic 路由。第二条实测缺 344 个不同的必要导出，其中 248 F、12 A，另有 84 个属于其余必要项。必要集合取全部 F/A、所有 P0/P1、ALIAS、s13 以及 direct 的并集。当前无关键桩、无意外覆盖 NULL。检查器只比名字和生成桩，还要复读实际数据段、别名来源和见证。D 中允许空的弱地址需要逐项判断，不能按统一函数桩处理。

204 个新增 P0/P1 绑定中，27 个直接命中，165 个仅有本地预配对，1 个 Text.LayoutKey 的 PreferenceKey WP 待由 Mc 解析，6 个数据和 5 个函数或异步入口未被本地解名工具配对。优先看 TaskExecutor、withTaskExecutorPreference、AsyncDropFirstSequence.Iterator.next 和 Tu。P2 有 90 个未配对 F/A，不能把有导出等同于可以执行。P3 的局部检查和同族推断不能证明所有访问都受保护。

## Phase 2 顺序

1. 合并后先查 `tools/patch_bin.py`。MAIN 对 `/usr/lib/swift/libswiftXPC.dylib`、`/usr/lib/swift/libswift_math.dylib`、`/usr/lib/swift/libswift_signal.dylib` 的 LC_LOAD_DYLIB **仍为强加载**。在 ABSENT_LIBS 补上未覆盖的路径并重新打补丁，复查弱加载和实际导入。另核实 GMAPS 的 GLKit，16.5 缓存缺 tbd 且没有相关导入，尚不足以认定系统缺库。
2. 以 `APP=claude` 使用合并后的工具和原始输入重新生成四份 report。避免对已补丁文件反复处理。保留 MAIN 七个 Atomic 源库的绝对路径，短名会被 SKIP_LIBS 跳过。检查 5 个 Executor 见证、两处 StaticArrayStorage、Section/Tab/ListSectionSpacing 和运行时钩子，复核实际 @rpath。
3. 通过中继运行合并后的 build.yml，核对确实消费所有 profiles。要求 Claude 各映像无缺失导出。检查 missing_exports.txt、missing_data.txt、stubs.s、实际别名和 WP，重跑上面两条命令。确认 ShapeViewTL、AtomicRepresentableTL 和 17 个常量不是 trap，且没有旧库导出回退。逐一处理剩余桩和未覆盖数据。
4. 通过中继用 `sim.yml` 的 `app=claude` 运行未登录进程。按 dyld、运行时、根场景、可交互首屏顺序定位。检查 RootApp、ClaudeScene、WindowGroup 的延迟闭包、AppRootView 的 LaunchLogo 和状态变化。另留意 DecodingExecutor 的 TaskExecutor 一致性、0x0c 引用、ChatFeatures 五个参数包关联类型槽。只走未登录界面，保存进程、截图、日志、崩溃或 trap 的实际证据。未运行的功能保留为未验证。
5. 按 HANDOFF.md s12/s13 的 c、d、g、h 分组回归，并重跑四个新增自测。根据合并后的工作流和实测结果更新本文及状态。中继仍限最多三个并行请求，不自行提交。

## 给 lead 的设备包清单（待 Phase 2 验证）

- 原始资产用 `claude-1.261223.19` 的 `orig.ipa`。从未改动的 `Payload/Claude.app` 副本开始。四个相对路径和键严格使用 [app.env](apps/claude/app.env)。每个键 K 的现有补丁参数顺序为 `python tools/patch_bin.py <原始映像> .ci/local/K.patched apps/claude/data/genuine_K.tsv apps/claude/data/relocated_K.tsv --report apps/claude/data/report_K.txt`。K 和原始映像是占位符。只在打包副本相应位置替换四个映像。
- MAIN、ClaudeGoogleMapsBridge、ClaudeLinkKitBridge 的 Mach-O 和对应 Info.plist 最低系统为 16.0。LinkKit 保留 15.0。只嵌入同一最终设备构建的 `libGPTCompat16.dylib`、`libswiftObservation.dylib`、`libswiftSynchronization.dylib` 到 `Claude.app/Frameworks/`，不混用模拟器或 pass0。核查所有嵌套签名、加载路径和最终清单。
- 打包副本不带独立的 Sentry.framework 空壳、PlugIns、Watch 或 Extensions。失去两套小组件及相关控件和实时活动、系统分享扩展、通知服务和通知内容扩展、手表应用及 widgetHelper 扩展注册。无法据此判断普通通知或内嵌 Sentry 的行为。
- 保留 bundle 标识、启动故事板、场景、URL schemes 和后台模式，不扩大 entitlements。主 Info.plist 及 37 份主包本地化 InfoPlist.strings 中，把各自 NSCalendarsFullAccessUsageDescription 和 NSRemindersFullAccessUsageDescription 的原值分别复制给 NSCalendarsUsageDescription 和 NSRemindersUsageDescription。保留原键，不用照片写入说明代替读取许可。
- 当前 make_ipa.ps1 尚未合入多应用参数。待核对实际脚本后记录最终命令、构建 run 和设备结果。没有制作或交付 IPA。
