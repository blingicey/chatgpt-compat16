# JOB F · iOS 16.0、16.1 启动与资料库兼容性

**验证中，暂不据此出包。** 本段基于 `5132864` 开始，两版共用三库。此前 JOB D 的构建号与旧补丁只用于对照。

### 已复现的启动故障

改动前 `f4f585a` 相对起点只变动状态文档。342 在 iOS 16.1（20B72）的 `jf003_before161`，run 51961522381，未点击即退出。`crash_summary.txt` 记录 DYLD code 4，CGF 引用 ActivityKit 的 `Activity.ContentUpdates.makeAsyncIterator()`，系统没有对应导出。两版都有该强绑定。机主未给应用版本，设备 16.1.1（20B101）的系统共享缓存、真机运行与崩溃位置均未验证。

### 兼容范围

- 从机主提供的 Encore-Lite 提示得知 16.0 的 ActivityKit 位于私有目录、16.1 起位于公开目录，以及 16.2 之前可用旧的活动状态接口。仅作技术参考，未运行该项目或复制其实现。逐项复核清单 51923721241 中四个可用系统的导出，16.3 未取得清单。
- MAIN 与 CGF 的强加载保留原序号，改用 `@rpath/ActivityKit.framework/ActivityKit`，追加公开和私有两个系统框架搜索路径。每版 MAIN 3 处和 CGF 51 处继续由系统提供，CGF 其余 16 处转到自带库。兼容层把 state、日期和分数分开交给另一个不导出同名别名的库，避免本库递归。16.0/16.1 的旧接口仅有 state，读取时日期为 nil、分数为零，stale 退化为 active。未请求真实活动或推送。
- 每版 CGF 再转入 5 个 16.0 独缺项。`fontDesign` 和不透明返回类型在 16.0 保留继承字体，16.1 起走系统。三个 StoreKit 分级常量为 NSString 指针，存在时取原生值，未发起任何归因或交易。两版重新生成五件报告，仅 MAIN、CGF 报告与 CGF 的 genuine 表内容变化。
- 另查出 16.0 缺少 SwiftUI 的 `_PlatformViewRepresentableLayoutOptions.init(rawValue:)`。两个默认实现的调用来源在 CGF 中是协议见证，328 各 211、75 项，342 各 223、76 项。未看到普通应用代码直接调用。16 上缺少相应的新协议要求，不能把这条潜在路径归为真机崩溃。

### 资料库定位

[静态分析](docs/library_static.md) 和 [按报告行号列出的目标](docs/library_targets.tsv) 记录了两版的原始映像偏移、类型、系统差分、弱导入调用与可复跑命令。文件库和图片库是不同入口。两版的侧栏与 `SpaceNavigation` 均可抵达 `FileLibraryBranding` 的标题选择，`FileLibraryRoute` 有目录、收藏、图片和存储管理等分支。另有 XPLAT 的 `ChatGPTLibraryRootScreen`，不能确认该组件实际参与这次路由。

- CGF 的视图见证及补充范围分别命中 313 和 306 个报告目标。16.4 到 16.2 少的 67 / 63 项为 SwiftUI 29 / 25、ARC 37 和静态数组头 1。16.0、16.1 在这一范围内没有查出更多差异。命中 `DirectoryListContent` 的回弹、`CardContextMenu` 一带的安全区，以及弹层、菜单、滚动探针、缩略图等。未在这条图中找到 StoreKit 周期构造、PurchaseIntent、AppIntents 或 PencilKit。XPLAT 候选图的 29 项中有 23 项系统差分。
- CGF 328 / 342 分别有 74 / 73 个类、422 / 421 个选择子候选。都涉及主操作、带附件的富文本、隐藏标签栏，另见 342 的无障碍矩形块。矩形块弱捕获失效时返回零，赋值时取得的快照可能在滚动后过时。原生 42 个差分弱导入中 LinkKit 两项有系统版本分支。兼容库两项和 Synchronization 的 38 项见源代码的 16.4 路径。没有证明所有间接调用安全。
- 静态分析保留了可能命中的邻近代码。反射、动态分发、泛型特化和运行期开关均可能改变实际执行范围。没有机主日志，无法将任何一个兼容性问题确定为该次闪退原因。

### 过程证据

- 改前的 `jf001_before160`（51961381729，中继状态写入失败，`jf007_recover` 按同一 run ID 取回）及 `jf002_before161`（51961399648）均为 456/456。DynamicBody、CanvasDisplayList、PlatformViewChild、TimelineView 对应输入偏移依次为 0、4、0、0，与较高系统相同。
- 初步设备库 51963286267（`8194b5f`）为 916/916，0 陷阱桩、0 缺失，s14 所有导出都在。用上述两个探针和 JOB D 的 16.2、16.4 探针，对每版 12 个映像四个系统均测得 0 个未解强导入和 0 个强加载缺口。候选库的 ObjC/SPI 对照为 67 类、8 协议、717 个选择子候选，没有新增缺失或编码变化。仍有 6 个类和 2 个动态名称在两侧都未查到。
- 51964150788 在模拟器测试编译阶段因主线程隔离与 StoreKit 叠加模块导致的 Never 关联类型冲突失败。分文件并标明主线程后复跑。该次没有运行记录。

### 设备日志

请一次导出故障时间对应的 `Documents/GPTCompat16.log`、若发生轮转时的 `GPTCompat16.prev.log` 及系统同一进程的 `.ips`。核对 launch 行中的应用、系统、lib 和 obs 版本。按时间匹配 `fatal API`、`missing API`、`uncaught`、`fatal signal`、`fatal frames`、`fatal compat`。兼容库帧附最近的代码符号和偏移，内联、裁剪或符号别名会影响名称。主程序与 CGF 同名，前者的记录带 (main)。加载器在初始化前拒绝启动时可能没有库日志，以系统 DYLD 原因和缺失符号为准。仅记录固定 API 名、选择器及元数据，不输出输入内容、令牌、原始寄存器和内存字。不要把原始日志或崩溃报告提交到仓库。

---

# JOB D · ChatGPT 1.2026.328 与 1.2026.342 共用 iOS 16 兼容库

**可以交给 lead 制作两版设备包。** 验证代码为 `eb0bf68432b83539e223f0426cb5f2635a8f5176`。两个包共用设备构建 **51936974040**。各用自己的原始 Payload、五份新补丁与数据目录。不能用首轮集成构建或任一父构建替换三库。

已逐提交比对 `eb0bf68` 之后用于测试的 `56f1885`、`26c0698`、`0b30501`、`703f918`，均仅变动 gpt/STATUS_int.md。最后的交接提交也只含文档。模拟器各次运行从对应提交编译 iphonesimulator 库，设备包只用同源的 iphoneos 库。

验证范围为 iOS 16.2 与 16.4 模拟器的独立宿主、未登录欢迎页及兼容组件，以及设备库静态绑定。未制作或安装 IPA，未验证登录后界面、真机签名、arm64e 和硬件渲染。机主报告 328 s13 可在 16.6.1 运行、在 16.2 无法打开。没有该设备的崩溃记录，不能把已补的绑定缺口认定为该次故障的确定原因。

## 合并与构建

基于 `wip/int` 的 `b01d03a`，合入 JOB A `8e88bcc` 与 JOB C `dbcf775`。用两个方向的 git diff 三点比较，逐一核对两边共同修改的五个文件。合并后的 build.yml 同时运行两边的检查，build.sh 从 10 份报告取并集，保留 SystemPresentation 和按应用选择的模拟器 ObjC 清单。aliases.py 同时包含 342 新类型及 PurchaseIntent、ForegroundContinuableIntent。patch_bin.py 保留 PaperKit 弱加载、按 fixups 长度限定字符串查找和静态数组的强数据绑定。symkind.py 同时识别 TL、ToggleButton 和绝对符号。sim.yml 支持 runtime，模拟器与打包都排除 Watch。两个应用各自在自己的数据目录重生成全部五份报告，328 的 CGF 仅新增两个原生弱 TL 数据项，之前计作弱函数。

| 设备库 | JOB A 51919067458 | JOB C 51933292647 | 合并 51936974040 | 相对父构建并集少了几项 |
|---|---:|---:|---:|---:|
| libGPTCompat16 | 4,830 | 4,750 | 5,050 | 0 |
| libswiftObservation | 65 | 65 | 65 | 0 |
| libswiftSynchronization | 22 | 30 | 30 | 0 |

读回三个构建的 arm64 导出 trie，合并后三库的导出集合逐库等于两个父构建的并集。328 有 844 个 F/A，342 有 897 个，两个父构建各自的 818 与 844 个目标全部保留，去重 **904/904**。compile.txt 记录 0 stubs、0 missing，实查 stubs.s 无桩、missing_exports.txt 为空。304 个 NULL 数据名与 A 完全相同，含保留的 37 个描述符，check_exports.py 和 check_342.py（以 A 为基线）均无失败。这里的无桩仅指生成的 F/A trap，不保证所有替代实现都具备新系统功能。

首个构建 51936407364 虽有 904 个实现，但比两个父构建的并集少了 iOS 16.4 扩展 `PurchaseIntent.g16_offer` 的 getter 和属性描述符。已恢复二者并加设备单测。对照编译日志内 1,264 个别名和见证映射，唯一相对 A 变化的是两版 CGF 都导入的 `PurchaseIntent.offer`。沿用 C 的 CCPurchaseIntent.offer，保证与 16.2 的替代类型一致，两个 getter 都返回 nil。

## 系统下限与静态证据

用系统清单 51923721241 和 16.4／16.2 的 libSystem 探针 51930168557、51931050453。两版各检查 12 个映像，包括未修改的四个内嵌映像与新三库。三库导入表条目依次为 2,026、174、82。以 16.4 20E247 为基线，在 16.2 20C52 用 `tools/os16_floor.py` 对配置重打、核对十份报告、按库解析导入和重导出。

| 应用 | 去重符号导入 | 16.4 未解强导入 / 强加载 | 16.2 未解强导入 / 强加载 | 意外降弱置空 | 两侧分别使用的强 / 弱探针证据 |
|---|---:|---:|---:|---:|---:|
| 328 | 25,570 | 0 / 0 | 0 / 0 | 0 | 447 / 4 |
| 342 | 26,298 | 0 / 0 | 0 / 0 | 0 | 448 / 4 |

342 在 A 的配置与设备库下有 **188** 处强绑定缺口，涉及 **103** 个符号。按 MAIN、CGF、XPLAT、EXP、FIN 分别为 32、98、36、2、20。按库为 libswiftCore 123、SwiftUI 47、StoreKit 10、AppIntents 4、PencilKit 3、libc++ 1。与 328 的 189 处相比只少 XPLAT 的 `_swift_retain_x10`，均复用 JOB C 实现。按原始库与符号逐项加入五份 genuine 表。读回补丁确认328、342 分别有 124 和 123 处 ARC 及静态数组引用指向 libGPTCompat16 且为强绑定，包括每版 4 处 `__swiftImmortalRefCount`，设备库绝对值为 `0x80000004ffffffff`。342 CGF 中 PaperKit 仍是弱加载。

两版各保留 45 处协议描述符引用和 2 处默认实现空引用。16.4 可解、16.2 不可解的原生弱引用各 42 处，其中 LinkKit 有 2 处，libGPTCompat16 有 2 处，libswiftSynchronization 有 38 处。合并设备库的 os16_objc.py 对照覆盖 67 类、8 协议、717 个候选选择子。未见新增差异，两个运行时均未枚举到 6 个类、未查到 2 个动态名称。静态结果不能保证所有弱调用路径、设备共享缓存或动态加载顺序。

用同一设备库对未配探针的低版本做纯静态差分，排除两边均无宿主转发证据的 libSystem 强项（328 为 447，342 为 448）。两个应用的差分相同。

| 系统 | 新缺强符号绑定 | 新缺强加载 | 内容 |
|---|---:|---:|---|
| 16.1 20B72 | 16 | 0 | CGF 的 ActivityKit 元数据、状态、迭代器及更新和结束等方法 |
| 16.0 20A360 | 75 | 2 | ActivityKit 70 处，其中 54 处仅有私有路径同名导出。另有 SwiftUI fontDesign 2 处和 StoreKit 转化值 3 处。MAIN 与 CGF 各缺一个公开 ActivityKit 加载 |

minos 和 plist 沿用 16.0，实际验证下限为 16.2。没有在 16.0、16.1、16.3 或 16.6.1 运行本次构建。

## 独立宿主和评审项

最终宿主均使用 `app=chatgpt342`，不取原包，`CC_TEST_HOST=1 CC_OS_GROUPS=profile,os,c,d,g,h`。每组独立模拟器，profile 沿用 A 的四项测试与 100/94 秒参数。两次 os 组的 libsystem.tsv 与上述同系统探针文件逐字节相同。

| 系统 | run | c | d 含 safety | g | h | os | std342 / ui342 / vision342 / objc342 | 合计 |
|---|---:|---:|---:|---:|---:|---:|---|---:|
| 16.2 | 51936989761 | 60 | 85 | 98 | 138 | 21 | 12 / 14 / 9 / 19 | 456/456 |
| 16.4 | 51937178976 | 60 | 85 | 98 | 138 | 21 | 12 / 14 / 9 / 19 | 456/456 |

两侧都读到预期的静态数组头，原生 retain/release 入口数依次为 0 和 50。libc++ 主动终止分支未触发。

### 任务取消

早期 16.2 的 51935711897 中 objc342 通过 19 项，std342 通过 9 项，最后一条为 nativeCancel，运行记录中进程消失，缺少崩溃摘要。不能据此判定是重入死锁或特定崩溃，也没有外部取消结果。相同代码 16.4 的 51935727003 四项共 54/54。51936690455 是调整前的 16.2 通用宿主 402/402，未覆盖上述失败。

`eb0bf68` 在 16.4 之前避免从取消回调重入 cancelAll，依靠结构化取消，并在组销毁前等待消费者退出。自取消在后台任务中执行。外部两项用 continuation 使提交方暂停，分别由另一个任务与 DispatchQueue.global 普通线程取消。两项均确认取消来源、所属任务状态及已有子任务收到取消。主队列独立执行 CCRoundLog 的 7.7 秒超时检查。

- 16.4 保留原回调及同步拒绝要求。三种取消均为 `rejected=true lateCancelled=0`。
- 16.2 三项均为 `rejected=false lateCancelled=1`。这里放弃 addTaskUnlessCancelled 同步拒绝的保证，实测新增子任务在计数器处已取消。检查要求拒绝或在观测点收到取消，未取消的新增提交会失败。不能保证执行闭包第一条指令时就已取消。测试位置和实现同时变化，未单独证明初次失败的原因。

## 应用进程证据

各项均为 sim.yml，`taps=none`，无登录或脚本点击。逐项对照 JOB A 的 223 至 226 请求，wait、dump_at 和 extra 保持相同。bare 设 CC_BARE=1，不开启 UI dump 或自测。a 含前后台切换，b 含 safety，f 含 tabreplacement。表头给出每次通过的断言数，表内为 run ID。

| 应用 | iOS | bare 60 秒 | a 183/183 | b 256/256 | f 139/139 |
|---|---|---:|---:|---:|---:|
| 1.2026.328 | 16.2 | 51940777997 | 51943220417 | 51945348834 | 51949054421 |
| 1.2026.328 | 16.4 | 51941567701 | 51945180847 | 51947421218 | 51949998331 |
| 1.2026.342 | 16.2 | 51939877078 | 51942631260 | 51945198150 | 51947657702 |
| 1.2026.342 | 16.4 | 51940921999 | 51943355911 | 51946900365 | 51949670064 |

- 以上 16 次均一次完成。复查 runtime、launch、running、checks、各测试文件和诊断。系统 build 与应用版本相符，lib、obs 的提交号匹配中继记录，`obs resolve base=1111 update=11 dynamic=1111111`。每次启动与结束的 PID 相同。未见崩溃摘要、缺失符号或致命诊断。每个应用与系统组合的应用内自测为 578/578，四组共 2,312 项。每组检查的是同一批兼容组件。
- 四次 bare 均显示未登录欢迎页。每次第 10、20、30、40、50 秒与 60 秒末图的 RGB 像素完全相同。同应用跨系统的差异限于底部 Home 指示条。328 有条款页脚，342 没有。
- 四次 a 的最终截图均为欢迎页上的系统通知权限提示，未选择。b、f 均为未登录界面，342 的 16.4 b 显示分开的邮件与电话入口，328 的 16.4 f 显示黑色底栏和关闭按钮。未推断布局变化的原因。a、b、f 的 wait / dump_at 秒数分别为 236 / 230、260 / 251、200 / 194。
- 16 份 images.txt 均看到 CGF、XPLAT 和 libGPTCompat16，未看到 EXP 或 FIN。后两件经过重打、回读与静态解析，未证明 dyld 实际加载或使用。FIN 还依赖 CGF、XPLAT、EXP、LinkKit 等应用框架，本轮独立宿主不引入应用文件。

### 342 欢迎页页脚

静态复核指向应用自身增加的显示条件。两版原始 ChatGPT.framework 都有 LoginDisclosureFooter。342 的该视图 body 通过 `+0x22c9eb0` 引用 `+0xb7280a0` 的文案。342 新增 `showsLoginDisclosureFooter`，`+0xb723460` 的开关名为 `chatgpt-ios-show-login-disclosure-footer`，初始化 `+0x2242fa0` 写入的默认值为 false。328 不含这个开关。342 在 `+0x22c7534` 附近检查页面变体。变体值为 1 时隐藏页脚，其他情况下取内容结构的 `+0x21` 字节，在 `+0x22c75b4` 写入按钮区的 includesDisclosureFooter。该位不为 1 时，`+0x22c9990…0x22c99cc` 构造 Optional.none。328 对应分支在 `+0x1ce0494` 直接取 true。

一次独立参考运行 51935623388 使用 `ref.yml`、iOS 18.6 和 `script=bare`，只做模拟器平台适配与签名。未注入自动化库或兼容库，refprep.txt 各映像均为 weakened=[]。进程存活，但第 5 至 60 秒的 12 张截图均为 “Something went wrong”，不能据此验证欢迎页。按静态条件，342 缺页脚符合原应用默认分支，不强制补画。未观察运行时开关实际值，也不能推断其他 Markdown 渲染正常。

## 已知降级与边界

- 16 次应用日志均记录四个图表视图换为占位，六个 Metal 3.2 效果库超出支持范围。未实测这些功能的最终体验。16 上 Vision 前景分割回退为空，部分文本、工具调色板和无障碍效果有限。
- 16.2 用旧接口处理滚动回弹和安全区，部分安全区按完整处理。部分弹层、菜单交互采用系统默认，圆形按钮边框回退胶囊，固定宽橡皮使用默认宽度。StoreKit 周期构造依赖已核实的字段布局，不符时会终止。
- 替代 PurchaseIntents 序列不发送事件，offer 为 nil，billingIssue 仅作本地比较，前台交接请求抛出 CancellationError。这些替代在较新系统也生效。没有模拟交易或授权。
- 保留 JOB A 的弱空策略，包括 342 新增的 154 个名称。无法覆盖全部间接调用。既有 IntentProjection 动态下标仍可能触发断言。未处理评审记录的高版本 Picker 所有权风险和无障碍矩形快照限制。详见 [JOB A 交接](HANDOFF.md#342) 与 [JOB C 交接](HANDOFF_os.md)。

## 两个设备包的制作步骤

由 lead 在本工作树用 PowerShell 7 执行。下列命令将两版的补丁分别写入忽略目录 `.ci/local/chatgpt328` 和 `.ci/local/chatgpt342`。未打包的输入只读，输出目录在仓库和原包之外。标签暂取 s14，如目录或目标文件已被使用，请指定新的标签。要求 PATH 中的 `python` 是 Python 3，当前环境可使用下方路径。

两版使用相同的五个键和相对路径，逐件传给 `tools/patch_bin.py`。不能互换两版的补丁或报告，也不能沿用 s13 的补丁。

| 键 | 相对 ChatGPT.app 的原始路径 | 补丁名 |
|---|---|---|
| MAIN | ChatGPT | MAIN.patched |
| CGF | Frameworks/ChatGPT.framework/ChatGPT | CGF.patched |
| XPLAT | Frameworks/OpenAIXPlat.framework/OpenAIXPlat | XPLAT.patched |
| EXP | Frameworks/ExperianIDVerifySDK.framework/ExperianIDVerifySDK | EXP.patched |
| FIN | Frameworks/ChatGPTFinanceExperianImplementation.framework/ChatGPTFinanceExperianImplementation | FIN.patched |

```powershell
# pwsh.exe 7
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath 'D:\AI\chatgpt\wt_int'
$env:PATH = "$HOME\.cache\codex-runtimes\codex-primary-runtime\dependencies\python;$env:PATH"
$tag = 's14'
$dl = (Resolve-Path '.ci/results/int022_build/gptcompat16/iphoneos').Path
$payloads = [ordered]@{
    chatgpt328 = 'D:\AI\chatgpt\new\x\Payload'
    chatgpt342 = 'D:\AI\chatgpt\v342\x\Payload'
}
foreach ($app in $payloads.Keys) {
    $src = $payloads[$app]
    $bundle = Join-Path $src 'ChatGPT.app'
    $data = "apps/$app/data"
    $out = Join-Path $PWD ".ci/local/$app"
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    $cfg = python -I tools/app_profile.py --app $app --json | ConvertFrom-Json
    if ($LASTEXITCODE -or !$cfg) { throw "Profile $app" }
    python -I tools/compat_plist.py --app $app --check "$bundle/Info.plist"
    if ($LASTEXITCODE) { throw "Source $app" }
    foreach ($pair in $cfg.BINARIES -split '\s+') {
        $key, $relative = $pair -split '=', 2
        python tools/patch_bin.py "$bundle/$relative" "$out/$key.patched" `
            "$data/genuine_$key.tsv" "$data/relocated_$key.tsv" --report "$out/report_$key.txt"
        if ($LASTEXITCODE) { throw "patch_bin $app $key" }
    }
    python -I tools/verify_package.py --app $app --bundle $bundle --patched $out --compat $dl
    if ($LASTEXITCODE) { throw "Preflight $app" }
}
./tools/make_ipa.ps1 -App chatgpt328 -Tag $tag -Src $payloads.chatgpt328 -Patched "$PWD/.ci/local/chatgpt328" -Dl $dl -OutDir 'D:\AI\chatgpt'
./tools/make_ipa.ps1 -App chatgpt342 -Tag $tag -Src $payloads.chatgpt342 -Patched "$PWD/.ci/local/chatgpt342" -Dl $dl -OutDir 'D:\AI\chatgpt'
```

只取 **51936974040** 的 `libGPTCompat16.dylib`、`libswiftObservation.dylib`、`libswiftSynchronization.dylib`，排除 pass0 和模拟器库。本地每版五个补丁和三个库的校验表位于 `.ci/local/<app>/inputs-51936974040.sha256`。三库 SHA-256 按上述顺序为

```text
4cc1e2db328dcf689249d5842680e994b70299ad2a0d8273e7973eef200d1246  libGPTCompat16.dylib
59746f7b69d61f63cdf67da91a82f06d82373d07040df0d9fd40ff4774a509e1  libswiftObservation.dylib
8aa5992cdca3094a5a139686894b7ffbcfe62bc42db5a7855b90f9c350731f7a  libswiftSynchronization.dylib
```

`make_ipa.ps1` 在创建暂存目录前重做上述预检。显式指定 Src 或 Patched 必须同时指定 Dl。预检按当前原包及配置重打后逐字节比对每一件，核实设备平台、安装名、绝对值、各自提供库的强绑定和原强改弱项。实测接受 328 的 1,534 处与 342 的 1,616 处必需绑定，拒绝错版 MAIN、旧库、缺少 Dl 的调用。PowerShell 7 语法检查通过。脚本排除 PlugIns、Extensions、Watch 和 `*.imports.txt`。预期输出为 `D:\AI\chatgpt\ChatGPT_1.2026.328_ios16compat_s14.ipa` 与 `D:\AI\chatgpt\ChatGPT_1.2026.342_ios16compat_s14.ipa`，本次未制作 IPA。
