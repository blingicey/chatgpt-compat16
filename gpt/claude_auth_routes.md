# JOB H · Claude 登录入口的静态核对

对象为原始 Claude 1.261223.19 (51494958882) 的 arm64 主程序。下文的 `+` 数字均为从该映像 `__TEXT` 起算的十六进制偏移。根据 Swift 描述符及字段记录、协议见证表、异步函数记录（`Tu`）、续体、ObjC 消息和参数构造追踪。分支经过折叠跳表时列出最终目标。未运行登录流程，未访问提供方。这里只列静态名称和独立的路径或主机，没有记录登录输入、完整 URL 或回调内容。

## 登录方式与系统边界

| 入口 | 应用内证据 | 回调及限制 |
| --- | --- | --- |
| Google SDK | `GoogleSignIn` 见证 `+4cb6de0` 的异步链到 `+2bb06fc`，在 `+2bb07c0` 取 `SignInPresentationAnchor`。SDK 的 Swift 入口 `+32117a8` 调用 `signInWithPresentingViewController:hint:completion:`。 | SDK 使用下述旧式系统会话。scheme 来自 `clientIdentifierScheme`，本机逐字比较已确认其注册值等于将原件 `GIDClientID` 按点逆序排列的结果，具体值见 `Info.plist` 的 `CFBundleURLTypes[0].CFBundleURLSchemes[0]`。标准路径为 `/oauth2callback`，没有 HTTPS 主机参数。重签必须保留应用的 scheme 注册。另有 `GoogleReturnLinks`（`+191ead8`）及应用网页路由，无法凭 SDK 存在判定所有 Google 按钮都走 SDK。 |
| Apple 原生 | `+4c8a90` 附近有两种实现选择。原生分支 `+4c8b48` 取 `+4cb6850` 的见证，`+4cb6880` 经 `+415b9f8` 等到 `+2c740f0`、`+2c56940`。 | 使用 iOS 16 已有的 `ASAuthorizationController` 委托，无 web 回调。依赖签名和系统授权条件。 |
| Apple 浏览器 | 另一分支 `+4c8a98` 取 `+4cb6e38` 的见证。`+4cb6e70` 经 `+415b9d8`、`+142e500` 到 `+2e3f368`。 | 读取 `AppleHandoffStart` 的 `authorizeUrl` 与可选 `state`。由 `ProviderBrowserPage` 提供回调，生产构造用下述 HTTPS 主机与路径。此分支可能需要额外请求头，且应用读取回调的 fragment。 |
| 邮件 | `ClaudeAccounts.LoginRoute`（`+4219d0c`）有 `magicLink`、`magicLinkInvalid`、`ssoCallback` 和 `ssoCallbackInvalid`。 | 收到邮件链接的应用路由和 Web 会话完成回调是两个入口。`LoginModel.SSOAction`（`+422ee5c`）区分 SSO 和 magic link。`EmailStage`（`+421e168`）有发送、输入代码、验证代码、验证深链和错误等状态。`PendingMagicLinkLogin`（`+42b47e0`）带可选 `codeStep`。`MagicLinkBindRejection.Reason`（`+42a0834`）有无待处理邮件、邮件不匹配两种拒绝原因。不能由此断言普通邮件登录必经 `authenticate` 或一定会提供手输代码。 |
| SSO | `SSODestination`（`+422e9fc`）有 `webAuthenticationSession` 和 `externalBrowser(browserName:)`，`+2c65164` 附近分支。`RequiredBrowserSignIn`（`+42beb50`）还有 `webSession(page:callback:)`、`browserApp`、`notDefaultBrowser`、`unavailable`。 | 内部 Web 会话有固定 HTTPS 构造和受条件限制的第二次尝试。外部浏览器有自己的可用性、默认浏览器及回到应用的约束。不能把二者视为同一条成功路径。 |
| 平台通行密钥与安全密钥 | `+259a678` 等四处 SwiftUI 调用，详见下表。 | 系统授权结果，无浏览器回调。三处带 PRF 的路径对应 `ClaudeSavedLogin`。iOS 16 无 PRF，用户可能完成系统验证但无法恢复依赖 PRF 的保存登录。未见首次使用任何登录方式都必须经过这三处的依据。 |

## 回调的实际来源

- `ClaudeCoreTypes.WebAuthCallback`（`+41fcf98`）包含 `Scheme`（`+420debc`）及两个字符串。唯一找到的两种新式 ObjC 回调构造在 `+295b464`。第二字非零走 `+295b4ac`，从前两字取字符串给 `+295b4c4 callbackWithCustomScheme:`。为零则从偏移 16、32 取主机与路径给 `+295b498 callbackWithHTTPSHost:path:`。该工厂的直接调用点为 `+2d6bc3c`、`+2d6bb6c`、`+1e1c0f8`。工厂支持自定义 scheme 本身不能证明所有者会看到该分支。
- `+2815968` 调用 `+124376c` 选择环境，从 `+39cfa34` 读主机表。生产主机为 `claude.ai`。`+281598c` 将前两字清零，`+2815990` 写主机，`+2815994` 经 `+d1db8c`、`+8120` 取 `+3bb2b50` 的路径字面量 `sso-callback/ios`（无前导斜杠）。应用自己的 `+1874328` 校验例程比较 scheme、小写化的主机及端口（`+1874410` 至 `+18744b0`），拒绝含 user 或 password 的地址（`+18744cc`、`+18744dc`），在比较路径前去掉两端斜杠（`+187444c` 设字符集，`+187450c`、`+187452c` 裁剪）。仅匹配主机或路径前缀不足以确认回调。
- `+2c74304` 将此值写入异步帧偏移 352，`+2c7433c` 取 `ProviderBrowserPage`，`+2c7439c` 至 `+2c743a8` 按 `+4d65e70` 的字段偏移经 `+1364a48` 复制六字。`+2c4194c` 读该字段。`+2c743cc` 将模型偏移 696 的偏好写入 `+4d65e80` 指向的字段，供 `+2c41968` 读取。实际偏好由调用时的状态决定。
- SSO 的 `+2c43e78` 和 `+2c6e664` 也调用 `+2815968`。前者的 `+2c43e80` 取 `WebAuthenticating` 的字节偏移 24，后者经 `+2e13d84`、`+2e13dc4` 到 `+2e13e20` 的同一见证槽。前一路在 `+2f1d1bc` 根据异步错误分流。无错误经 `+2d69e8c`、`+2d69ed0` 重新构造预期回调，`+2d69f00` 调 `+2cf2dfc`，后者用 `+1874328` 校验返回地址，失败分支在 `+2cf2e38` 构造 `SSOCallbackAddressError`。有错误进入 `+2d6ae7c`，`+2d6aeb4` 经 `+da1664` 检查取消（含 `+da16bc` 的 `CocoaError.userCancelled`），命中时 `+2d6aebc` 起形成 `ProviderSSOPageEnded.closed`（`+42a07e0`），否则保留错误。
- 应用还注册了 `claude`，其原件签名声明了 `applinks:claude.ai`、`applinks:applinks.claude.ai`、`applinks:links.email.claude.com`、`applinks:click.email.claude.com`、`webcredentials:claude.ai`、`webcredentials:auth.claude.com` 等。路由表 `+497efc0`、`+497efd0`、`+497efe0` 有 `login/app-google-auth`、`login/popup-google-auth`、`login/apple-callback`。这些名称不能单独当作 `callbackWithHTTPSHost:path:` 的实参。原件声明也不能证明重签后的关联域名已通过系统与站点验证。

### SSO 的第二次 Web 会话

另一路在 `+2c65174` 分出，经 `+2fa45c0`、`+2c6e628`、`+2c6e664` 提交上述 HTTPS 回调，`+2f25530` 续体无错误到 `+2d36400`，有错误到 `+2c6520c`。这里存在一条实质性的条件分支。

1. `+2c6523c` 至 `+2c65250` 要求错误可转为 `WebAuthSessionError` 且标签为 0（`refusedToStart`）。还须通过 `+2c6526c`、`+2c6527c` 两处运行时条件，未确认其在设备上的值。失败时 `+2c652b0` 将该标签单独引至 `+17fe3b0`（含 `SSOPageNotOpened` 分支），其他错误经 `+2d89b5c` 再检查取消。`presentationContextInvalid` 与普通取消都不满足第一次检查。
2. 满足条件时 `+2c6532c` 建立新任务帧，`+2c65388` 为 `SendMagicLinkResponse` 分配空间。经 `+2c42c40` 到 `+2c22a64`，`+2c22afc` 取相应响应。该类型（`+42bb590`）前两字段为可选 `ssoUrl`、`ssoCallbackUrl`。它另有 `ssoBrowserRequirement`（`+429e79c`，Chrome 或 Edge）。模型 `SendMagicLinkRequest.AlternateSSOReturn`（`+429baa8`）仅见 `customScheme` 一种 case。
3. `+2c22c50` 至 `+2c22cb4` 要求两个 URL 均存在。`+18ba2e0` 拆第二个 URL 的 scheme、host 和 path，`+18ba33c` 与 `https`（`+124d824` → `+80fc`，静态偏移 `0x65f`）作字符串比较。相等则 `+18ba348` 清空回调结构前两字，否则保留动态 scheme。缺 scheme 或 host 时地址构造失败。`+2c22ccc` 起转换为 `refusedToStart`。成功时 `+2c22d1c` 复制构造结果，`+2c22d54` 将其传给 `+2fa3af0`，与第一次共用 `+2e13e20` 见证槽 24。续体 `+2f1d148` 成功 `+2d1fadc`，失败 `+2d1fb24`，再由 `+2f246f8` 分到 `+2d360bc` 和 `+2d89aac`，后者也有 `SSOPageNotOpened` 与常规错误两支。

此处 scheme、host 和 path 来自应用收到的响应。仅凭本地 `claude` 注册项不能断言响应提供哪一个地址，也不能保证发生重试。

## 两种 Web API 与错误分流

`ProviderLoginButtons`（`+42b90b0`）动作 `+1786468` 经 `+4188000` 到 `+2e8e970`，`+2e24a28` 经 `+17e1050` 取环境值，`+4181b18` 到 `+2fadc24`，`+2fadc6c` 配对见证表 `+488b938`。下列两槽均使用 iOS 17.4 的 `WebAuthenticationSession.authenticate(using:callback:preferredBrowserSession:additionalHeaderFields:)`。两处没有发现阻止在 iOS 16 进入该调用的本地版本检查。

| 见证槽与调用点 | 输入和偏好 | 续体 |
| --- | --- | --- |
| 表偏移 24，`+4183348` → `+2e8a008` → `+2f98dac` → `+2f97cc8` → `+2d6bbdc`。读 `Tu` 于 `+2d6bc74`，尾调 `+2d6bcac` | `+2d6bc3c` 构造回调。偏好位为 1 时 `+2d6bc50` 取 `.ephemeral`，否则 nil。`+2f97cdc` 经折叠跳表至 `+ff44` 取得空字典，缓存后 `+2d6bc8c` 送 x4。 | `+2f20bdc` 释放回调引用，成功 `+2f4f8ac` 交回 URL，失败 `+2d6b9f8`。 |
| 表偏移 32，`+4183350` → `+2e8dcf4` → `+2f96370` → `+2d6bb20`。读 `Tu` 于 `+2d6bba4`，尾调 `+2d6bbd8` | `+2d6bb6c` 构造回调。`+2d6bb74` 经 `+add394` 比较 1，相等时 `+2d6bb80` 取 `.ephemeral`，否则 nil。`+2d6bbc0` 将传入的字典装入 x4。 | `+2f2076c` 成功 `+2d35048` 交回 URL，失败 `+2d6ba98`。 |

Apple 浏览器分支在 `+2e3f3bc` 调 `+2879e94`，有 `state` 时构造一个名为 `X-Claude-Apple-State` 的字段（`+2879ed4`），否则空字典。经 `+2e3f3c4` 的间接调用和页面见证 `+475ce00` 到 `+2bb04b4`。这里对是否传递字段有额外限制。

- `+2bb0510` 至 `+2bb052c` 要求启动 URL 的 scheme 小写化后是 `https`。`+2bb0548` 取预期回调主机，`+2bb0558` 取启动 URL 自己的 path，`+2bb0584` 用上述校验例程核对启动地址。此处检查启动地址是否可携带该字段，并未要求启动页路径等于回调路径。
- `+2bb0614` 至 `+2bb0624` 保存检查结果及字典，`+2bb0678` 取记录 `+4187f90` 到 `+2e75bac`，`+2e75be4` 读取该标志。进入 `+2c41914` 后，`+2c41978` 根据标志决定沿用字典或传空字典，`+2c41994` 取偏移 32。

`+2f2b320` 的出错分支 `+2d26028` 清理并传回错误。成功分支 `+2d97f7c` 在 `+2d97fb0` 取 fragment，按 `URLComponents.query` 解析，`+2d97fc4` 先找 `code`，无此字段时 `+2d97fe0` 读 `error`。`AppleHandoffRefusal`（`+42a7e8c`）区分 `cancelled`、`expired`、`invalidResponse`、`internalError`。取消走空返回，缺失或不识别归为 `invalidResponse`（`+2d97ffc`），其余非零拒绝在 `+2d98008` 形成错误。兼容层需要完整交还系统返回值，包括 fragment。

两个 SwiftUI 入口均先经 `+17eea4` 检查启动 URL 的 HTTP/HTTPS scheme，`+2d6bb40` 和 `+2d6bbfc` 未通过时走 `WebAuthUnsupportedURLError`。会话抛错后先尝试转换为 `ASWebAuthenticationSessionError`，转换失败沿原错误路径返回。转换成功时 `+2d6ba4c` 或 `+2d6baec` 经 `+ac1e1c` 检查任务取消，已取消则优先传播任务取消。其余走 `+208b74c`。

| 系统错误 | 应用逻辑 |
| --- | --- |
| 1，用户取消 | `+208b7e0` 分支查询 `NSLocalizedFailureReasonErrorKey`、`NSLocalizedDescriptionKey`、`NSDebugDescriptionErrorKey`。命中可进入 `WebAuthSessionError.refusedToStart`。普通无额外说明的取消在 `+208b888` 构造 `CocoaError.userCancelled`。 |
| 2、3 | `+208b7b8` 和 `+208b794` 分别映射 `presentationContextNotProvided`、`presentationContextInvalid`，见 `WebAuthSessionError` 描述符 `+42a2bc0`。 |
| 其他 AS 错误 | `+208b7e4` 至 `+208b8a4` 保留原错误。 |

### Window 见证与直接 ObjC 入口

在主程序 `__swift5_proto` 中按协议描述符 `+42eed50` 检查到两个 `WebAuthenticating` 遵循记录。除上述 SwiftUI 实现（`+409dda8`）外，另一个为 `WindowWebAuthenticator`（`+3fa1f88`）。后者的见证表 `+4763cd0` 在 `+2976f8`、`+35edcc` 装配。槽 32 经 `+415c1a0`、`+2b089fc`、`+2f952c8` 到 `+2e03df8`，在 `+2e03e10` 检查字典元素个数。非空时 `+2e03e24` 直接形成应用自身的 `WebAuthHeaderFieldsUnsupported`（`+4263fe8`）。为空才经 `+2e03e3c` 转给槽 24，由 `+415c198`、`+2e830b0`、`+2f95f08` 到 ObjC 路径。该前置限制与 SwiftUI 见证槽 32 允许传字段的行为不同。

- `WindowWebAuthenticator` 在 `+2c74538` 附近检查窗口，缺失时产生上下文未提供错误，`+2c74574` 检查启动 URL。`+2c74690` 经 `+13bf2b0` 至 `+1e1c098`，使用调用者传入的回调结构和同一个 `+295b464`，**无法为该通用入口指定唯一固定主机或 scheme**。`+1e1c170` 调用新式 `initWithURL:callback:completionHandler:`，`+1e1c19c` 配提供者，`+1e1c1ac` 配临时会话偏好。`+1e1c1bc` 启动失败走 `+158ad48` 的上下文无效分支，成功则留存会话。未发现直接发送 `setAdditionalHeaderFields:`。`+2a94b7c` 经 `+12ff418` 到 `+184efa4`，优先返回 URL，否则传错误，二者皆空在 `+184f01c` 走 `URLError.unknown`。续体 `+2f1d8a0` 分到 `+2d62f18`、`+2d62ae4`，后者有取消分支并在 `+2d62c38` 复用 `+208b74c`。
- Google SDK 的 `+31db6cc` 取 `clientIdentifierScheme`，`+31db6dc` 取 `/oauth2callback`，`+31db6f4` 组合，`+31db70c` 转成 URL。`+31e08c4` 从请求取 `redirectScheme`，`+31e0930` 调用旧式 `ASWebAuthenticationSession.initWithURL:callbackURLScheme:completionHandler:`，`+31e093c`、`+31e0948` 配提供者与偏好，`+31e095c` 启动。附近还有 `+31e0a08` 的 `SFAuthenticationSession`、`+31e0a94` 的 Safari 视图控制器和 `+31e0b48` 的外部打开路径，实际选择有条件。`+31e0c20` 起清理会话，成功在 `+31e0cc8` 调 `resumeExternalUserAgentFlowWithURL:`，失败在 `+31e0c88` 形成 SDK 错误码 −3 并在 `+31e0ca8` 传回失败。此处不能把所有 SDK 错误推断成用户取消。

### Google 的接入和返回

`+3162634` 和 `+316263c` 将 `ClaudeGoogleSignIn.GoogleSignInAuthenticator` 元数据 `+498e630` 与见证 `+498e5f0` 配对。`GoogleSignIn` 的 `+2bb08a4` 经 `+4188140`、`+2e6a6d0`、`+2e23f4c` 到 `+2e23f98`，读取见证槽 24。对应的 `+498e608` 指向记录 `+39f8fb8`，经 `+321205c`、`+32114a4` 到 SDK 调用 `+32117a8`。

- SDK 外的应用返回链接检查 `+1147a7c` 与 `+191eae0` 都调用 `+117988c`。该函数将 scheme 转为小写，要求 `com.googleusercontent.apps.` 前缀（`+3bb2f90`），host 为 nil，路径等于 `/oauth2callback`（`+3bb2fac`）。见证槽 32（`+498e610`）经 `+3212134`、`+3211e34` 到 `+3211e6c handleURL:`。
- `+32117e0` 的成功分支取 SDK 用户对象，`+3211948` 发起 SDK 自身的刷新检查。`+32119c8` 成功后读身份字段与可选个人资料，`+3211b00` 调 `+3116fe8` 检查必需字段，缺失在 `+311700c` 形成 `GoogleSignInError.tokenMissing`。此为应用内现有代码的静态路径，未执行。
- 登录、刷新及结果封装三处错误路径在 `+3211c08`、`+3211c80`、`+3211b1c` 经 `+32125cc` 比较错误码 −5（`+32125d8`），匹配时清理并返回空结果，其他错误向上传递。此层的 Google 错误码与前述外部代理的 −3 分属不同层。`+2f2c65c` 的错误分支到 `+2d26318`，普通返回到 `+2d688dc`。空结果时 `+2d68970` 以 `Duration` 比较耗时，时间过短可在 `+2d68988` 转为 `SignInCancelledTooFast`，其余空结果直接交还。

## 系统授权与 PRF

Apple 原生分支在 `+2c569fc` 取 `ASAuthorizationAppleIDProvider`，`+2c56a0c` 创建请求，`+2c56a2c`、`+2c56a3c`、`+2c56a70` 请求 email 和 fullName。`+2c56ad4` 初始化控制器，`+2c56ae8`、`+2c56af4` 设委托与展示上下文，`+2c56b50` 经 `+18d7a78` 触发 `performRequests`。委托 `+25b5f94` 取 credential 并要求 `ASAuthorizationAppleIDCredential`，`+25b5fc4` 与 `+25b5fe4` 所读的两个必需字段缺失或不能转换为 UTF-8 时走 `AppleSignInError.unexpectedCredentialFormat`（`+25b6054`），`+25b6098` 读可选姓名。`+2f2c1ec` 成功至 `+2d22da8`，错误至 `+2c73d34`，1001 在 `+2c73d9c` 清理并返回空结果，其他错误沿错误路径返回。应用的错误类型还声明了并发登录和无展示窗口（`+42a4ea4`）。

主程序对 SwiftUI `AuthorizationController` 的四处调用如下。主程序直接检查的 `ASAuthorizationResult` 标签是 `.passkeyAssertion`、`.securityKeyAssertion`、`.passkeyRegistration`。未从这四处确认 `.appleID`、`.password` 或安全密钥注册标签的消费者。不能用通用桥支持的所有类型推断应用都用了它们。

| 调用和返回路径 | 有效系统结果 | 失败及降级 |
| --- | --- | --- |
| `performRequests(_:)`，`+259a678` 读 `Tu`，`+259a6e0` 调用，`+2f226d0` 续体 | 平台和安全密钥的 assertion 请求，设置允许列表及用户验证偏好（`+259a4d8`、`+259a4f0`、`+259a500`、`+259a528`、`+259a62c`、`+259a650`）。`+2b4f708` 和 `+2b4f718` 分别接受平台和安全密钥 assertion，读取 authenticator data、签名、credential ID、client data JSON 和 user ID。 | 非预期标签在 `+2b4f940` 产生授权错误 1002，缺 authenticator data 或签名在 `+2b4f78c`、`+2b4f81c` 产生同码。`+2c73db4` 将 1001 变为空结果，其他错误传播。本调用未见 PRF 要求。 |
| `performRequest(_:)`，`+2d9d0c0` 读 `Tu`，`+2d9d0e8` 调用，`+2f1f680` 续体 | `+2d9d0b8` 经 `+25b28e0` 创建平台注册请求。`+25b298c` 设用户验证，`+25b2a3c` 设排除列表，`+25b2a48` 取 PRF `checkForSupport`，`+25b2a68` 写 `.prf`，返回同一请求。`+2b4f5a0` 只接受 `.passkeyRegistration`，随后读 attestation、credential ID、client data JSON。`+2b4f650` 取 PRF，`+2b4f66c` 读 `isSupported`。 | `SavedLoginPasskeyRegistration`（`+42a7604`）的 `made` 携带 `givesSecret: Bool?`。有输出且不支持为 false，输出缺失在 `+2b4f668` 为 nil，二者有别。错误标签或缺 attestation 为 `failed`。`+2c72d54` 将 1001 归为 `cancelled`、1006 归为 `alreadyMade`，其余 `failed`。 |
| `performRequest(_:options:)`，`+2db7db4` 读 `Tu`，`+2db7de4` 调用，`+2f1f794` 续体 | `+2db7da8` 构造平台 assertion，选项由 `+2db7d74` 至 `+2db7d88` 的标志决定。`+2b4ec3c` 只接受 `.passkeyAssertion`，`+2b4ecfc` 取 PRF，有输出时 `+2b4ed28` 读 first，成功结果为 `signed`。 | 标签不符、authenticator data 检查不通过或缺签名走 `+2b4ecdc` 的 `failed`。缺 PRF 时 `+2b4ed14` 绕开 first，`+2b4ef48` 起返回 `noSecret(credentialId:)`。`+2c727ec` 将 1001 归为 `cancelled`，1003 且调用标志满足时为 `noPasskeyHere`，其余 `failed`。见 `SavedLoginSignedAnswer`（`+42bed58`）。 |
| `performRequest(_:options:)`，`+2debb6c` 读 `Tu`，`+2debb98` 调用，`+2f27de4` 续体 | `+2debb60` 构造平台 assertion，选项由 `+2debb88` 从异步帧读取。`+2b4e20c` 只接受 `.passkeyAssertion`，`+2b4e274` 取 PRF，有输出时 `+2b4e29c` 读 first，成功结果为 `secret`。 | 标签不符或 authenticator data 检查不通过走 `+2b4e3ac` 的 `failed`。缺 PRF 时 `+2b4e288` 跳至 `+2b4e3b4`，`+2b4e3d8` 产生 `noSecret`。`+2c72970` 区分 1001 以及带条件的 1003（`cancelled`）和其他错误（`failed`）。见 `SavedLoginPasskeyAnswer`（`+42be998`）。 |

后两处共用 `+25b264c`，`+25b277c` 初始化 PRF 输入，`+25b278c` 构造 `inputValues`，`+25b27b0` 写请求属性。以上 PRF 读写点未见本地版本保护。iOS 16 的兼容实现应保留正常系统授权，缺失的 PRF 能力按应用已有的“不支持”或“无输出”分支处理。

上述地址只证明本构建的调用和应用内结果分流。最终采用的提供方、按钮与账号状态的对应关系、错误界面文案、系统签名及站点是否接受均未由静态检查验证。
