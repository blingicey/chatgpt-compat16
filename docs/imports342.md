# ChatGPT 1.2026.342 的导入决策

对应 apps/chatgpt342/data。偏移按原始 Mach-O 记录。静态检查只覆盖找到的引用和控制流，不保证所有间接入口都受同一判断保护。

## 生成和回读

从 342 原始 genuine / relocated 输出开始，按每个映像实际的 imports.txt 决定改绑。与 regen328 原始表相比，CGF 新增 249 项、少 17 项。给定的 251 项还包括旧表已经移出的两个 POSIXErrorCode 符号。XPLAT 另增 UIAccessibilityTraitToggleButton。其余三件未新增 genuine。CGF 的两个弱 TL 随数据分类修正进入报告。

- MAIN、CGF、XPLAT、EXP 强制改绑 swift_task_isCurrentExecutor。FIN 没有该导入。CGF 和 XPLAT 都需要 swift_getAssociatedTypeWitness 与 swift_getAssociatedConformanceWitness。
- CGF 另有 swift_getTypeByMangledNameInContext 和 swift_getTypeByMangledNameInContextInMetadataState。保留 mangled.c 的 0x0c 协议引用处理。其他映像导入的 *2 入口按原始缺项回填。
- CGF 重绑 12 个 SwiftUI 名称，包含 Section 四项、Tab 的 Ma / Mn 及 _identifiedView 的 QOMQ、ListSectionSpacing 的 Ma / Mn 和 compact / default、View.listSectionSpacing。XPLAT 只需 Section.Mn。以上共 23 行。见 [Swift 类型与 s8 至 s13](split342.md)。
- CGF 从 libswift_errno 导入的 POSIXErrorCode.rawValue 初始化器与 getter 在 16.5 缓存的 usr/lib/swift/libswiftDarwin.tbd 第 47 行有定义，转向该库并保持强绑定。
- 五件均通过独立 Mach-O 解析器回读。最低系统均为 16.0，__DATA_CONST 均清除了 SG_READ_ONLY。核对了原始和补丁的 21,199 条导入、所有绑定槽至导入序号的映射、每项迁移目的库和强弱、函数或数据报告、见证方法相对地址。CGF 的 AlarmKit、DeclaredAgeRange、FoundationModels、ManagedApp、PaperKit 和 MAIN 的 AlarmKit 原本就弱加载。补全 patch_bin 的 PaperKit 规则，以便处理同名强加载。errno 和 stdio 在 CGF 转为弱加载。
- 按具名库及重导出离线查询本地 16.5 tbd，补丁中的 15,567 条系统绑定均有对应符号。未直接导入符号的 IOSurface、MobileCoreServices 和 libresolv.9 缺少本地 tbd，不能从这项检查推出加载命令都已验证。

| 键 | 导入数 | 迁移 | __StaticArrayStorage 改名 | Executor 旧入口改指新实现 | F / A / D |
|---|---:|---:|---:|---:|---:|
| MAIN | 1,969 | 0 | 1 | 0 | 35 / 2 / 53 |
| CGF | 15,329 | 490 | 1 | 8 | 753 / 23 / 725 |
| XPLAT | 2,920 | 40 | 1 | 2 | 55 / 0 / 40 |
| EXP | 741 | 0 | 0 | 0 | 8 / 0 / 3 |
| FIN | 240 | 0 | 1 | 0 | 3 / 0 / 0 |

328 原始表及报告保留迁移时版本。用更新后的 patch_bin 对 328 重跑，五个输出的 SHA-256 均与 out_s12 对应文件相同。重新生成的 MAIN / EXP 报告会多列已有的 executor 入口，CGF 会多列新归为数据的两个弱 TL。实际绑定不变。

## 逐族处理

完整名称和实现对应关系见 [符号表](symbols342.tsv)。reuse 表示 328 已具备所需兼容实现，backfill 表示本轮补充，relocated 指向系统 Darwin，NULL 保留弱空绑定。implementation 栏记录实际链接别名的源名称或直接导出。输入 251 项外单列 3 项 extra。

- SwiftUI 的 39 个强项中，TabContent 的三个关联描述符、_TupleTabContent、SectionConfiguration、TextSelection、AnimationContext、Spring、手势代表与坐标转换、Text.typesettingLanguage 和 Text.Layout 的已有集合成员沿用兼容类型。Text 的语言提示不改变 16 的排版。新加 SectionCollection 与 Group(sections:transform:)，使用既有静态分节解析。遇到不能拆开的结构保留整个子树。补齐现有无障碍修饰符上的条件提示、按 anchor 定位的 Shape 和 UnitCurve 贝塞尔曲线斜率。
- Text.Layout.Run 的元素与子序列使用 RunSlice，LayoutKey 的默认值是空数组。16 由系统绘字，兼容层不会产生自定义字形布局或执行自定义渲染器。LayoutKey.Mn 有 19 处类型名引用，AnchoredLayout.layout 在 CGF +0x49f0a34 和 +0x49f0da0 读取，需真实类型及 getter。Text.Layout 的默认绘制限制仍在。
- 两个弱 listRowInsets 项含 QOMQ。CGF +0x92fa138 / +0x92fa294 通过 +0x7c4131c 跳到 +0x1f7840 检查 iOS 26。随后 CBZ 到 +0x92fa228 / +0x92fa39c，避开 +0x92fa1b0 / +0x92fa324。类型名间接引用位于 +0xb43caf5 和 +0xb43cb77。
- MetricKit 的两个弱项属于诊断报告。CGF +0x468b9d0..+0x468b9d8 设置 (2,27) 并调用 +0x1396430，失败从 +0x468b9dc 跳到 +0x468bb9c，跳过 +0x468bb44 引用的异步记录 +0x9fd78c8 和 +0x468bb68 的建任务调用。对应入口 +0x468f860 → +0x468bbb8。报告处理分支 +0x468c1b0 → +0x4682fd0 在 +0x46833bc 读取 TerminationCategory.rawValue。TerminationReason 一致性的间接路径未逐条证明。
- 标准库 10 个强项中，RangeSet 增加序列初始化、插入与子集判定。DiscontiguousSlice 保持原始索引及裁切边界，支持惰性遍历。ContiguousArray 的 AnyObject 预特化按最小容量和追加意图分配。并发库的两个强项为同一 withDiscardingTaskGroup 的入口和异步记录，使用 TaskGroup<Void> 及单一消费者，等待任务完成后再返回。调用位置与索引链见 [静态审计](split342.md)。
- WidgetKit 的两个强异步记录分别由 WidgetCenter 的旧回调接口桥接和 CCControlCenter 的空控件列表补足。测试使用本地成功和错误回调，不依赖系统控件服务。
- [媒体与可用性证据](media342.md) 覆盖其余 192 个符号。Vision 的 33 个强项包括几何、掩码请求及返回类型。16 无对应分割引擎，使用调用者处理的空结果路径。PencilKit 强项提供工具对象和构造器，旧调色板无法精确限制工具列表。AVFoundation 和 ImageIO 的三个常量提供可解引用的字符串，未证明新系统使用的键值或 ISO 增益图编解码行为。iOS 26 / 27 分支的 150 项保持弱空。
- XPLAT 的按钮特征按 UIKit 的普通按钮位降级。额外两个弱 TL 对应 27 才有的新协议，见 [关联描述符处理](split342.md)。原有的 37 个 NULL 保留项仍由 gpt/check_exports.py 独立核对。

## 复核

设备构建后运行下列命令。第一项核对 328 历史保留项。第二项检查两应用函数、桩、342 新强数据以及旧构建全部导出。应用启动与宿主测试另看 HANDOFF.md 中的流水线记录。

    python gpt/check_exports.py <iphoneos>
    python gpt/check_342.py <iphoneos> --baseline <51898727447的iphoneos目录>
