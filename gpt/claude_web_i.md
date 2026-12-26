# JOB I · Web 会话复核

适用 Claude 1.261223.19。偏移均相对 MAIN。沿用[入口审计](claude_auth_routes.md)中 Google SDK 的旧式系统会话和原生 Apple 路径。下面只涉及系统缺失的新 Web API。运行证据与每次 CI 的限制以[交接表](../HANDOFF_claude.md)为准。

## 拒绝与取消

+208b74c 将系统错误翻译为应用错误。+208b790–7dc 分别把 3、2 翻译成标签 2、1。+208b7e0 处理 1，+208b7f4–824 建立三个键（NSLocalizedFailureReasonErrorKey、NSLocalizedDescriptionKey、NSDebugDescriptionErrorKey）。+208b854 从字典查询结果的 Any 末字取类型，+208b85c 在该字为零时查下一个键。存在值时 +208b878 将应用错误标签置 0。没有比较文字。三个值均缺失时 +208b888 走 CocoaError.userCancelled。

| 事件 | 身份与结果 |
|---|---|
| 不支持的 HTTPS 回调或起始主机、请求字段、弹窗等 | 仍拒绝。通过 AS canceledLogin 和固定、不含请求内容的 NSDebugDescriptionErrorKey 告知应用 refusedToStart。Window 入口在取得可用展示者后异步传回此错误，避免直接以启动失败混同无效展示者。 |
| 无活动锚点 / 锚点无法展示 | 上下文未提供 / 上下文无效。SwiftUI 分别为 AS 2、3。Window 自身检查弱窗口。仅在 +1e1c0fc 对应的 Window 会话已有窗口但展示失败时，异步回复 AS 3。 |
| 点击取消、用户关闭或展示场景断开 | 无附加说明的 canceledLogin。 |
| SwiftUI 等待任务取消 | 取消会话并以 CancellationError 结束。若其他终点先取走回复，以先完成者为准。ObjC 会话本身没有 Swift 任务句柄。 |

ci006（cb61e5f，16.2）中，Window 缺窗口和拒绝路线均符合预期。但有窗口时同步 start 失败的两个 invalid 试验均未见目标错误元数据（测试值 −2），也不属于用户取消。+1e1c1d4 → +158ad48 内虽构造标签 2，外层还会区分 AS 与其他错误。没有证据确定该次返回的具体类型。为避免依赖这条失败传播路径，改经完成回调的 +2d62c38 → +208b74c 处理该情形。其他入口沿用原先的 start 语义。

仅应用的 +2c6523c–7c 决定是否重试。这里没有替代其余两个运行时条件，没有自行构造第二次请求或猜测返回的 scheme。直接 Window 见证的 32 槽在 +2e03e10–24 自行拒绝非空额外字段，这个分支在兼容层之前。没有改写应用的决定。

## 确认完成时机

- +295b464 在同一同步工厂生成两类回调。两个 SwiftUI 入口分别从 +2d6bc3c 和 +2d6bb6c 调用工厂。两处可能都传空字典。兼容层只在固定应用和布局命中时，检查有限的同步返回地址，区分 +2d6bc40 的查询消费者和 +2d6bb70 的片段消费者。每个回调只保留判别标志，不保留栈或写入诊断。
- SwiftUI 槽 24 的 SSO 等待非空查询项。槽 32 的 Apple 浏览器分支等待片段中的非空 code 或 error，与 +2d97fb0–8008 的消费方式一致。初始字段存在时也按 Apple 处理。Window 两槽共用 +1e1c0f8 且不传字段，无法从这一位置确定最初的消费者。无法判定的无字段回调可接受查询项或上述片段，仍存在混合路由歧义。只把原地址交还应用，不断言返回方或业务结果有效。
- 只接受顶层 HTTPS、精确主机、默认端口、无用户信息和原编码路径，允许一个末尾斜杠。结果不全时让正常页面继续加载。检查导航动作、响应、加载完成和主文档 URL 的 KVO 变更。没有读 DOM、注入脚本、访问 Cookie 或接管系统通用链接。页面一直不给出结果时仍需取消。
- 三个起始主机和唯一同源起始字段沿用 JOB H 的限制。可见导航携带该字段且地址已改变时拒绝，不主动向后续导航添加字段。无法用离线测试证明 WebKit 底层跨源 HTTP 重定向时的实际传输行为。
- 会话仅在启动后登记到主线程活动表。观察展示场景断开，处理面板从展示链移除、交互关闭和任务取消。结束时先取走回复，移除 URL 与场景观察、委托和表项，再关闭面板并回复。无需等待已断开场景的动画完成回调。

## 邮件和组织账户的切换点（静态）

- 没有 SSO 地址时，+2c674f0–500 跳到 +2c67634，再调 +1a8ae7c。+1a8aec8–eec 从 SendMagicLinkResponse（+42bb590）的字段 5 读 fallbackCodeConfiguration（+42822b0，包括字符集和长度），写模型的 codeFormat。+1a8b024–044 构造 email.enteringCode 并更新状态。+18d6fcc → +18d6664 → +18a0b10 调 +280bebc，按 +39ced70 表把 email 交给 +280bf20。该分支将 enteringCode 对应的 1 传到 +18a0b8c 的 step 字段，即 codeEntry。另见 +178e048 和 +178e100 的 LoginCodeVerificationView、+429e940 的两种 VerifyMagicLinkRequest 凭据（邮件地址和代码，或编码地址和 nonce）。有本机输入代码的路径，但只有邮件实际给出代码时才可用。
- +1a8af24–1a8af34 还可能检查已有 PendingMagicLinkLogin 的可选 codeStep（+1883ee0），+1a8af34 读取可选 linkExpiresIn。+1a8afac–1a8b010 分别编码空值或带 format、expiresAt 的 CodeStep（+42b1298），再经 +1905968 更新等待状态。不能由持久记录可空推断当前页面必然没有输入框。+2d5283c 也复用 +1a8ae7c。
- 响应有 SSO 地址时，+2c67518 取 ssoBrowserRequirement，+2c67538 选目的地（+422e9fc 分会话与外部浏览器）。+2c67540 调 +17f4054，除运行条件外 +17f40cc–d8 还读响应字段 4 即 magicLinkIntentAvailable。判断不通过或调用方分支值为 3 走 +2c675ac，直接以目的地更新 SSO 状态。通过且分支值为 4 走 +2c67560–590 的异步路径。其余通过分支在 +2c675c0–600 先建立 SSOAction 提示。+16a39e0、+16a3a14 依次构造标签 0、1，分别是 +422ee5c 的 sso(destination) 和 magicLink，另有 +16a3a54 的第三个按钮。可见一种等待前的邮件切换，不能保证每个组织出现。未发现强制外部浏览器时必有手动选择内置浏览器的开关。
- 注册 claude 仅说明系统有机会把该 scheme 交给程序。+d3374c、+d33a50 的两条邮件规则和 +d33bf0、+d33ea0 的两条 SSO 规则均调用 +c06b54（https），再分别拼 magic-link，或 sso-callback 和 capture-ios。邮件规则另取 client 字段与 ios，SSO 规则 +d33c70、+d33cb8 读 code 和 state。它们含有效与无效分支，和 +4219d0c 的四个 LoginRoute 情形对应。AppRoute（+4220430）包含 login(LoginRoute)，RouteRequest（+42927c4）保留独立的 scheme、host、path、query 和编码片段。RouteRefusal.UnroutedCause（+4220174）区分错误主机、登录链接、登录答复和缺少登录页等情形。这组外部路由没有显示接受直接换成 claude 的地址。Web 会话的第二次尝试则由 +18ba2e0 读取响应中的实际 scheme，不保证选它。Google SDK 独立的反向注册和回送检查见[入口审计](claude_auth_routes.md)。不改写邮件链接、不手动构造地址，也没有代替系统派发。

## 本地测试方法

- 模拟器的 web 应用探针检查 +488b938、+4763cd0 的四个原始见证槽和每个异步函数记录，再由同布局的 Swift 协议值派发。Window 使用新建的应用类实例和它自己的弱窗口字段，不访问默认单例。仅在该探针中，ObjC 初始化器只放行隔离的本地测试回调，禁止启动原生浏览器或加载网络页面。
- 覆盖仅响应、同时有查询与片段、先加载后更新、拒绝初始主机、无目标弹窗、交互关闭、任务取消、缺锚点、无效展示者、场景断开。额外字段经两个槽 32，分别验证 SwiftUI 请求限制和 Window 在建会话前的 WebAuthHeaderFieldsUnsupported。应用错误按 MAIN +47b9ae8 的枚举标签或 +479c088 的结构身份核对，不依靠显示名。使用独立的通知中心和可观察的测试地址源，共用实际 KVO 处理、响应决定和完成逻辑。记录只含事件名、状态与计数。核对原始地址是否一致、可见错误、重复事件后只回复一次、会话、页面、SwiftUI 适配对象和 Window 实例的弱引用释放。没有调用登录按钮、账户逻辑或提供方。Window 的任务取消试验同时触发底层停止，不能证明异步任务本身会取消 ObjC 会话。
- 宿主独立检验系统错误和两种初始化方式，另有内存 HTML 触发真实 WebKit 导航的测试。离线策略试验覆盖的是委托事件和 KVO 变更，不能替代真实的多站点重定向、Safari 状态、提供方嵌入限制或登录成功验证。
- 对照 Encore-Lite af53e2a 的 shims/older16/WebSignIn.swift。该实现有原生会话保活和系统可用时的额外字段转发，但 HTTPS 重载仍要求 17.4，也没有上述回调判别、取消和场景清理。这里沿用本项目的原生自定义 scheme 分支，另行实现按应用消费者判断的 HTTPS 方案。没有复制第三方代码。
