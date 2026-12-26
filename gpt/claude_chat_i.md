# JOB I · 未登录状态下的列表、消息行和场景实验

对象为 Claude 1.261223.19 的 arm64 MAIN。下文十六进制地址均相对映像起点。对原件与本地补丁后的可执行文件核对 Swift 字段记录、元数据布局、View 一致性描述符及其方法入口。运行结论和 run ID 见[交接](../HANDOFF_claude.md)。所有新代码只编译到模拟器，使用测试窗口和固定的本地值。没有账号、网络请求、已登录路由或伪造服务响应。

## 真实上层视图的边界

| 视图 | 所需的实例 | 为什么不能直接运行 |
|---|---|---|
| ChatViewContent · +42343d8 | 字段 +44878c0 是不可选的 ChatModel<Cards>。+3faf938 指向 getter +5854e4，第一条指令从 Swift self 取该引用，经 +5a67e0 到 +5a6964、+5a6974 的 ItemView 及 Optional 元数据访问。 | 后续 +5a74f8–508、+5a7808–818 从模型元数据 +904、+896 取实例字段偏移并解引用。+425d22c 所示字段向量起于第 12 字，以上依次对应第 101、100 号字段 ChatActionsModel 和 ChatStore。它还在 +5a7610 等处保留模型供闭包使用。空引用或只带类型信息的对象都不合法。 |
| ChatView、ChatMessages、ChatOverlays · +4237d44、+42345b8、+423457c | 各自直接持有同一类模型。ChatModel 的描述符 +425d204 记录了 262 个字段。其中 +44a91f0、+44a91fc 是上述两个对象，+44a9304、+44a9310 是不可选的 AccountSession 和 MembershipStoring 存在类型。 | 没有发现无需账号和依赖注入的模型构造路径。不能保证手工构造时不会启动真实订阅和同步。未执行上述四个视图的 body。 |
| ChatListView · +4203be0 | +4413d4c 持有 ChatListModel。描述符 +4249c24 有 18 个字段，+4494908 是 RecentsItem 的 SyncedQuery，+4494938 是 MembershipStoring，另有搜索、行操作、未完成任务观察器和分析依赖。 | 无可独立调用的惰性本地列表初始化器。未调用 +bd38e8 的完整列表 getter。 |
| MessageList.RowView · +42d2ba4、MessageBlockView · +42bdcc8、PromptBubble · +42c83ec | 分别依赖 MessageListDataSource 的关联类型和行模型，消息内容与操作上下文，以及 HumanMessageFacts、交互闭包与环境。 | 没有伪造这些协议的见证或给真实账号对象注入临时行。 |

## 实际调用哪些应用 getter

[ClaudeChatLeaves.c](../shim/ClaudeChatLeaves.c) 先核对映像边界、描述符、字段、View 见证记录、getter 和指令。元数据请求使用应用已有类型。只有布局、对齐和字段偏移符合预期时，[ClaudeChatLeaves.swift](../shim/ClaudeChatLeaves.swift) 才打开对应的 View 元类型，调用实际的 `value.body`，将返回的具体视图交给 AnyView 管理。表中的序号与 views 探针的 local-body 一致。每个序号直接调用两次。最后一行每次还会重新构造其内层气泡。

| 序号 | MAIN 类型和本地输入 | 一致性 / getter → 实现 |
|---|---|---|
| 0 | ClaudeConversationUI.QuestionPreviewMarkdown，单个 String | +40a76d0 / +12c6d88 → +1b3678c |
| 1 | ClaudeConversationUI.ComposeMessagePlaceholder，空结构 | +40a2818 / +132d828 → +1b9cb14 |
| 2 | ClaudeChatFeature.IncognitoLabel，空结构 | +3fa35b8 / +132acb0 → +1a0ea34 |
| 3 | ClaudeChatListUI.RecentsSectionHeaderWithTrailing<Text>，两个 Text | +3fb0ef8 / +7b2248 → +7cc1c0 |
| 4、5 | ClaudeConversationUI.TurnStartCaptionRow，分别使用 human 和 assistant 的 Sender | +3fab2d8 / +132bce4 → +19fd11c |
| 6 | ClaudeTranscriptUI.UserMessageBubble<Text>，Color、Text 和两个 Bool | +3fb2de8 / +bd39bc → +cbfa30 |
| 7 | ClaudeTranscriptUI.UserMessageRow<AnyView>，HorizontalEdge 和序号 6 的结果 | +40ddcd8 / +bd43c4 → +cca1b0 |

TurnStartCaptionRow 的构造见 +c5d6a8 → +1588358。+1588378–380 在首字段 TurnStartLabel 之后，按元数据表给出的字段偏移写 Message.Sender。实验以真实元数据和枚举值见证构造 DisplayText.verbatim(String)、Optional<Icon>.none 与 Sender。专门核对关联类型和有效标签，不猜测含 LocalizedStringResource 的枚举布局。UserMessageBubble 与 UserMessageRow 也见于 +126e9b8、+126eaf8 及 +1d623d8、+1d624e8 的访问器调用。测试固定了可在本地合法创建的内容类型，不推断应用一定使用完全相同的特化。

## 挂载、增量和前后台

`CC_CLAUDE_PROBES=all` 中的 views 仅检查 getter 及其结果的生命周期。另由 `CC_CLAUDE_RUNS=1` 的 cycle 在真实未登录应用进程独立窗口启动 [ClaudeChatCycle.swift](../shim/ClaudeChatCycle.swift)。原 scene 计数器仍在。单独读取 cycle/selftest_claudechat.txt，缺少完成记录或断言失败应令任务失败。

- 挂载本地两行 List、上述应用视图返回的 body 和本地编辑区，检查七个出现点、行位置、初始空草稿及控件状态。气泡在消息行内部。
- 分三步提供本地 Markdown，后两步附加片段。每次以新内容重新请求应用的 QuestionPreviewMarkdown。并列的可读文本由 Foundation 解析并单独断言强调标记、文本次序和末次显示内容。这个读回不代表已经验证 Claude 的完整回复渲染器或像素输出。
- 在 SwiftUI State 保存本地草稿和累计文本。验证空草稿到非空时本地控件的启用状态。按钮仅连接到计数器。两次重新设置同一根视图后，再以独立代次比对更新、草稿和文本。监听应用实际前后台通知，在恢复后再做一次更新。只记录计数和布尔断言，不记录文本或草稿。
- 没有执行历史记录读取、真实发送、网络流式传输、附件上传、语音或登录状态恢复。这个窗口与登录后生产界面的数据源、控件动作和状态持有方式存在差异。
