# JOB C · iOS 16 小版本兼容交接

**设备包必须用合并后的 profile 重新运行 patch_bin.py。请勿沿用 s12/s13 的补丁二进制。** 每个应用使用相同构建产生的三库。这里不制作 IPA。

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
{"workflow":"sim.yml","note":"16.2 host","inputs":{"app":"chatgpt328","runtime":"16.2","taps":"none","tag":"hosts162","extra":"CC_TEST_HOST=1 CC_OS_GROUPS=c,d,g,h,os"}}
{"workflow":"sim.yml","note":"16.2 first screen","inputs":{"app":"chatgpt328","runtime":"16.2","taps":"none","tag":"bare162","wait":"60","dump_at":"54","extra":"CC_BARE=1 CC_QUICK=1"}}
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

**选择 16.2 作为本轮下限。** 16.1 还缺少 16 个 ActivityKit 强符号，包括 ActivityContent、状态和迭代器元数据、带异步记录的更新及结束方法。16.0 缺两个公开 ActivityKit 强加载命令及 70 处符号绑定，其中 54 处同名项只在私有安装路径，另缺两个 SwiftUI fontDesign 和三个 StoreKit 转化值。用同一套绑定同时支持私有与公开框架，需要另外处理整组 Swift 泛型、见证和异步 ABI，不能靠弱加载保证。未在 16.0、16.1 验证独立宿主或应用。原项目的 minos 16.0 和 plist 声明未上调，不能据此认定可运行。

## 兼容行为与限制

- 16.4 的 SwiftUI 修饰符由 Synchronization 中的入口经可用性判断调用系统实现，避免同镜像别名递归。16.2 通过 UIScrollView 处理回弹，通过旧开关处理空或完整安全区。部分安全区按完整处理。背景应用在内容上，弹层圆角、适配方式、背景交互、内容交互、菜单保持打开服从旧系统默认值。没有验证每种弹层外观和手势。圆形按钮边框回退为胶囊。
- 固定宽度橡皮使用 bitmap，宽度范围 1…100 供调用方显示，实际使用系统默认宽度。没有模拟交易或授权。替代的 PurchaseIntent 序列结束而不发事件，billingIssue 为本地比较值，前台交接请求抛出 CancellationError，不执行 continuation。使用这份新表时这些功能限制也影响较新系统。周期构造只接受经反射核对的两字段布局。布局不符时非可选 getter 无安全返回值，会报错终止。
- 原有 37 个可空的协议及关联类型描述符保留。工具将多处引用和默认实现分别列出。设备包及设备实际加载行为均未验证。本轮只检查未登录启动。
