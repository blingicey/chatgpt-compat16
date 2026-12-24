# iOS 16.4 类型普查

## 方法

在 `sim.yml` 中使用 `CC_SURVEY=1 CC_SURVEY_TIMEOUT=5 CC_SURVEY_BUDGET=80 CC_SURVEY_RELAUNCHES=160 CC_SURVEY_SKIPNULLREF=1`，关闭自动点击。该流程在模拟器库载入时运行，随后退出，无须经过欢迎页。主机把断点、故障记录和完成计数留在同一模拟器内。按行回收失败项，信号中止后启动新进程。输出为 `survey.tsv`、`survey_summary.txt`、`survey_images.txt`、`survey_status.txt` 和 `survey.md`，不发布内存映射断点文件。以 `DONE` 和逐阶段未运行计数同时判断完整度。工作流通过也只表明遍历结束。

S0 尝试装载额外框架，S1 实例化类元数据，S2 调用非泛型元数据访问器，S3 检查协议与关联类型、关联一致性，S4 解析静态类型缓存引用，S5 解析可检查字段的类型名。检查点中的序号从 0 计。泛型任意实参、未出现的实例化、动态键路径、方法行为和函数返回语义没有全覆盖。类访问器通过也无法证明 UI 正常。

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
