# c2 设备试用建议与外部返回条件

适用 Claude 1.261223.19。以下是按已有账号选择入口的建议。测试没有使用真实账号，设备签名、系统注册、服务方策略和登录持久化均未验证。

1. 原来用 Google 登录的账号，先点 Google。如果应用这次选择 Google SDK，该路径能用 iOS 16 系统会话和原有反向 scheme 返回。无法从按钮名称判断本次分派。遇到强制转到其他浏览器的登录页，不能据此假定仍在使用 SDK。
2. 原来用 Apple 登录的账号，优先选系统原生 Apple 面板。系统能否授权与安装后的签名、应用身份和权限有关。应用内网页窗口使用独立的临时存储，不共享 Safari 登录状态。提供方可能禁止嵌入式页面。
3. 使用邮箱时，若应用显示输入框且邮件提供验证码，在本机应用输入。只有链接时，邮件链接打开 Safari 后未回到应用，切回应用本身不会补送事件。不要自行修改链接或粘贴回调。组织账户若提供邮箱替代按钮或会话内登录且组织允许，可以选用。若只允许外部 SSO，不能保证这份安装可用。依赖 PRF 恢复的账号也没有可靠路径。
4. 不要分享验证码、跳转地址、网页截图或输入内容。只需记录所选入口、是否出现系统面板、是否回到应用和是否能打开列表。

## 系统能否把结果交给这份安装

- **应用自定义 scheme**。原主清单保留 `claude` 和与 `GIDClientID` 各段逆序相等的 scheme。前者并未被证明可接收任意登录事件，后者是 Google SDK 的回送方式。只有发起方确实选择该 scheme、安装时注册成功且接收代码识别此次请求，才有望完成。多个应用注册同名 scheme 时接收者不确定。HTTPS 地址不会自动改写成自定义 scheme。参照 Apple [Defining a custom URL scheme for your app](https://developer.apple.com/documentation/xcode/defining-a-custom-url-scheme-for-your-app)。
- **通用链接**。以这台手机实际安装后系统认可的签名身份和有效的 `com.apple.developer.associated-domains` 权限为准。需要对应主机的 `applinks:` 条目，站点经 HTTPS 发布的 apple-app-site-association 文件也要授权相同应用标识（App ID 前缀与 bundle ID，不能假设前缀总等于 Team ID）。相应路径及查询等要匹配 AASA 的 components 或 paths 规则，不能命中排除规则。iOS 16 正常分发还受 Apple CDN 更新与设备缓存、系统关联校验和用户选择影响。Safari 内同站点跳转通常继续浏览，直接在地址栏输入也不能验证派发。参照 Apple [Supporting associated domains](https://developer.apple.com/documentation/xcode/supporting-associated-domains)、[TN3155](https://developer.apple.com/documentation/technotes/tn3155-debugging-universal-links) 和[通用链接说明](https://developer.apple.com/library/archive/documentation/General/Conceptual/AppSearch/UniversalLinks.html)。
- **TrollStore**。保留了原清单的 bundle ID 和 scheme，但没有观察设备的最终权限、关联数据库、站点文件或安装注册。系统未建立或不使用这项关联时，浏览器可能完成网页跳转，等待中的应用仍不会收到事件。没有拦截全局派发或替应用接管链接。内嵌窗口识别自己的顶层导航是另一条独立路径，没有系统 17.4 的域名验证语义。
- **应用自身的下一步**。参见[邮件与 SSO 切换点](claude_web_i.md)和[SDK 及系统授权](claude_auth_routes.md)。无 SSO 分支可进入输入代码页面。有 SSO 时受组织要求和响应选项控制，可能先提供选择，也可能直接进入 SSO。应用自行判断是否进行第二次尝试以及使用哪个 scheme。未用在线响应判断出现概率。

本轮按离线约束工作。上列 Apple 文档为核对入口，未在线检查页面版本、域名关联文件或提供方行为。
