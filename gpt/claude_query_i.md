# JOB I · 八组查询的离线行测试

原件为 Claude 1.261223.19 的薄 arm64 MAIN。下文偏移从该映像基址起算。测试只编译进模拟器库，由独立的 `CC_CLAUDE_PROBE=rows` 启动。实现见 [ClaudeQueryI.c](../shim/ClaudeQueryI.c) 和 [ClaudeQueryI.swift](../shim/ClaudeQueryI.swift)。各系统最终执行情况以[交接](../HANDOFF_claude.md)为准。

## 取值和迭代

JOB H 通过索引解码得到 QueryPackCursor 类型，将第 25、26 字已有的类型和见证向量另存到栈上后重新请求类型。这个对照能识别缓存错误，无法验证是否能从一行读取对应的值。新组保留原对照之外的独立数据路径。

1. 用 MAIN 的 +122bc 查询每个补丁后索引。核对父类输出类型和当前实例化类型的第 24 字一致，包长在第 27 字，覆盖槽 21 指向 +d4af0。另查 +d4b20、+d4c94 两个长度读取点和 +d4f84、+d4fb4 两处调用位点，以及 SQLiteQueryDecoder 类型与解码协议见证的描述符。条件不符时不给测试记通过。
2. 仅对私有内存 SQLite 连接执行常量 SELECT，各有零行、一行两个版本。逐条调用 sqlite3_step，核对看到的实际行数和 SQLITE_DONE。零行不调用解码器。一行必须依次经过实例化类型向量中全部元素的两阶段真实见证。使用独立的本地标量、文本、空数组和空值，不写应用数据，不打印 SQL、内容或错误对象。
3. +41f6bf4 的 SQLiteData.SQLiteQueryDecoder 为 sqlite3_stmt 指针和当前列号 Int32。按 +d4f4c 到 +d4fc4 传入 +471f2f0 的类型和 +476c450 的见证。第一阶段为每列类型的 QueryDecodable 初始化方法。第二阶段调用 QueryRepresentable 的输出 getter，并以实际的值见证销毁中间对象。对照 +42f5004、+42f5014 的关联类型查询结果和标量或元组中的真实输出类型。多项时由运行时元组布局供给偏移。
4. 验证每个结果消费了输入，最后游标必须等于列数。检查直接与可选标量、Tagged 的 String、结构体标识、可选缺席或存在。按实际输出类型的值见证复制、再次检查并销毁两个值。部分解码失败时只销毁已初始化的元素。日志按 key 和预期行数区分各例，失败定位到未完成的字段、已消费列和列总数。

| 索引 | 包长 | 一行的物理列数 | 被测值 |
|---|---:|---:|---|
| 3a75 | 1 | 1 | Int |
| 139e5 | 4 | 4 | Int、String、Int、Int |
| 13a2d | 5 | 5 | Int、String、Int、String?、Bool |
| 13a31 | 4 | 4 | String、String?、Int?、String? |
| 3ae6 | 2 | 2 | Tagged String、空 StoredStopPayload? |
| 3bf6 | 3 | 3 | Tagged String、String、空 Tagged String? |
| 3a42 | 1 | 32 | Project 的 15 项与 17 项详情，检查项目标识 |
| 3b1d | 2 | 31 | ChatMessage 与存在的 MessageCallMarks?，检查对话与标记的标识 |

## 证据边界

Project 的 QueryDecodable 入口 +1475464 调用 +1f00a20，详情解码见 +1efffe4。ChatMessage 在 +124d4c8 经 +fd16d4 调用 Message 的解码链（+124d2fc 和 +e9d46c）。其中 TurnStart 读取两列，见 +f424dc。MessageCallMarks 在 +12152e8 经 +d2dd10 读取六列。3b1d 的第二类型是对索引 3b19 的引用，不能只按第二项为空来测试该路径。

这里执行的是 SQLite 行步进与应用解码方法。未创建关联 GRDB.Database 的 GRDB.Statement，也没有构造伪造的 QueryCursor 实例。未调用依赖该实例的 +d4af0 本身，未覆盖其异常转换、持久化数据库迁移、查询生成、账户或对话恢复。两条空可选路径未验证非空负载，合成数组不包含真实聊天内容。
