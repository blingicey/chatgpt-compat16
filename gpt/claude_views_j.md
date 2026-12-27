# JOB J · 坐标轴、行内代码、辅助功能和文字识别

范围限于 Claude 1.261223.19。以下地址相对未重签的 MAIN，索引和地址均为十六进制。只用模拟器内的本地数据，未读取用户消息、文件或账号。运行编号和结果以 [JOB J 交接](../HANDOFF_claude.md) 为准。

## 坐标轴（复核 m1）

MAIN 的 128ed 将 128e8 的条件标记与 128ec 的数值标签组合，128f2 在 X 轴组合两组 128f1。c2 找到首个符合协议的元素后就结束。[ClaudePlot.swift](../shim/ClaudePlot.swift) 现在按顺序遍历两类元组，分别用 Charts 的 AnyAxisContent 和 AnyAxisMark 擦除元素类型，再用 iOS 16 的 AxisContentBuilder 和 AxisMarkBuilder 的两参数 buildPartialBlock 组合。标记布局和绘制都走相同的组合逻辑。没有改动 MAIN 的参数包映射，也没有自行拼接框架内部的布局输出。

- claudepreview 的 chart.bar 继续检查两条柱和红色像素。新增 chart.x 与 chart.y 在宿主的独立窗口绘制自定义坐标轴，等待初次布局和屏幕刷新，读取该窗口的内存快照。X 轴两组分别产生品红文字和蓝色刻度，Y 轴的条件刻度是青色，后一项文字是绿色。每个方向都要同时看到标签与刻度，阈值为标签超过 15 个像素、刻度超过 8 个像素。只保存计数。
- 这张测试图使用与应用同类的组合结构。应用内 plot 探针另查实际索引的元数据。两项均不能证明所有真实图表的范围、文字、碰撞布局或颜色与新系统相同。

## 行内代码（复核 m2）

[ClaudeUIText.swift](../shim/ClaudeUIText.swift) 仅在传入属性的完整类型名是 `ClaudeAppChrome.InlineCodeChips.Mark` 时，对当前 Text 片段调用既有的 g16_monospaced。iOS 16.4 沿用系统的等宽设置，16.0 至 16.2 使用系统 body 等宽字体，后者可能改变调用方已选的字号。周围文本和其他属性维持原样。未仿制芯片背景、排版锚点或语音逐词动画。

真实标记的描述符为 +4264d24，父级为 +4297390 和 +4324894，无字段，元数据为 +479cfa8。+4154648 的协议引用指向 +49e2fd0，原导入序号 3306（十进制）对应 SwiftUI.TextAttribute。应用内 views 的 inline-code 检查在模拟器内核对段、描述符及元数据，再由 Swift 检查协议和零大小布局。[探针](../shim/ClaudeChatLeaves.swift) 将这个真实标记应用到本地示例中的一段，比较与仅该段等宽的 Text 是否相等，并在 ImageRenderer 中对照未标记的宽度。宿主 claudeui 的 text 检查无关标记仍保持原文，布局集合为空。这些检查未执行完整的已登录回复渲染器。

## 辅助功能（复核 m3）

MAIN +190cae0 读取默认动作，+190caf8 对整个接收视图附加 AppIntent。系统不支持该动作时，[ClaudeMedia.swift](../shim/ClaudeMedia.swift) 只省略这一个动作，以空的辅助功能 traits 保持返回类型。它不隐藏标签、不删其他操作，也不为不可用意图附加空操作。claudeui 的 intent.readable 挂载保留原标签、提示和标识的视图，并把默认和具名意图的外层修饰符与同一接收视图上的空 traits 和整体隐藏两种原生对照作结构比较。没有实测 VoiceOver 朗读。

主程序内已有 ClaudeAskCard 专用的隐藏或省略按钮处理，维持 c2 的范围。+1909de0 和 +1909e40 对应的通用 Button 和 Toggle 构造仍返回原有具体类型，按钮不会分派意图，开关的状态绑定为常量。原初始化器分别返回 `Button<Label>` 和 `Toggle<Label>`。SwiftUICore 接口中 disabled(true) 通过 `_EnvironmentKeyTransformModifier` 修改 `isEnabled`，返回另一种视图类型。直接套在控件上会改变返回类型，套在标签上也会改变 Label，不能按原 ABI 写回。若这类预览实际挂载，可能仍有按压反馈。没有向无关的系统控件或整个预览施加 disabled，也没有恢复已从安装包移除的交互式扩展。

## 文字识别

Vision 桥是 JOB I 独立编写的实现，思路参考 Encore-Lite 的 Vision 审计，没有移植其 OCR 源码。JOB E 清单中的空结果描述仅适用于当时的版本。c3 将阈值的未设置状态与显式的零区分开。未设置时不写系统的 minimumTextHeight，读取时也以系统新请求的值为准。显式设置时把调用者给出的值原样传给系统。识别与测试共用同一构造方法。

claudeocr 的 ocr.threshold 比较未设置、显式零和 0.125，另核对自动语言检测和纠错开关。已有直立、旋转、空白、取消、空候选和极小图像用例仍使用本地生成的数据。没有扫描真实 PDF 或执行附件上传。

## c3 的宿主观测

ck023、ck019、ck020、ck022 四版中，chart.x 的标签和刻度各有 347、121 个匹配像素，chart.y 为 338、71。intent.readable 均记录 empty=true、hidden=false、kept=true。OCR 对照的原生默认值和未设置时的值均为 0，显式设置 0 和 0.125 时均按原值保留。ocr.shared 对照两套导出使用的矩形和三个角坐标，四次均通过。原生默认恰好为零，单凭本次读数无法区分显式设置零和完全未写该字段。
