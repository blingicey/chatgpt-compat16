# iOS 16.4 类型普查

## 方法

在 `sim.yml` 中使用 `CC_SURVEY=1 CC_SURVEY_TIMEOUT=5 CC_SURVEY_BUDGET=80 CC_SURVEY_RELAUNCHES=160 CC_SURVEY_SKIPNULLREF=1`，关闭自动点击。该流程在模拟器库载入时运行，随后退出，无须经过欢迎页。主机把断点、故障记录和完成计数留在同一模拟器内。按行回收失败项，信号中止后启动新进程。输出为 `survey.tsv`、`survey_summary.txt`、`survey_images.txt`、`survey_status.txt` 和 `survey.md`，不发布内存映射断点文件。以 `DONE` 和逐阶段未运行计数同时判断完整度。工作流通过也只表明遍历结束。

S0 尝试装载额外框架，S1 实例化类元数据，S2 调用非泛型元数据访问器，S3 检查协议与关联类型、关联一致性，S4 解析静态类型缓存引用，S5 解析可检查字段的类型名。检查点中的序号从 0 计。泛型任意实参、未出现的实例化、动态键路径、方法行为和函数返回语义没有全覆盖。类访问器通过也无法证明 UI 正常。

## 027_universe 完整遍历

运行 51559236249，17 次启动，51/51 个单元进入完成状态。额外框架载入后单元总数从 41 增至 51。共 351,700 条记录，327,361 项通过，808 项失败，23,531 项按规则跳过。没有因为达到重启上限而遗漏的记录。

| 阶段 | 总数 | 通过 | 失败 | 泛型跳过 | 其他跳过 | 依赖失败跳过 |
|---|---:|---:|---:|---:|---:|---:|
| S0 | 2 | 2 | 0 | 0 | 0 | 0 |
| S1 | 7,552 | 7,552 | 0 | 0 | 0 | 0 |
| S2 | 52,111 | 49,857 | 4 | 2,250 | 0 | 0 |
| S3 | 120,292 | 117,510 | 14 | 2,760 | 0 | 8 |
| S4 | 119,632 | 118,715 | 766 | 0 | 151 | 0 |
| S5 | 52,111 | 33,725 | 24 | 2,250 | 16,108 | 4 |

S3 返回了 21,517 个关联类型和 11,648 个关联一致性结果。S5 处理 150,699 个字段。S4 的 V2 记录从只读常量区筛选相对偏移和长度，无法保证全部是可执行代码使用的独立缓存。存在只含一个字节的后缀及其他短命中，保留原始计数。

### 失败分组

- S2 的 4 次故障均在 LinkKit 的模拟 FinanceKit 类型访问器中，伴随弱导入为空。S3 的 5 个协议为空、1 个类型为空以及 3 个 SIGSEGV 也有弱依赖线索。S3/12177 和 32010 的两条独立证据是运行时关联类型指向空槽和原始 `__swift5_assocty` 分别引用 `View.buttonSizing` 的不透明描述符、`ConcentricRectangle` 描述符。OpenAIXPlat/36 依赖旧系统没有的玻璃效果。
- S3 中另外 5 次 SIGABRT 包含前述 4 次参数包失败以及 ChatGPT/109809 的 FloatingButtonStyle。后者实际报错为关联类型不满足 Shape 约束。S4 有 14 项包含 ButtonBorderShape。已有 Mc 导出不代表按元数据查询时可发现一致性。
- S4 的 766 条包括 659 次发现空的间接引用而停在解析前、104 次解析返回空和 3 次 LinkKit 相关的信号故障。104 条按类型名互斥归类，49 条包含 Chart，34 条为长度小于 31 的短匹配，14 条包含 ButtonBorderShape，3 条含 Objective-C 协议引用，2 条含 AsyncAlgorithms.Disconnected，另有 1 条主程序参数包和 1 条图片视图相关的长后缀。只按名称分组，不能由此推断到达对应界面就一定会崩溃。
- S5 的 1 次 SIGSEGV 也在 LinkKit。其余 23 条 FIELDNULL 中有 21 条含 Objective-C 协议引用，1 条为隔离异步操作，1 条涉及 BGContinuedProcessingTask。

### 强符号的处理顺序

`strong.tsv` 按具体故障与常用 UI 的关系排序。逐条 `miss`、`nullgot` 和 `nullref` 列没有识别出新的未实现强导入。列出的两个强符号已有导出，待验证的是运行时查询和关联类型解码。图表的 3 条 Body 记录均引用 `Charts.BuilderTuple`，其类型名分别出现 1、1、2 处 QP。仅将参数包改成元组会改变元数据约定。保留错误证据，不用未经验证的替代类型填充。

## 初步结果

`013_survey` 的 43 个跨协议主体解析错误在工具合成的泛型上下文中出现。换用真实 `Swift.Array` 描述符并验证泛型参数替换后，`021_survey` 在同一区间没有复现这些错误。该轮仅完成 7 次进程启动，最后一次仅用于收集计数。主程序和核心框架的 S1 共 5,737 项通过，S2 共 47,468 项通过、2,109 个泛型跳过。S3 已检查的条目中有 60,019 项通过、8 项失败、1,145 项泛型跳过。S4 和 S5 只有主程序的检查完成。S3 还剩 58,879 项，S4 还剩 119,074 项。其余阶段以该轮的 PARTIAL 汇总为准。

### 021 失败跟踪

| 位置 | 观察 | 分类 |
|---|---|---|
| S3 MAIN 948、949 | AppIntents 的 UnionValue 与 UnionValueCasesProviding 协议指针为空 | 原始弱导入 |
| S4 MAIN 239、240 | IntentModes 的类型描述符为空，跳过实际解析 | 原始弱导入 |
| S3 MAIN 962 和 S4 MAIN 322 | DotCallDestination 关联 Specification 在解析时中止，相关类型名查找返回空 | 参数包兼容问题，未证明缺少单个导出 |
| S3 ChatGPT 3713、3715、60179 | LabeledSeriesChartView、ScatterChartView 和 StockWidgetChart 的 Body 解析中止 | 类型解码器不支持的节点，见 `gpt/ROUND2.md` |
| S3 ChatGPT 12177、32010 | HistoryVerticalToolbarTopActions 和 CloudBrowserTrackpad 的 Body 在 ResolveAsSymbolicReference 中读取空地址 | 待核对间接引用 |

分类使用修改前的 Mach-O 导入标志。相邻空槽只能提示候选，弱导入也不能证明实际调用有版本判断。37 个保留描述符继续为空。没有从这轮部分结果确认新的缺失强符号，未归因故障仍待处理。
