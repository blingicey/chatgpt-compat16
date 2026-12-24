# iOS 16.6.1 回填记录

基线为 wip/gpt 的 0559091 与指定 dl 目录。只使用本地文本、接口、原始 Mach-O 绑定表和指令统计。仓库不包含 app 字节。Windows 上没有 Xcode，下列实现均需 macOS CI 编译、导出复核和设备验证。

## 先看这里

以源代码为准，本包为 **224** 项写了实现路径，包括原有的 142 个函数/访问器、2 个异步指针、80 个数据项。其中 17 项用明确的装饰名导出，余下 207 项由 Swift 及配对脚本处理。这里统计的是计划覆盖，尚无本轮苹果平台产物，不能声称强导入已清零。每条原始符号、demangle、镜像、引用数和处理文件前缀见 missing_classified.tsv 的 plan 列及同一行。

| plan | 数量 | 合并时的处理 |
| --- | ---: | --- |
| G_* | 224 | 对照 stubs.s 和 missing_data.txt 逐一检查。先查 CameraPosition、RangeSet、Date、Announcement、_layoutOptions，再核对两个 Tu 和三个 WP。 |
| null-requirement | 34 | 旧系统协议没有这些方法槽。包括 Codable 20、FixedWidthInteger 1、SwiftUI 5、Executor/SerialExecutor/AsyncIteratorProtocol 7、AppIntent 1。现有协议由系统提供，不可在别处单独放一个 Tq。 |
| null-bridge | 3 | AsyncIteratorProtocol 和 AsyncSequence 的 Failure.Tl，以及迭代器 Failure:Error.Tn。mangled.c:177、184 和 CGF 已重定向的关联查找依赖空指针。 |
| objc | 10 | 负责人团队维护的类，见下列名单。只在运行时注册同名类不会回填 dyld 已置空的指针。 |
| weak | 201 | 仅弱导入。按任务范围未补，未证明每个路径都有版本检查。 |

34 个 Tq 都有绑定槽，未检测到直接分支或相邻 GOT 读取。弱空值允许旧 Swift 运行时跳过旧协议没有的 resilient witness。若必须改变这 37 项，需要同时更改协议描述符与调用约定或 patch 输入和关联查找逻辑，超出本包可改文件。新建的 Assistant 等自有协议则由 Swift 按接口产生自己的要求描述符。

待合并类为 AVCaptureEventInteraction、MXSignpostRecord、UIStandardTextCursorView、UITab、UITextItemMenuConfiguration、UITextSelectionDisplayInteraction、UIUpdateActionPhase、UIUpdateLink、UIViewControllerTransition、UIZoomTransitionOptions。若只合并本包，理想情况下旧清单仍有 248 个数据空值。上述类全部导出后余 238 个。两者都以其他代码和输入不变为前提。

## 清单

在仓库根目录运行 `python gpt/classify.py`，依赖 numpy。遍历所有 15 份原始 imports.txt。对有匹配的 7 个镜像逐项校验 LC_DYLD_CHAINED_FIXUPS 的名字、弱位，再按名字合并。输入实际有 144 个 .globl（142 F、2 A，均有强导入），328 D 中 127 强、201 仅弱，共 472 个，全部有真实绑定槽。三项强弱混用按强处理（AsyncSequence.Failure 和 UIViewControllerRepresentable 的两项 _layoutOptions）。仅弱不等价于逐调用确认有可用性保护。

missing_classified.tsv 的 by_image 列按“镜像名:原弱位 S 或 W:绑定槽数/直接 B 或 BL 到 stub 的指令数/相邻且寄存器匹配的 ADRP+LDR GOT 读取数”列出。后三项分开统计，不能相加当作调用数。指令数是下界，未展开跳岛、隔指令取址、经过指针的调用和运行时符号引用。reports 列仅列被当前补丁处理的镜像。扩展和 LinkKit 中的额外引用不表示已重定向。MAIN 为主程序，CGF 为 ChatGPT.framework，XPLAT 为 OpenAIXPlat，EXP 为 ExperianIDVerifySDK，FIN 无命中。

## 验证顺序

1. 先保留本次的 missing_classified.tsv 作固定基线。运行 `python -m unittest gpt.test_backfill` 核对清单、原始导出名、模拟的别名配对和 wp.s 表尾，不需要 app。Windows 运行 4 项通过。另用 Node 直接执行 G_JavaScriptCore.m 中的三段固定脚本，检查有符号边界、超出 53 位的值、回绕、比较、NaN、截断和无效字符串，43 项通过。未运行 JSC 原生封装。
2. 在正常 macOS 构建完成后运行 `python gpt/check_exports.py build/iphoneos --local-scope`。合并类实现后去掉 `--local-scope`。脚本同时读取 stubs.s、exported.txt、missing_data.txt，失败时逐个列出名字。仅有 nm 导出不算通过。用指定 dl 基线反测，识别出本包 144 个陷阱和 80 个空数据；预留描述符若变成非空也将报警。CI 仍须检查新增 dylib 的强依赖、实际 Tu 上下文和 WP 内容。
3. 首轮设备验证先实现含 MapCameraPosition 的类，再跑聊天输入、滚动和连续流式响应；随后验证日期和语音播报、图片预览、设置与付费页。特别检查 G_MapView 的两处特化转换、G_Storefront 的双 String 布局、G_ButtonBorder 的跨模块见证以及参数包。G_ButtonBorder 三个源文件需成组保留或成组撤下。G_MapView 同时依赖 G_MapCamera、G_MapContent 和 G_MapPosition。按 AUDIT.md 单独排查观察桥及列表生命周期。

本地未编译的风险还包括 Swift 5 模式下的 actor 隔离和 Sendable 诊断、_GraphValue 等 underscored API 的可见性、多个 @available 扩展的精确反混淆结果、Objective-C 模块自动链接、arm64 汇编重定位，以及 clang++ 对 libc++ 导出名的处理。16.5 tbd 只用于导出存在性核对，不能替代 16.6.1 的内存布局和运行行为验证。本轮没有改动现有构建脚本、补丁输入、Observation、ObjC17 或其他原始 shim。

## 标准库、Foundation 与常用 UI

- G_RangeSet 覆盖 11 项。lib_Swift.swiftinterface 17349–17480 的外层及 Ranges 均为弹性结构。保留 _ranges 的 modify、__consuming intersection、Int 索引和 IndexingIterator。按升序合并相邻或重叠的半开区间，用双指针求交。需确认 WMO 导出的 vM、Sequence 和 Collection Mc。
- G_Date 覆盖 6 项。Foundation 192–244、1058 的 FormatStyle 回填。锚点作为事件日期、输入作为参考时间。相对时间用 RelativeDateTimeFormatter，窄格式取 short，未复现大小写上下文及离散刷新。属性日期沿用 iOS 15 的 attributed.format 以保留字段。
- G_Calendar、G_Pencil 各 1 个 WC。Foundation 7448–7468 有 16 个旧 case，16.5 tbd 确认 .month 和 PencilKit .pen 存在。构造函数读取系统标签，不从 tbd 猜值。闰月降为月，monoline 降为 pen。需确认 PencilKit 自动链接。强集合里没有 StoreKit 的 WC。
- G_Codable 的 20 个函数保持 lib_Swift 3793–4126、27639、28520 的真实 Int128/UInt128 和 Optional、Sequence.Element 签名。委托现有 64 位容器，超出范围抛错，避免截断。核对 CI 生成的可用性、内联和弱引用，尤其泛型序列的 Element 元数据。20 个 Tq 属于旧系统协议没有的槽，保留弱空值。G_Never.s 导出 Never:Encodable 的 WP，使用系统 Never 描述符和 Encodable 单一要求，无值可编码。检查 arm64 汇编重定位及表地址。
- G_Announcement 6 项。按 Accessibility 的 frozen 无 case 键、弹性 low/default/high，复用已有 Announcement.post，iOS 16 不处理优先级。G_Transfer 的函数及 QOMQ 按 CoreTransferable 163–167 保留 Item，动态文件名忽略。
- G_Layout 覆盖两个 _layoutOptions、_makeLayoutView 和 IsSelectionEnabledTraitKey.Mn。SwiftUI 8783、19020 的选项在 16.5 已有真实 Ma，使用 16.1 可用性及空选项。SwiftUICore 7192 的新布局入口若被直接调用则产生 EmptyView 输出，需确认 _GraphValue 等宽与 API 可见性；旧 Layout 仍按系统路径绘制。
- aliases.py 仅在文件尾追加补配，已定义目标不重配。检查 G_alias 日志与最终产物，原脚本前面的计数不含补配。

## UIKit、支付、Intent 和 C++

- G_TextItem 的 8 项按 UIKit:4192–4209 保留 link(URL)、textAttachment、tag 和 default/view。旧系统没有条目提供者，getter 降为无操作的空 tag。G_Zoom 两项不调用 provider。两个分配入口按 Swift 对象 +1 返回，优先实例化负责人提供的同名类。需检查 MRC、swiftcall、Swift self 和 provider 所有权。10 个 ObjC 类归另一团队，本工作树未定义。
- G_Passkey 的 12 项按 AuthenticationServices:201–243 保留输入、输出及嵌套 InputValues 的弹性元数据。旧系统不保存盐，输出 nil 或 isSupported=false。G_ApplePay 六项用不可用枚举和空 setter，3DS 取原始 bit 0。PassKit 无本地 swiftinterface，核对 PKMerchantCapability Swift 导入名。
- G_StoreKit 覆盖两个购买入口、五个周期、空的 Status.all 流、无 offer 以及三个 win-back 哨兵，共 12 项。StoreKit:143–200 的周期 getter 编译到 16.4 回部署实现，确认 CI 没有自调用。仅对前台场景且无不支持折扣的请求委托原 purchase(options:)，不模拟成功。16.4 的 PurchaseIntent 和周期不能用于 16.0。G_Storefront 补第 13 项，读取 Transaction.jsonRepresentation 的 storefront 和 storefrontId，恢复交易时的值。CGF 0x7b06ca4 的 x8 是间接返回地址。StoreKit:1330–1335 列出的两个 String 及 iOS 17 才加入的 localeStorage 支持旧版双 String 假设，但 tbd 无法证明 16.6.1 的内存布局。必须验证实际大小为 32、字段顺序为 countryCode/id。不同尺寸时 unsafeBitCast 会中止。
- G_AppIntents 按 SDK 69、91、487、860、1343、1829、2208、3584、5011、5565、6366、6669 对齐协议继承和要求顺序。默认可发现、非 Assistant 专有，忽略 synonyms。IntentFile 按 UTType 检查，原地或临时副本，结束清理。16.5 tbd 无 IntentFileError 的 WC，类型不支持时抛 CocoaError。检查 isAssistantOnly、NeverResult 和 _IntentValueRepresentable 的 Tq/Tl/Tb 以及 withFile 的 Tu。AppIntent.isDiscoverable 的 Tq 由旧系统跳过。G_Resolver 对齐 5734、5764 的已有外层及泛型包。需验证参数包回部署和 existential 转 AnyHashable 的编译。
- G_cxx 的两个入口各有 4 处直接引用。用 TLS 保存构造前的 type_info/析构指针，构造后通过 16.5 libc++.1 导出的 __cxa_throw 和 current_exception 建立系统异常对象。只适用成对、同线程、忽略首个返回值的 make_exception_ptr；不提供一般的异常头指针。超过 32 个同时未配对记录会挤掉旧项。需要核对 XPlat 现场和 arm64 间接返回，并测复制构造抛错、重抛和析构次数。

## 地图、图表与其余入口

- G_MapPosition、G_MapCamera、G_MapContent、G_MapView 计划覆盖 48 项，未发现 Marker 强导入。_MapKit_SwiftUI:44–54、343–349、434、693–751、878–885。独立的相机位置值可保存区域、跟随标志和回退区域，支持相等比较。TupleMapContent 的唯一字段为 T。系统已有 Map、_DefaultMapContent、MapInteractionModes，未替换其类型描述符。降级为静态区域，不求值地图内容或请求定位。Map、ForEach 两处特化转换依赖系统内部布局，是高风险点，需检查大小、对齐、销毁和视图计算。G_MapPosition 单独导入 MapKit，保留副本时不依赖后面三个文件。类实现阶段即会访问的 Ma 在 CGF 有 5 处直接分支。
- G_Charts、G_ChartTuple 计划覆盖 23 项。Charts:304、324、332、362、1657、1987。保留 BuilderTuple 的 (repeat each T)，图表和轴使用系统空内容。旧 plotAreaFrame/Size 提供几何，忽略溢出策略和 zIndex，角度反查返回 nil。检查泛型包可用性、轴协议静态入口、ChartContent 见证和新增 WP 表项是否填好。16.5 的 libswiftCore.tbd 未发现带 Pack 的运行时入口，不能由别名推断包实例化可行。
- G_HealthKit 覆盖 8 项。没有 HealthKit.swiftinterface。按 demangle 和 HealthKit.tbd 中 HKElectrocardiogramVoltageMeasurement 构造空迭代器，核对 Swift 导入名。所有直接引用的 HKQuantityTypeIdentifier 在 16.5 均存在。动态未知标识符可能返回 nil，非可选调用者仍有风险。
- G_ButtonBorder 两项。真实 ButtonBorderShape.Ma/Mn 在系统内，getter 用 .automatic。通过实际类型的间接引用和单字段适配器方法填 Shape 表，不全局注册。核对 Mach-O 相对重定位、表头和基协议槽、不同尺寸上的圆角路径。若布局检查失败会输出诊断，不能把未填表交付设备。
- G_JavaScriptCore 四项。用系统 JS 引擎 BigInt 和十进制字符串传 64 位值，输入作为参数。验证 Xcode 对 JSRelationCondition 枚举名及可用性的处理、异常传播和边界整数。G_vImage 一项。CGF 0x67a0834 两个核指针相同、两次核长度和栈上 flags=20；按 float 核、同尺寸零偏移，用两次 vImageConvolve_ARGBFFFF。需用真实头文件复核核顺序、参数与分配压力。仅支持该调用模式。
- XPlat 静态核对的初始化/包装偏移依次为 0x129828/0x12983c、0x129f90/0x129fa4、0x12a79c/0x12a7cc、0x894a18/0x894a34。初始化后对象指针使用保存寄存器，包装结果地址由 x8 传递。
