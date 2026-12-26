# c2 的参数包、视图值与意图卡片检查

## 元数据与值

- `CC_CLAUDE_PROBES=all` 的 chat 和 empty 分别启动新应用进程。empty 在首次六元素特化前强制创建空包。用原子记录断言首次特化顺序，反向遍历不是唯一依据。两个进程均对四个空索引、28 个含六元素类型的符号名各请求两次，核对身份、大小与步长有效性。对两个固定形状的 ItemView 和 DestinationView 各核对不透明结果及其见证，逐项比较五个关联类型布局，并检查两组 ExactlyOne 描述符不同。
- 原条件见证的私有参数在 WT[-1]。旧版 Swift 不能按新式包约束安全解释长度字。为六元素 Destination 新增 +7580，与 +7480 Action、+7400 零元及原通用类型分离。仅在既定两种 Destination 完成时注册两项具体协议记录，使用原实现和原条件参数向量。没有给任意 Action 承诺 Hashable，也没有全局改写动态协议查找。
- values 从 MAIN 得到真实元素类型和 Optional 元数据，检查元组和 ExactlyOne 布局，按偏移构造。六元素第 4 号槽（从 0 计）填入本地 FolderChangeReview 或由 +247d8b8 初始化的 FolderChangeReviewModel。其他槽用 Swift 初始化为 nil。执行值见证复制与两次销毁。对 Destination 另走 swift_conformsToProtocol、实际的 Swift 动态转换和 AnyHashable 相等性、hashValue 和固定 seed 哈希。零元也作动态对照。未对不承诺可哈希的 Action 调用 Hashable，未遍历每一种业务数据或进程间比较哈希。
- 两个进程的类型和元数据检查不会调用登录后的 ChatViewContent getter。[真实子视图和独立场景](claude_chat_i.md)说明了不能安全构造的模型及最接近的可执行层级。query 比对缓存，rows 执行真实解码见证，cursor 另在应用自带的 GRDB 中构造完整的 QueryPackCursor，通过 Statement 步进和 +d4af0 读值，核对列号复位与迭代结束。参见[内存 SQLite 零行与单行](claude_query_i.md)，未打开生产数据库。

## 意图按钮

MAIN +1a0d54c 的 ClaudeAskCard Button 仍按原 ABI 构造，+1a0d5c4 和 +1a0d5d8 给 +eba70 传入 true。该函数在 +ebb08 设置透明度为零，+ebb4c 禁止命中，+ebb94 隐藏辅助功能。+1b20258 的第二个位置沿用应用原有的 Optional.none 分支到 +1b2030c，写入标签 1，跳过 +1b202c8 的构造。没有改通用按钮、可点击链接或消息输入框。tools/claude_intents.py 核验版本与原指令，任一不符在写入前停止。单元测试逐位置破坏标记，gpt/verify_claude.py 重验最终映像。没有用真实账号渲染卡片。

另有 ClaudeWidgetRuntime.WidgetInstance 对 ClaudeWidgetDrawing.DrawnInstance 的协议记录 +4158e88，表 +488f5d8 经 +133189c、+133188c 到 +1909de0、+1909e40。此处外层要求精确的 Button/Toggle 类型，不能在 ABI 不变时将返回值换为 ModifiedContent。扩展从安装包中移除。未证实这些通用控件会出现在普通聊天中。若应用内独立 Widget 预览仍选择这些见证，动作不执行、开关绑定为常量，可能仍显示可点；未将其改派为其他业务动作。+190caf8 的意图辅助功能替代仅隐藏自身，不注册空动作。

## Encore-Lite

重新对照 af53e2a 的 older16、WebSignIn、packs.cpp 与 swift-runtime.md 第 11 节和[既有逐项比较](claude_pack_review.md)。参考实现的堆数组标记、完整键、内部缓存和递归完成等覆盖更广，未发现能直接补足本版实际缺口的替换。它不能单独解决旧式名称解码、QueryPackCursor 的父类表达式、缺失框架或图形绘制，WebSignIn 的 HTTPS 路径仍依赖新版系统。c2 对已出现的两个具体形状补充协议发现并直接验证，不引入第二套运行时拦截。没有复制或改编新的 Encore 源文件，未增加第三方来源行。
