# Claude 的系统配置、资源与 Objective-C 兼容性

本文的核验范围为本地只读的 1.261223.19、四个拟保留映像、SDK 接口和注明的构建产物。地址均为主程序相对 `__TEXT` 的十六进制偏移。标题中的证据标记适用于该节各行。

## 已核验 · 包清单和签名

| 信息源 | 观察结果 |
|---|---|
| 主包 Info.plist | `com.anthropic.claude`，可执行文件 `Claude`，版本 1.261223.19，内部版本 51494958882，MinimumOSVersion 18.0，DTSDKName iphoneos27.3。要求 arm64，支持 iPhone 和 iPad。手机支持竖屏和两种横屏，平板还支持倒置。 |
| 界面 | `UILaunchStoryboardName=LaunchScreen`。支持多场景。静态 scene 表只列出 CarPlay 的 `CPTemplateApplicationSceneSessionRoleApplication`、`CPTemplateApplicationScene`、`ClaudeCarPlaySceneDelegate` 和配置名 `ClaudeCarPlay`。没有普通应用场景的静态 delegate 项。 |
| 入口和后台 | 两个注册 scheme 为 `claude` 和一条 Google 回调标识，后者省略具体值。另有 8 个可查询 scheme。NSUserActivityTypes 有项目、会话及 INSendMessageIntent。后台模式为 audio 和 remote-notification。未列 BGTaskSchedulerPermittedIdentifiers。 |
| 隐私声明 | 有摄像头、麦克风、照片写入、前台及始终位置、Face ID、联系人、HealthKit 读写、AlarmKit、日历和提醒事项完整访问说明。主清单及 37 个主包本地化 InfoPlist.strings 均有对应 FullAccess 文案，均缺少旧版 NSCalendarsUsageDescription 和 NSRemindersUsageDescription。未声明照片库读取用途。 |
| 主程序 LC_CODE_SIGNATURE | 解析 SuperBlob 的 XML entitlements 槽 5 得到 13 个键。含应用和团队标识、3 个钥匙串组、1 个应用组、10 个关联域、推送环境、时效性和通信通知、CarPlay 语音会话、HealthKit、Apple 登录、App Attest 环境及年龄范围。未输出标识、组、域及环境取值。 |

**推断与打包建议。** 保留原启动故事板、URL 声明和后台模式。将主包 MinimumOSVersion 调整到 16.0。直接沿用对应 FullAccess 的原始文案补两个旧用途键，并同步核查 `InfoPlist.strings` 的本地化。原有 `ObjC17.m` 将完整日历授权 API 转到旧接口，旧系统可检查这些键。只写日历在 16 上没有相同权限粒度，新实现直接回报不支持。没有尝试授权。照片写入文案不能推导读取用途。清单和原签名不能证明系统服务在重新打包后仍然可用。

## 已核验 · 资源目录

排除 `PlugIns`、`Watch` 和 `Extensions` 后，扫描到 9 个 Assets.car。只在内存解析 BOM 的 FACETKEYS 和 RENDITIONS，按布局 1017、Identifier 及 TLV 1018 第 16 字节处的 little-endian Float32 统计符号模板。没有导出图形或替换资源。

| 目录 | 不同名称 | 条目数 | 模板版本 |
|---|---:|---:|---:|
| 主包 | 8 | 24 | 4 |
| ClaudeSparkSymbol 资源包 | 1 | 9 | 3 |
| GooglePlacesSwift 资源包 | 5 | 105 | 1 |
| 其余 6 个目录 | 0 | 0 | — |

**推断。** 本批 138 条没有旧移植中出现缩放异常的版本 7。未据此增加全面缩放钩子。版本号不足以证明 iOS 16 CoreUI 能正确渲染。

**CI 核验。** 51931213359 的 shot_10.png 和 screen.png 中，欢迎页的橙色标志、文字和主插画完整可见。其他界面的图标没有逐项验证。

## 已核验 · ObjC 静态扫描

第一阶段在内存中将 `tools/objc_gap.py` 的 BINS 指向 MAIN、GMAPS、BRIDGE 和 LINK，再运行 `cmd_app`。第二阶段在 `APP=claude` 下直接执行 `python tools/objc_gap.py app <Claude.app> --data apps/claude/data/objc_app_objc.tsv`，跳过 profile 中明确去掉的 Sentry。工具识别短桩后，20,401 条选择器散列及标志逐行匹配第一阶段的手工校正表。下表记录的是各映像去重值，不能直接相加得到跨映像总数。

| 映像 | selector 引用 | 自定义类 | 分类 |
|---|---:|---:|---:|
| MAIN | 11,475 | 3,590 | 26 |
| GMAPS | 11,990 | 2,334 | 28 |
| BRIDGE | 9 | 1 | 0 |
| LINK | 715 | 122 | 0 |

- 并集为 20,401 个 selector，14,576 个有应用侧方法定义。静态工具识别 539 个外部类和 136 个系统库路径。原工具标记 10,895 个代码引用。
- 原 `tools/selcallers.py` 按 32 字节步进。MAIN 的 `__objc_stubs` 长 103,416 字节，实际是 8,618 个连续 12 字节条目。逐个解码 `adrp x1`、`ldr x1` 和 `b`，再由 `__text` 的 B/BL 反查，8,618 个目标均有引用。并入原标记后新增 5,064 个 selector，合计 15,959。另三个映像按 32 字节布局检查，分别有 9,321、9、436 个条目。例子为 MAIN `+0x25d144c` 调用 `+0x3938d50`，指向 `__objc_selrefs +0x4bb8380` 的 `isDeviceCertifiedFor:`。
- 使用 `tools/objc_new_api.py` 生成的本地 SDK 全表 `scratch_objc/r1/api_all.tsv`。取版本高于 16.6、未标 unavailable、selector 有代码引用、类名有导入的类或分类成员，得到 109 个不同的「类、正负号、selector」组合，42 个没有旧应用 M 级记录。另有 60 个协议和 selector 组合。此交集只表示有同名调用和类引用。
- 以 `objc_gap.py cand` 交叉检查旧 18.6 / 16.4 运行时差集，只统计同时有新应用静态代码标记和直接类导入的行，得到 M 77、W 3、I 67。缓存按旧应用筛过，不能用它的总数推断 Claude 的完整缺口，也不能借此证明收到消息的实例类型。这是第一阶段的估计，第二阶段实测见下节。
- 对比 genuine 表和 s13 导出，11 个强缺失类中 8 个已有同名导出，分别为 AVAudioApplication、AVCaptureDeviceRotationCoordinator、ASWebAuthenticationSessionCallback、UITab、UITextSelectionDisplayInteraction、UIUpdateActionPhase、UIUpdateInfo 和 UIUpdateLink。其余 3 个为 ASSettingsHelper、PKToolPickerItem、PKToolPickerInkingItem。另有 5 个弱缺失类，分别为 MKReverseGeocodingRequest、AVAudioSessionDeactivationContext、UIGlassEffect、UIScrollEdgeEffectStyle 和 UIScrollEdgeElementContainerInteraction。

### CI 核验 · Claude 的运行时差集

`cb036_objc` 51932867257，a4f77ba，apiscan.yml，app=claude。独立盘点进程在 iOS 18.6（22G86）与 16.4（20E247）分别载入系统库。两边各有 20,401 个 selector 散列和 14,208 项查询。SDK 头文件扫描日志的 179 项均为 0 errors、0 unparsed。SDK 与运行时版本不覆盖 27.3 的全部新增 API。

- 16.4 未加载 AlarmKit、DeclaredAgeRange、FinanceKit、FoundationModels、Symbols，18.6 未加载其中的 AlarmKit、DeclaredAgeRange、FoundationModels。两个系统共有 43,725 个类。以这些类的最上层实现统计，18.6 新增 2,518 个命中选择器的成员，其中公开类 405 个。16.4 缺少 16 个直接导入类（11 强、5 弱），名称与上述静态表一致。那 5 个弱类在 18.6 也未出现。
- [完整候选表](../apps/claude/data/objc_candidates.tsv) 按工具的 M、W、I 分级。M 是按部署目标需要复核的方法，W 晚于部署目标，I 为信息项。K 另列缺失类。复查命令为 `python tools/objc_gap.py cand .ci/results/cb036_objc/api/rt/api_app.tsv.gz .ci/results/cb036_objc/api/rt apps/claude/data/objc_app_objc.tsv --tsv .ci/local/objc_candidates.tsv`。

| 统计口径 | M | W | I |
|---|---:|---:|---:|
| 全部候选 | 241 | 10 | 519 |
| selector 被代码引用 | 178 | 6 | 332 |
| 同时直接导入类名 | 114 | 5 | 80 |

114 项 M 中 73 项与 ChatGPT 328 清单中的 M 完全同名，新增 41 项。按源码复查，21 项由 ClaudeKit.m 对指定接收类提供，6 个 NSObject 无障碍入口只在四个 UI 基类上安装，另 3 项在 ObjC17.m 有对应处理。其余 11 项为 7 个 PencilKit 候选，以及 HKUnit、NSURLSessionUploadTask、ASSettingsHelper、LAContext 各 1 个。

**推断与限制。** 匹配到导入类和同名调用不证明接收者为该类。M 也不等于已复现的异常。PencilKit 自定义工具、HKUnit 努力度量、NSURLSessionUploadTask 续传、系统账户和本机认证相关接口没有由欢迎页测试覆盖。Apple 平台盘点测试系统自身，未将 241 项全部作为已验证的兼容实现。

### 已核验 · 调用点与分支

| 偏移 | 静态证据 |
|---|---|
| `+0x6a2d00` | 以 (2, 26, 0, 0) 调 `+0x39149f0`，零值跳到 `+0x6a2d1c`，越过 `+0x6a2d08` 的 UIGlassEffect 类引用。另两处 `+0xec8aec`、`+0x29b6128` 尚未证实受同类分支保护。 |
| `+0xf0e6c` | 以 (2, 27, 0, 0) 调 `+0x39149f0`，随后 `cbz w0,+0xf0fb8` 跳过 `+0xf0ef4`、`+0xf0f44` 的 topEdgeEffect 和 `+0xf0f64` 的 bottomEdgeEffect。 |
| `+0xf0fc8` | 第二处版本调用，主版本 26，零值跳到 `+0xf0ff8`，越过 `+0xf0fd4` 的 bottomEdgeEffect。 |
| `+0x329d58c` | 以 (2, 18, 4) 调 `+0x32fa3a4`，该处设置第 4 参数为 0 后转到 `+0x39149f0`。在 `+0x329d590` 的零值分支跳至 `+0x329da4c`，越过 setUsesClassicLoadingMode:。 |
| `+0x38a09d8` | 调用 objc_opt_respondsToSelector，后续分支可越过 `+0x38a0a44` 的 cancelByProducingResumeData:。另一处 `+0x3200b90` 的接收者和保护条件未证实。 |
| `+0x425df94` | JSONDecoder 子类 override 表引用配置版 decode 的 Tq，对应实现 `+0x16bbac0`。另在 `+0x16bbb60` 加载 Tq，`+0x16bbb68` 调父类 JSONDecoderCMu，`+0x16bbb88` 间接调用。 |

其余弱类的静态直接引用为 UIScrollEdgeElementContainerInteraction 两处（`+0x6d470c`、`+0x2977650`），UIScrollEdgeEffectStyle 七处（其中 `+0xf0f04`、`+0xf0f78` 在上表 27 分支中），AVAudioSessionDeactivationContext 一处（`+0x25729cc`），MKReverseGeocodingRequest 一处（`+0x2b11068`）。这五个弱类均未检出 `__swift5_typeref` 直接符号引用。

**推断。** 上述版本分支与 iOS 27、26、18.4 可用性判断一致，只覆盖表内局部路径。另有 bottomEdgeEffect 的 `+0x29a7ff4`、`+0x29a8054`，以及 interactiveContentPopGestureRecognizer 的 `+0x25903cc`、`+0x299d924`。未证明这些调用全部受保护。没有将弱导入直接判为安全，亦未给所有导航或滚动实例注入手势。

## 已核验 · 兼容库源码及适用限制

- `ClaudeKit.swift` 按 Foundation.swiftinterface 10765 的顺序实现四项 DiscreteFormatStyle 要求。日期输出边界用有界查找近似，周期性输出可能跳过一次变化。锚定相对日期复用原实现，16 的格式器自行选择单位。货币展示保留既有设置，忽略 notation。UnicodeScalarView 按标量而非字符计算。
- 配置版 JSONDecoder 直出 Tj，将解码策略和 userInfo 复制到新建的基础解码器，保留调用者设置。子类重写不会随之复制。Tq 在 16 没有父类槽，暂留空，未伪造描述符。上表 CMu 分支和应用子类实例化仍须验证。UUID 的 Comparable 描述符绑定在 `__DATA_CONST.__const +0x49ab900`，没有确认直接代码使用，不能保证其可为空。
- Trait 定义对照 UIKit.swiftinterface 535、589。集合读取复用已有副表，场景仅在激活、前台和两种无障碍通知到达时重查部分属性。无法保证完整传播、活动外观或场景捕获通知。Accessibility.swiftinterface 209、214 的两类通知为非 frozen 值，保留 Any? 元素。直接导出协议扩展 post，原公告走已有实现。动态图片开关近似为 Reduce Motion 的反值。
- `ClaudeKit.m` 为被误归入 F 的 17 个常量提供数据存储。12 个 HealthKit 名称只用作查询键，不替换为别的测量类型，不申请权限。iOS 16 的系统查询仍可能返回 nil。性能游戏配置的查询在系统缺方法时返回 NO。切换按钮退化为普通按钮，优先级键不保证实际朗读顺序，外部摄像头标识不保证发现硬件。
- 所有 ObjC 补充方法均以系统缺少该 selector 为前提。UIUpdateInfo 时间按单调时钟和屏幕最高帧率近似。beforeEventDispatch 和 afterCADisplayLinkDispatch 映射到旧兼容层最早、提交前两个阶段。弹簧构造器保留 initialVelocity，按振荡周期近似时长。撤销计数仅区分 0 和非 0，无每条用户信息。writing tools 不活动。无障碍延迟 block 未执行，仅在四类 UI 基类上兼容设置入口，原静态属性保持不变。视频倍率返回 1，不声明支持多声道、静音快门或混音。只写日历请求回报不支持。

**推断与保留项。** PencilKit 自定义工具项、HealthKit 努力度量和新版上传续传仍有风险。ASSettingsHelper、LAContext 的相关功能不在本次工作范围。检查当前兼容实现时优先观察首个窗口、文字输入、弹簧动画、无障碍和 JSONDecoder 子类。独立测试宿主不能证明应用调用 ABI、动态派发及实际屏幕表现。

### 已核验 · Metal 性能查询 ABI 复查

- 原 MAIN +0x25d1440、+0x25d1444 读取 +0x4a4c970 的 _NSDeviceCertificationiPhonePerformanceGaming 地址，+0x25d1448 为 `ldr x2,[x8]`，+0x25d144c 跳向对应的消息桩。仅凭 64 位载入不能区分对象地址和整数。51932867257 的 rt_gained.tsv 给出 NSProcessInfo 的 isDeviceCertifiedFor: 类型编码 `B24@0:8q16`。其参数为有符号 64 位整数。
- 旧替身用了 NSString 指针和对象参数。8e78c5e 改为 NSInteger 与 `B@:q`，仅用本地占位值 -1 表示不支持，保留 NO 返回值，不假设系统实际常量取值。独立宿主新增对第 3 个参数类型的检查。无障碍 direct-touch 选项的回调参数也与原有的 Q 编码对齐为 NSUInteger。

## 已核验 · 构建产物与自测

- 设备构建 `51915910972`。复读 libGPTCompat16.dylib 的 LC_SYMTAB 和各段节表，17 个被报告为 F 的常量中，16 个字符串对象指针落在 `__DATA_CONST.__const`，UIAccessibilityTraitToggleButton 在 `__TEXT.__const`。该历史结果包含一个类型错误，见下文的 ABI 复查。配置版 decode 的 Tj 和无障碍通知协议扩展 post 均在 `__TEXT.__text`。未检出 cc_selftest_claudekit 或 cc_claudekit_methods 设备导出。
- 设备构建 `51934464569`。上述 17 个常量在最终库中为 15 个指针和 2 个整数，游戏性能查询的本地整数值为 -1，切换按钮 trait 为 1。加入标量检查后，`gpt/verify_claude.py` 拒绝旧设备库 51933589572 并接受修正产物。两版导出名称集合相同。
- iOS 16.4 独立宿主 `51934430634` 与最终设备库同源。claudekit 20/20，新增签名断言后仍报 PASS gaming bits=2047。
- iOS 16.4 独立宿主 `51915112798`。初版 claudekit 的 DONE 记录为 14 项通过、0 项失败。覆盖帧时间、地区、撤销入口、常量、配置解码成功和失败、Unicode 标量、两类 trait、通知元素、Reduce Motion 及两类日期。此版本没有后加的六项检查。
- iOS 16.4 独立宿主 `51915636237`。扩展版 claudekit 的 DONE 为 20 项通过、0 项失败，ObjC 检查位掩码 2047。新增六项分别核验性能配置不支持、12 个不同测量标识、两个阶段对象、弹簧初速度、输入相关 selector 与撤销相关 selector。未请求健康数据、日历或硬件访问。
