# JOB C · iOS 16 小版本兼容交接

**设备包必须用合并后的 profile 重新运行 patch_bin.py，替换 MAIN、CGF、XPLAT、EXP、FIN 全部五个二进制。请勿沿用 s12/s13 的补丁二进制。** 合并后从所有 profile 重新构建，配套替换同一构建产生的 libGPTCompat16、libswiftObservation、libswiftSynchronization。各应用单独复跑下述检查。这里不制作 IPA。

## 复跑方法

在 macOS CI 运行 `os16.yml`，默认依次请求 16.2、16.4、16.0、16.1，单次最多并行三台 runner。新 workflow 尚未注册到默认分支时，已注册的 `build.yml` 设置 `inventory_versions` 即调用同一个工作流，此时只采集清单。普通构建保留 `inventory_versions` 为空，产物 `gptcompat16/iphoneos/compat.jsonl.gz` 记录三个最终设备库的安装名、加载命令、导出和未定义绑定。中继请求示例为

```json
{"workflow":"build.yml","note":"iOS inventory","inputs":{"inventory_versions":"[\"16.2\",\"16.4\",\"16.0\",\"16.1\"]"}}
```

用一个命令检查一个 profile。将 APP 和 BUNDLE 改为合并后的应用键和树外解包的 .app 根目录。设备库参数也可使用三库目录。省略尚未取得的版本，仅传确有 `exports.jsonl.gz` 的版本，按需添加多个 floor 参数值。

```bash
python3 tools/os16_floor.py --app "$APP" --bundle "$BUNDLE" --compat "$BUILD/iphoneos/compat.jsonl.gz" \
  --baseline "$SCAN/os16-16.4/exports.jsonl.gz" --floor "$SCAN/os16-16.2/exports.jsonl.gz" \
  --libsystem "$SCAN/os16-16.4/libsystem.tsv" "$SCAN/os16-16.2/libsystem.tsv"
```

工具用 profile 的真实表重跑补丁，核对每份报告与仓库相符，解析主程序、所有保留的 Frameworks 及三库。临时补丁只在忽略的 `.ci/local/` 下，输出 `.ci/local/<app>/floor-16.x.tsv`。按加载路径和符号分别计算，检查强加载的空依赖、原始强绑定和由强降弱后意外为空的绑定。37 个协议描述符和项目已有的可空默认实现单独统计。其他原始弱导入只列出，不能据此保证调用路径都有可用性检查。

`os16_macho.py` 读取 arm64 Mach-O 的导出 trie、整库重导出、逐符号转发与改名，同时区分经典 bind/lazy bind 和 chained fixups。运行时遍历不离开 RuntimeRoot。对普通两级绑定从指定库出发，重导出递归防环，不把另一个库里有同名导出算成成功。TSV 的 `lost` 表示只在基线满足，`provider_changed` 表示重导出路径仍能找到该符号但最终提供者不同，`relocated` 仅供人工选择新绑定库。特殊 flat/weak lookup 只验证依赖闭包中的存在性，不模拟加载顺序、弱定义竞争或运行期 dlopen。模拟器符号表不能完全代表设备共享缓存。

首轮 os004_scan 尚无 libsystem.tsv，需从相同 build 的独立宿主 os 或设置 `CC_LIBSYSTEM=1` 的启动结果取对应文件。RuntimeRoot 的 libSystem.B 通过三条模拟器重导出链转到主机 kernel、platform、pthread 库，两个版本最初各有 447 处强导入无法单靠文件枚举。用独立进程对 libSystem.B 句柄查询这些去重后的 198 个名字，TSV 保留探针来源。可用 `python3 tools/os16_device.py --tbd "$SDK/usr/lib/libSystem.B.tbd"` 独立核对 16.2 设备 SDK，多文档 arm64-ios 结果 198/198。若其他应用出现新的宿主转发符号，运行 `python3 tools/os16_device.py --merge .ci/local/<app>/floor-16.2.tsv`，复核小清单增量后重新运行对应探针。

新增 profile 时按唯一的短库名和符号复核缺口。真缺失项添加到 `apps/<app>/data/genuine_K.tsv`，确认能从其他库取得且 ABI 一致的项写 `relocated_K.tsv`。如有新的缺口，先实现并检查别名、弱引用及其调用条件，再按 `gpt/PROFILES_READY.md` 重建报告、重新构建、复跑上面的命令。不要把整份系统表或二进制放入 git。

## 模拟器

`sim.yml` 新增 `runtime`，默认 16.4。可传版本或 build。脚本检查运行时可用且 build 一致。独立宿主可按原方法传单组 `CC_SELFTEST`，也可由 `tools/os16_hosts.sh` 在一次构建中依次开不同设备，子目录分别保存结果。独立宿主不取应用。示例为

```json
{"workflow":"sim.yml","note":"16.2 host","inputs":{"app":"chatgpt328","runtime":"16.2","taps":"none","tag":"hosts162","extra":"CC_TEST_HOST=1 CC_OS_GROUPS=os,c,d,g,h"}}
{"workflow":"sim.yml","note":"16.2 first screen","inputs":{"app":"chatgpt328","runtime":"16.2","taps":"none","tag":"bare162","wait":"60","dump_at":"54","extra":"CC_BARE=1 CC_QUICK=1 CC_LIBSYSTEM=1"}}
```

应用启动测试仅观察未登录首屏，不点击。核对 screen.png、running.txt、checks.txt、诊断与崩溃摘要。ObjC 和 SPI 差异复核见 [docs/os16_objc.md](docs/os16_objc.md)。未提供 iOS 16.2 设备崩溃日志。

## 已测系统差异

清单 run 51923721241（`d4ce23b`），各 job 独立。16.3 额外尝试导致聚合状态为 failure。Xcode 16.4 对 20D47 的原文为 `iOS 20D47 is not available for download.`，未取得 16.3 证据。成功的四项均启动了模拟器并跑了无应用的 ObjC/SPI 探针。

| iOS | build | arm64 系统映像 | 直接导出 | 单符号转发 |
|---|---|---:|---:|---:|
| 16.0 | 20A360 | 2,103 | 1,474,127 | 1,473 |
| 16.1 | 20B72 | 2,108 | 1,493,678 | 1,473 |
| 16.2 | 20C52 | 2,114 | 1,512,130 | 1,473 |
| 16.4 | 20E247 | 2,149 | 1,552,754 | 1,788 |

用 971e2bb 的表重打 328，配 s13 设备库，检查 12 个映像、25,430 条去重符号导入和 517 条加载依赖。16.4 可解析而 16.2 不可解析的强导入为 **189 处、103 个不同符号**，均无其他提供者。三库无上述强缺口。按二进制依次为 MAIN 32、CGF 98、XPLAT 37、EXP 2、FIN 20。五份 genuine 表的新增行给出全部精确名字。另有 LinkKit 原生弱引用 presentationBackground 及其不透明类型描述符，和旧兼容库弱引用 StoreKit 的周期构造器。未修改 LinkKit，未验证其所有调用点。

| 框架 | 不同符号 | 绑定处 | 兼容处理 |
|---|---:|---:|---|
| libswiftCore | 45 | 124 | 22 对按寄存器传参的 retain/release 及绝对符号 `__swiftImmortalRefCount`。系统有对应入口时转发，否则走保寄存器的原生 ARC 调用。另覆盖同族其余三对入口。静态数组头的第二个字需要绝对值，使用强数据绑定，禁止函数桩。 |
| SwiftUI | 40 | 47 | scrollBounceBehavior、menuActionDismissBehavior、presentationBackground、presentationCornerRadius、presentationCompactAdaptation 两个重载、presentationContentInteraction、presentationBackgroundInteraction 和相关类型，另有 safeAreaRegions setter、ButtonBorderShape.circle。 |
| StoreKit | 10 | 10 | PurchaseIntent、PurchaseIntents、对应元数据与协议一致性、billingIssue。另修复已有五个周期 getter 在 16.2 上触及不存在的 init(unit:value:)。 |
| AppIntents | 4 | 4 | ForegroundContinuableIntent 的协议、基础一致性、请求函数和 async 指针。 |
| PencilKit | 3 | 3 | PKEraserTool 的固定宽 bitmap 枚举标签、宽度范围和带宽度构造器。 |
| libc++ | 1 | 1 | `__libcpp_verbose_abort` 有原生入口时尾调用，缺失时保留终止契约，未在自测里调用。 |

**选择 16.2 作为本轮下限。** 对最终三库和 328 补丁做纯静态差分，按 16.4 可解析的强项计数，排除两侧共同缺少的宿主转发项。16.1 还缺少 16 个 ActivityKit 强符号，包括 ActivityContent、状态和迭代器元数据、带异步记录的更新及结束方法。16.0 缺少 77 个强项。MAIN 和 CGF 各有一个无法满足的公开 ActivityKit 加载命令，另有 70 处 ActivityKit 符号绑定，其中 54 处同名项只在私有安装路径。此外还缺两个 SwiftUI fontDesign 和三个 StoreKit 转化值。用同一套绑定同时支持私有与公开框架，需要另外处理整组 Swift 泛型、见证和异步 ABI，不能靠弱加载保证。未在 16.0、16.1 验证独立宿主或应用。原项目的 minos 16.0 和 plist 声明未上调，不能据此认定可运行。

## 兼容行为与限制

- 16.4 的 SwiftUI 修饰符由 Synchronization 中的入口经可用性判断调用系统实现，避免同镜像别名递归。16.2 通过 UIScrollView 处理回弹，通过旧开关处理空或完整安全区。部分安全区按完整处理。背景应用在内容上，弹层圆角、适配方式、背景交互、内容交互、菜单保持打开服从旧系统默认值。没有验证每种弹层外观和手势。圆形按钮边框回退为胶囊。
- 固定宽度橡皮使用 bitmap，宽度范围 1…100 供调用方显示，实际使用系统默认宽度。没有模拟交易或授权。替代的 PurchaseIntent 序列结束而不发事件，billingIssue 为本地比较值，前台交接请求抛出 CancellationError，不执行 continuation。使用这份新表时这些功能限制也影响较新系统。周期构造只接受经反射核对的两字段布局。布局不符时非可选 getter 无安全返回值，会报错终止。
- 原有 37 个可空的协议及关联类型描述符保留。工具将多处引用和默认实现分别列出。设备包及设备实际加载行为均未验证。本轮只检查未登录启动。

## 复现和回归过程

1. 16.2 独立宿主先行。51923352250 的 c 组 60/60。51923369400 的 d 组中 map 通过 8 项后触发超时，另 75 项通过。未放宽超时限制。51925422882 的 g 组 98/98，h 组 137/138，五次键盘均出现。16.2 把 Bool KeyPath 打印成类型，旧的 cached.source 断言按字段名搜索失败。仅改模拟器测试，在实际 setter 的同步变更前后计数，按写入序号分别验证外部和 onChange 两种来源。只在系统确实只显示类型时接受未命名字段。
2. 16.2 未点击启动 51927083610（`b9f915d`，已含部分候选修复，尚未重绑 ARC）在装载时中止。crash_summary.txt 记录 DYLD code 4，`Symbol not found: __swiftImmortalRefCount`，引用者是 ChatGPT 主程序，期望库是 libswiftCore.dylib。此证据仅解释该次模拟器启动失败。
3. 51925422882 的 arc16 在 16.2 读到空数组头为 `0x80000004ffffffff`，原候选值 `0x80000000ffffffff` 不符。51927575517 的 16.4 原生导出也验证了前者。该次 16.4 的 c、d、g、h 全过，但新增自测发现原生 retain_x1 会把对象返回 x0，且旧的 _disableSafeArea 不能验证新接口的 setter。已修正旧系统转发的 x0 语义并分别读取两种安全区接口。release 仍保护 x0。
4. 51929006680（`d52c3d4`）16.2 五组 402/402，51929286168 观察到未登录欢迎页。下列最终结果单独来自 `717b78b`。

## 最终代码 717b78b 的验证

- ChatGPT 1.2026.328 未点击启动在 16.2 的 `os015_bare162` 51933220467（20C52）和 16.4 的 `os014_bare164` 51932135921（20E247）均成功。两版 launch 日志确认应用版本和库提交号，`obs resolve base=1111 update=11 dynamic=1111111`。每版 `launch.txt` 与 `running.txt` 中进程号一致，未见崩溃摘要，checks.txt 为 0 failed。人工核对 `screen.png` 显示完整未登录欢迎页。每版第 10、20、30、40、50 秒及 60 秒观察结束时的截图共 12 张，SHA-256 全部一致。没有点击或进入后续页面。
- 设备构建 `os016_finalbuild` 51933292647 成功。compile.txt 记录 844 个 F/A 目标，844 个真实实现，0 个桩，missing exports 为 0。missing_exports.txt 为 0 字节，复跑 check_exports.py 得到 failures 0。从最终设备库复读的静态引用计数绝对导出为 `0x80000004ffffffff`。
- 独立宿主 `os013_hosts162` 51931050453（20C52）和 `os012_hosts164` 51930168557（20E247）均成功。每版 c 60/60、d 85/85（含 safety 24 项）、g 98/98、h 138/138、os 21/21（arc16 3、os16ui 8、os16intents 10），各 **402/402**。两版 map 均为 10/10。两版 cached.source 均区分出外部与 onChange 写入。ARC 原生入口数依次为 0 和 50，空数组头都与兼容库绝对值相同。未触发 libc++ 主动终止。
- 依据这两次宿主的 `sim-result/os/libsystem.tsv`，两版分别通过 RTLD_FIRST 核实 198/198。用同一探针数据对照旧表和新表，16.2 未回答强导入从 189 降到 0。最终 12 个映像共 25,521 条去重符号导入，三库自身的导入表条目数依次为 1,977、174、82。两侧各 447 个强项和 4 个弱项有探针证据。16.4 和 16.2 均无无法加载的强依赖，未出现通过改弱意外置空的绑定。

```text
chatgpt328 unique_imports=25521
16.4 (20E247) -> 16.2 (20C52)
unanswered=0 missing_loads=0 lost_strong=0 lost_weak=42 unexpected_null=0 reserved_descriptor=45 reserved_default=2 compat_weak_null=654 other_weak_null=147 weak_missing_loads=19 baseline_unanswered=0 baseline_missing_loads=0 baseline_probed_S=447 baseline_probed_W=4 probed_S=447 probed_W=4
```

42 个仅在 16.4 解析到的弱导入包括 LinkKit 的 2 项、libGPTCompat16 的 StoreKit 周期构造与 safeAreaRegions getter 各 1 项、libswiftSynchronization 的 38 项 SwiftUI 引用。三库使用这些系统实现的入口受 iOS 16.4 可用性判断保护。其余两侧都可空的导入见上述分类，45 处描述符引用对应项目保留的 37 个名字。未验证所有弱导入调用点。

复用这批中继产物时，在仓库根目录执行以下命令。换应用只需换 `--app` 和 `--bundle`，合并重建后把 `--compat` 指向新产物。若重新采集了系统清单，可直接用开头的通用命令。

```bash
python3 tools/os16_floor.py --app chatgpt328 --bundle 'D:/AI/chatgpt/new/x/Payload/ChatGPT.app' \
  --compat .ci/results/os016_finalbuild/gptcompat16/iphoneos/compat.jsonl.gz \
  --baseline .ci/results/os004_scan/os16-16.4/exports.jsonl.gz \
  --floor .ci/results/os004_scan/os16-16.2/exports.jsonl.gz \
  --libsystem .ci/results/os012_hosts164/sim-result/os/libsystem.tsv .ci/results/os013_hosts162/sim-result/os/libsystem.tsv
```

## 合并注意事项

- 改动的共享工作流为 `.github/workflows/build.yml` 和 `sim.yml`，分别增加可选清单入口、设备库绑定清单与测试，以及 runtime 输入。新工作流为 `os16.yml`。
- 现有 `tools/aliases.py` 增加 PurchaseIntent 和 ForegroundContinuableIntent 的映射，`build.sh` 编译新增的 SystemPresentation，`symkind.py` 与 `patch_bin.py` 保留静态引用计数的强数据语义。后者还改为在原缓冲区查找符号名结尾。用旧表复核五个输出逐字节一致。重新生成 MAIN 和 EXP 报告时也补入了旧报告遗漏的既有 _swift_task_isCurrentExecutor。
- 现有 `tools/sim_run.sh` 和 `test_host.sh` 共享运行时选择并支持分组、探针和分目录收集结果。保留产物白名单，不收集应用资源。新增 `tools/sim_runtime.sh`、`tools/os16_*` 及 `gpt/test_os16_*`。`gpt/test_profiles.py` 的 328 固定 F/A 计数从 758 更新到 844，合并后应继续只按 328 的报告核对该数。
- 现有 `shim/G_StoreKit.swift` 调整周期构造，`ObsDyn.swift` 调整字段读取辅助函数，`T_CodexFocus.swift` 调整上述自测。新实现及测试集中在 `shim/OS16*`、`shim/T_OS16*` 与 `vendor/Synchronization/SystemPresentation.swift`。应用侧只改 `apps/chatgpt328/data/` 的五个 genuine 表和五份报告。
