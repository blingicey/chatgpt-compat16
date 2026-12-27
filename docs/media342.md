# 342 媒体及相关 SDK 的可用性检查

下列地址均为 1.2026.342 原始 ChatGPT.framework（CGF）的 Mach-O 偏移。本次检查覆盖 251 个新增缺失符号中的 192 个，含 42 个强导入和 150 个弱导入。CGF 的 `__text` 为 40,811,847 条 4 字节指令。按 `__stubs`、跳板、B/BL、GOT、类引用和 Swift 结构检查。剔除跳板自身和 0x723628 假阳性后，保留 204 个代码引用、59 个相对元数据引用（不等同于动态调用次数）。静态链条只证明所示入口和分支，无法排除动态注册、反射、归档解码、其他闭包或间接调度。

## 如何识别系统版本检查

- 0x9bcfe60 的本地函数在 0x9bcfed0 调用 `__availability_version_check`，并含无对应库入口时的本地版本比较。0x7c2fec4 是跳板。0x1f7840 设置 2,26,0,0，0x1a1538 设置 2,27,0,0，均尾调用该跳板。0x1396430 沿用 w0 和 w1，设置 w2 和 w3 为零后走同一路径。
- iOS 16.6.1 对上述 26 和 27 判断返回 false。下文分支结果按版本推演，尚未实机验证。

## Vision 33 强和 16 弱，CoreVideo 1 弱

- 0x512b24c/0x512b250 设置 2,27，0x512b254 BL 0x1396430，0x512b258 CBZ 0x512b2c4 直接返回，跳过资产状态查询、下载及后续处理。0x512c908/0x512c90c 同样设 2,27，0x512c910 BL 0x1396430，0x512c914 CBZ 0x512c978，跳过生成迭代分割请求、异步调用和 0x512cc50 / 0x512cc80 的只读像素访问。因此 16 个弱项和 CoreVideo 的弱项按原始弱绑定保留 NULL。
- 失败分支 0x512c978 仍在 0x512c9a4 转到 0x512bd70。0x512be54 翻转坐标，0x512be5c/0x512be60 加载 lowerLeft 的枚举 tag，0x512be88 转换为像素。0x512c048 调到 0x512c4d0，0x512c588 取 0x512c598 为 continuation。0x512c610 / 0x512c618 加载请求元数据 accessor 和 conformance，0x512c61c → 0x335974 → 0x335990 swift_getWitnessTable。0x512c5f4 取 Tu 记录，0x512c64c 尾调 perform。该路径依赖 33 强项中的类型、函数、枚举、conformance 和 async 记录，不能套用迭代分割的版本判断。
- 0xa060de0 / 0xa060de8 / 0xa060df0 指向 0xb0d0bd6 / 0xb0d0bde / 0xb0d0be6 的 7 字节间接类型名，分别为 PixelBufferObservation? / GenerateForegroundInstanceMaskRequest.Revision? / InstanceMaskObservation?。0x512c698 恢复，0x512c6b4 调 0x5293590 检查 Optional 枚举 tag，空值分支 0x512c6bc → 0x512c754 释放后返回零。0x512cd54 对空值继续走降级处理。0x512b500 和 0x512b540 需要 VisionError 元数据和 requestCancelled 的 tag。
- 33 强项中有 26 函数、1 async 记录、6 数据。以非 frozen 类型实现坐标和矩形，保留 metadata 和 witness。iOS 16 缺少前景实例分割能力，兼容层返回 `nil`，取消走 requestCancelled，不能生成缩放蒙版时抛错。该实现不提供分割引擎。`shim/Vision342.swift` 定义以上类型，模拟器独立宿主的 `vision342` 检查别名归属、坐标转换、空值降级及取消路径。

## PaperKit 56 弱及 PencilKit 6 强、1 弱

- 0x6fcea0 BL 0x1f7840 检查 iOS 26，0x6fcea4 CBZ 0x6fcf28，设 x20=0 后 0x6fd214 写回。跳过 0x6fcea8 → 0x721c70 → 0x712a10 的模型元数据、0x6fcf00 → 0x6fd224 → 0x6fd328 的 PaperMarkup(bounds:)，以及 0x6fd104 加载的绘制回调表项 0x9cdcb58 → 0x71497c → 0x6fd36c → 0x6fd484 → 0x704264 → 0x7042b8。0x6fe8bc、0x701044 也有同一 iOS 26 检查。排除扫描误报 0x723628。该处的 x8 由 0x7066c8 / 0x70925c 传入，0x723604 的 ADRP x8 已跨越 3 条无条件分支和函数边界。
- iOS 26 成功分支才构造编辑器。0x6fd0e4 → 0x7227f4 → 0x712cd4 的描述符是 0xb991f24。0x6fd154 → 0x714a04 取视图 conformance，0x6fd174 装 interactiveDismissDisabled，0x6fd1e8 装 AnyView。0x9cdb398 的 UIViewControllerRepresentable conformance 同指 0xb991f24，0x9cdb3c4 间接引用 makeUIViewController 的协议要求，0x9cdb3c8 指向 0x70dc3c → 0x70dbc8 → 0x70dd0c。该构造器含 0x70de44 / 0x70de78 → 0x721700 的 InkingItem、0x70deb0 的 EraserItem、0x70deb8 → 0x723604 的 LassoItem、0x70decc → 0x70f3f8 的工具数组及 initWithToolItems:，之后用 PaperKit 的 FeatureSet 和 PaperMarkupViewController。
- 同一控制器的 0x9c346e8 / 0x9c346f4 分别是 initWithCoder: 和 viewDidLoad，前者 0x70e4b0 → 0x70e318 重建工具，后者 0x70f138 → 0x70e4d0，含 0x70e80c setAccessoryItem: 和 0x70e85c PKResponderState.toolPickerVisibility。没有函数内版本检查。0x70eaa4 的回调取 accessoryItem。PaperKit 元数据初始化 0x712f58 及 delegate witness 也无本地检查。组件正常创建路径受 iOS 26 条件保护，任意 Objective-C 解码、运行时枚举和反射未证。6 个强 PencilKit 项需保底实现，保留 PaperKit 和弱 setter 的 NULL，工具选择器适配仅覆盖相关接口，未实现完整 PaperKit 编辑。

## FoundationModels 65 弱

- 0x219d534 BL 0x1a1538 检查 iOS 27，0x219d538 CBZ 0x219d744 返回 false，跳过模型、地区与能力查询。0x219d998 BL 0x219d514 → 0x219d99c TBZ 0x219d9fc，模型不可用时不进入后面的 session 构造及 respond。
- 0x219d7d4 BL 0x1a1538 → 0x219d7d8 CBZ 0x219d7e8，0x219d7ec / 0x219d7f0 设 x0 / x1 为零并返回。跳过 0x219d8a0 引用的异步表项 0x9e045e0 → 0x219ea48 → 0x219d95c → 0x219d974。生成 schema、prompt、生成值编解码还有 protocol witness 及 metadata 路径，未证全局不可达。保留弱 NULL。

## libswiftAVFoundation 9 弱和 libswiftCoreMedia 2 弱

- 0x45efa90 BL 0x1f7840 检查 iOS 26，0x45efaa8 CBZ 0x45efb38 跳过 0x45efb34 → 0x4630d10。经 0x4630e04 / 0x4630ecc / 0x4630f10 等 continuation，0x4631314 → 0x462af98 → 0x462b000 → 0x462b06c → 0x462b0d0 → 0x462b544。后续 0x462bdd8 / 0x462bde8 取输出和接收器，0x462bf88 / 0x462bf94 调 start，0x462be50 走 0x462d734 的另一条转换链，0x462d9d4 引用 0x9fd1a90 表项进 0x463fe9c。公共处理 0x462e13c / 0x462e1b4 / 0x462e2b4 调 next、append、finish。
- 两个 AV descriptor 和两个 CoreMedia descriptor 的直接类型名引用集中在 0xafc1087..0xafc10b7。留弱 NULL。第二条异步处理入口同样在上述检查之后。0x462c120 取 0x9fd19d8 → 0x463fb60 → 0x462db70 → 0x462dbe0。0x462dc70 取 0x9fd3980，0x462dcc8 再加 8 得 0x9fd3988 → 0x463fcf8 → 0x462e0f0。0x9fd1a78 和 0x9fd1a80 的两个 CoreMedia 类型名可从处理函数中的 0x464c1d8、0x464c1c4 和 0x462e21c 回溯。

## AVFoundation 和 ImageIO 合计 3 强

- 0x60c7964 / 0x60c7cb4 加载 AVURLAssetOverrideMIMETypeKey，紧接调用 0x1f38d8 的 LDR x0,[x8] 后桥接 String。前置条件是 URL 处理，未见 iOS 版本检查。不能给空指针。
- JPEG 分支 0x4626cf4 → 0x461dcec 的 0x461de44 / 0x461de48 加载并解引用 kCGImageAuxiliaryDataTypeISOGainMap。HEIC / HEIF 或相关输出路径 0x4626dc8 → 0x461dfac，0x461e00c / 0x461e0a8 及 0x461e07c / 0x461e16c 分别解引用该常量和 kCGImageAuxiliaryDataInfoColorSpace。应提供有效字符串指针存储。新常量的匹配行为及 iOS 16 编解码支持不能仅由静态检查证明。
