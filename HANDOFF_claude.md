# Claude 1.261223.19 · iOS 16.6.1 交接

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

在工作树根用 Python 3 执行以下命令。第二条特意用合并前的旧目标构建检查 Claude，预期退出 1。合并后替换成新产物路径。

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

## 设备交付

参见 [设备包操作](gpt/claude_package.md)，其中给出逐文件相对路径、PowerShell 7 命令、三份设备库和清单变更。待应用验证后指定最终构建。未制作或部署 IPA。
