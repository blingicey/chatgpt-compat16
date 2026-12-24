# 兼容日志和未知消息

## 路径与边界

设备库和模拟器库均启用 `shim/SafetyNet.m`。启动后将构建标签、应用版本、系统版本和异常证据写到容器的 `Documents/GPTCompat16.log`。文件超过 1 MiB 时轮转为 `GPTCompat16.prev.log`。通过 `gptc_log`、`gptc_logc` 或 `gptc_logs` 写单行，不应传递用户内容。写入使用追加模式。异常内容只保留种类、固定原因分类与镜像偏移，避免在日志中复制个人信息、设备标识和账户状态。致命信号路径只使用预先发布的镜像区间、固定缓冲区和信号安全的系统调用，记录 PC、LR 与故障地址，不解引用未知栈帧。已有信号处理器优先，安装后其他组件仍可替换这些处理器。最终以系统崩溃记录为准。

`tools/make_ipa.ps1` 的 `-Tag` 和 `-BuildDate` 组合写入暂存清单 `GPTCompat16Build`，开启文件共享和原位打开。文件共享会暴露整个 Documents 目录，应在发布前评估其他文件。019_device 运行了合成 XML 和二进制 plist 回归。未制作 IPA，未验证真实清单、Files 中的可见性或设备日志读取。

## 转发

NSObject 的实例和类方法优先调用原来的 `forwardingTargetForSelector:`，仅在系统转发过程、原目标为空、无方法签名且无自定义完整转发时转给共享对象。兼容方法只加在接收对象上，原类的可用性探测不变。直接查询、NSProxy、自定义签名、私有选择器、内存管理、密钥排除策略和权利撤销不应被吞掉。启动时 plist 布尔值 `GPTCompat16DisableNet` 可关闭消息兜底。未知消息按类、类或实例方法、选择器去重，最多保留 2,048 个组合。该表满后新组合可重复记录。

arm64 的返回值覆盖 x0、x1 和 v0 至 v3，可以返回 nil、零和 CGRect 等同构浮点聚合。间接返回结构体的存储大小和所有权不可推断，绝不写入 x8。Swift 非可选返回值、含回调或副作用的方法依然需要专用适配。已知的 37 项协议描述符保持 NULL。运行时如再遇未实现函数，`gpt_missing` 先写证据再终止，避免猜测调用约定。019_device 产物没有生成函数陷阱。

## 验证

- 011_welcome、012_obs、016_explore 均在 Swift 接收引用时崩溃。各次日志中的 PC 和 LR 与系统报告的头两帧匹配。
- 018_legacy 真实应用和 020_fixture 独立场景均完成 15 项检查中的 14 项。NSObject 实例和类、字符串、NSNull、双精度、CGRect、探测、KVC、performSelector、NSProxy、NSUndoManager 和 UIAppearance 的检查均符合预期。UIView 调用失败。018 中没有发现自测之外的缺失消息。
- 针对 UIKit 独立的转发路径增加了 UIView 外层处理和测试，新增子类、tagged pointer、自定义快速及完整转发覆盖。024_components 的 `safety_test.txt` 为 21/21，含 UIView、子类、类对象、直接查询、小整数、浮点和 CGRect、自定义快速和完整转发。日志显示小整数为 NSConstantIntegerNumber，不能证明运行时使用了 tagged pointer。026_glyph 和 030_all 在应用进程中也通过 21/21。034_daily 增加动态短字符串，`string-class=NSTaggedPointerString`，22/22 通过。模拟器测试未验证真机的 UIKit 私有类、间接结构体、跨版本行为、日志轮转或外部异常处理器的安装顺序。


## 轮转与并发写入

042_fixture 的独立宿主按设备默认阈值 1 MiB 轮转，不调整模拟器阈值。4 个并行任务各写 264 行，上一份日志为 1,048,839 个字符，当前日志 56,442 个字符。复核两个文件中每行的任务号、序号、固定长度内容和行尾，1,056 行完整且编号无重复。轮转后仍有 FD_CLOEXEC 标志。此前 dup2 会清除该标志，现已显式恢复。该次安全网 22/22，通过的还有按钮形状、生命周期与会话测试，滚动因创建窗口超时而失败。未测试存储空间不足、文件系统拒绝写入和故障时恰好发生轮转的场景。
