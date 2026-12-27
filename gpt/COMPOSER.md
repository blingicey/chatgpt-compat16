# 输入框组件集成自测

`CC_SELFTEST=composer` 只在模拟器编译，通过 `CCRoundLog` 创建位于应用下方的独立窗口。控件由 `UIHostingController` 承载，通过 `UIViewRepresentable` 使用多行 `UITextView`、两个真实的 `UIButton` 和一张本地系统图标。操作作用于本测试创建的控件。测试不读取会话、应用数据、相册或文件，不请求网络。

该测试模拟日常输入、切换会话和停止发送。用 126 pt 底部留白模拟键盘推动布局，输入框设置空的自定义 `inputView`。用持续 850 ms 的本地异步任务模拟发送。预览仅检验本地图片能否随按钮操作出现和关闭。结果不能说明真实键盘、输入法联想、附件上传、远端会话或登录后的实际聊天控制器已经可用。

## 验收

单独启动时建议 `wait=35`，`taps=none`，`extra=CC_TEST_HOST=1 CC_SELFTEST=composer`。组合运行时每个排在前面的测试至少需要 10 秒，另为窗口创建、首次布局与主队列延迟留出时间。检查模拟器结果中的 `selftest_composer.txt` 和进程状态。首轮检查在测试入口后约 0.65 秒，最后一轮在约 5.46 秒。7.7 秒超时由共享记录器计为失败。

| 检查项 | 条件 |
| --- | --- |
| empty、focus、insert、newline、growth | 空草稿禁用发送。获取焦点和编辑回调，插入两行短文本。输入框实际增高，光标停在末尾并保留焦点。 |
| keyboard、preview、dismissInset | 在原窗口测得 126 pt 上移，偏差小于 2 pt。恢复后通过 iOS 17.4 的 `performPrimaryAction` 在 iOS 16 触发预览，检查图像及真实布局。 |
| secondEmpty、secondDisabled、previewIsolation、secondDraft、firstRestored | 切入另一会话后无残留内容及预览，发送按钮恢复禁用。输入第二条草稿，切回恢复第一条。 |
| ready、optimisticClear、pending、cancelRestore、cancel | 操作真实按钮后，输入框暂时清空并显示停止按钮。停止触发任务取消，原草稿恢复且可编辑。 |
| secondPreserved、noLateClear、noLateCommit、blur | 第二条草稿仍保留。原任务完成时限后无多余提交，第一条草稿仍在，释放焦点后收到结束编辑回调。 |

全部通过应得到 `DONE composer pass=22 fail=0`。发生控件缺失、超时或提前退出时，不将部分通过计为成功。

首次独立宿主运行 `020_fixture` 通过 20 项，初始空草稿时按钮仍可操作。已将禁用条件同时接入 SwiftUI 环境和 UIButton，并增加切到空会话时的禁用断言。

`024_components` 在 iOS 16.4 独立宿主中通过本组件全部 22 项，初始按钮和空会话按钮均禁用，键盘上移实测 126 pt，取消后完成次数为 0。该轮另有滚动测试失败，不能据此判定完整测试集通过。

`030_all` 在原应用的模拟器进程中运行同一套独立控件，22 项再次全部通过。此处仍使用自行创建的窗口，未访问原应用会话。

## 输入、列表与逐段回复联合回归

`CC_SELFTEST=daily` 复用输入框、草稿、发送按钮和本地任务，在同一窗口增加 56 条固定行高的 `LazyVStack` 历史记录，使用兼容层的 `defaultScrollAnchor(.bottom)`。发送后，每隔 135 ms 向本地回复追加一行，共 12 行。独立的 `UILabel` 记录实际显示的文字。测试不会主动修改滚动偏移，也不会用代理滚到底部。

建议单测使用 `wait=35`、`taps=none`、`extra=CC_TEST_HOST=1 CC_SELFTEST=daily`。每次只排一个状态转换，在场景处于前台且上一步的可见控件已更新时继续。单步最多 0.9 秒，等待最终回复最多 2.75 秒，总预算 7.35 秒，外层记录器另有 7.7 秒超时。查看 `selftest_daily.txt`，预期 `DONE daily pass=16 fail=0`。

| 阶段 | 检查内容 |
| --- | --- |
| 初次布局与输入 | 列表内容高度超过 2,000 pt，定位到底部。获取焦点并输入一行，按钮可操作。模拟键盘使列表视口缩小 96 pt。 |
| 发送与回复 | 按真实按钮后清空草稿并切为停止。观察到中间文本为最终回复的非空真前缀。完成一次，至少四次实际渲染。检查标签位于可视区域、内容逐字相符、回复高度至少 250 pt、列表增高超过 260 pt。 |
| 草稿与房间切换 | 输入新草稿后还原视口，切到第二个空房间并验证没有第一间的回复和草稿。输入另一条草稿后返回，核对两份草稿、第一间的完整回复和焦点释放。 |
| 滚动位置 | 在初始、键盘出现、回复完成、键盘收起和切回房间后，使用 `contentSize.height + adjustedContentInset.bottom - bounds.height - contentOffset.y` 计算距底部的偏差，绝对值须小于 3 pt。 |

这一场景使用本地定时任务和固定文本，覆盖控件间的状态传递与布局协作。无法证明真实网络流、登录后的数据源和会话界面可用。

`034_daily` 独立宿主实测 `daily` 16 项、`composer` 22 项、`objc` 35 项均通过。逐段追加 12 次，标签渲染 13 次，检查中间态时读到 119 个字符，完成后及切回房间时均显示完整的 280 个字符。内容总高度从 2,352 pt 增至 2,666 pt，视口受模拟键盘影响缩小 96 pt，5 次距底部的绝对偏差均小于 0.001 pt。切回后两份草稿都保留。该轮独立的 `lazyread` 和 `scroll` 测试仍有失败，整个工作流未通过。

`041_all` 使用固定计时的旧版测试。在原应用进程内执行时，诊断转储持续约 7.2 秒，覆盖房间切换。模型已切回第一间，界面仍停在 2,352 pt 的第二间，恢复草稿和回复检查均失败，实际通过 14/16 项。同版 `042_fixture` 在独立宿主中通过 16/16 项。新版逐步等待实际界面更新，并要求返回时列表重新增高、回复可见且内容相符。主线程阻塞越过总预算仍计为失败。合并运行时应将 `CC_DUMP_AT` 放到全部组件检查之后。

`050_conform` 在独立宿主复验新版动作链，16 项全部通过。入口后 1.552 秒观察到首段 25 个字符，3.038 秒观察到完整回复，3.493 秒确认第二间已渲染，3.948 秒确认第一间恢复，4.180 秒结束编辑。切回后输入框显示 9 个字符，回复显示 280 个字符，列表高度恢复为 2,666 pt。5 次底部偏差仍均低于 0.001 pt。此轮同宿主的滚动测试通过 14/14 项。

`049_integrated` 在原应用的 iOS 16.4 模拟器进程中完成联合复验，工作流通过。新版 `daily` 16/16、`composer` 22/22。回复在 2.799 秒完整显示，第二间在 3.258 秒完成渲染，第一间在 3.712 秒恢复，3.935 秒结束编辑。两份草稿、280 字符的完整回复、2,666 pt 列表高度和 5 次贴底偏差均符合要求。这些数据来自独立窗口，实际登录后的聊天界面仍需设备验证。

## 独立模拟器宿主

`sim.yml` 的 `extra` 含 `CC_TEST_HOST=1` 时，`tools/sim_run.sh` 直接执行 `tools/test_host.sh`。该脚本只使用当轮构建的三个模拟器动态库。它不下载或安装原应用，在 `work` 下创建临时测试包，使用 `tools/test_host.m` 的窗口场景加载兼容层。构造器按既有间隔运行 `CC_SELFTEST` 及 `CC_OBSTEST`，Observation 用例自身承载刷新视图。为避免资源探测干扰，应用专属的界面转储推迟到测试时限之后。

产物 `test_host.txt` 记录场景是否就绪，`fixture_links.txt` 记录链接路径。每个自测的原始结果和日志位于 `work/result`，按需生成 `objc_verify.txt`。独立宿主的已加载框架与真实应用不同，仅能验证其已加载类型及兼容实现，无法验证原应用发送的选择器和实际界面。清单检查须另看 `docs/objc_gap.md` 中的说明。

宿主提前停止或启动失败时，脚本额外等待最多 15 秒以收集本次启动产生的崩溃摘要。只有成功解析的 `crash_summary.txt` 进入结果目录，不复制系统原始 `.ips` 文件。正常存活的进程没有这段额外等待。未采集到崩溃摘要时，提前退出仍判定为失败。

## 首帧、焦点与计时复核

059_host 的 composer 完成了前 12 项，在 7.728 秒触发共享超时。下一个入口在该测试开始后 6.956 秒就开始，距离是按进程启动时间计算的。改为从每组实际调用返回后再等待 10 秒，输入动作也在前一步执行后间隔 0.37 秒。动作数、7.7 秒超时、焦点、停止发送和草稿恢复断言都保留。060_spacing 和 061_composer 的输入框均通过 22/22，后者的最后一个步骤在 5.723 秒，后续组在 10.166 秒开始。

060_spacing 的 daily 首次检查未贴底，7.7 秒的主队列超时回调在 31.234 秒执行。该轮不能归为通过。没有证据确认是哪个调用造成了停顿。061_composer 在应用进程通过 89/89，离线会话在 4.125 秒内完成。064_repeat 原配置重跑，离线会话 4.221 秒完成，滚动测试首项失败。其 KVO 时间线显示，找到列表后 9 ms 检查时偏移为 −47，66 ms 才收到第一笔贴底偏移 2,118。其余 13 项滚动检查通过。

首项检查增加了独立于滚动位置的显示帧条件。发现实际列表后，至少观察到三次 CADisplayLink 回调并经过 150 ms，再回到主队列测量。等待期间不修改偏移、不根据测量结果重试、不重置截止时间。两套测试的误差上限仍为 3 pt。这个条件能把首次视图发现与首轮提交分开，不能消除真实线程阻塞。

065_frames 独立宿主的 9 组测试通过 106/106，原始记录逐项复核与汇总相符。滚动从 1,867 ms 等到 2,026 ms，初始 y 与底部均为 2,142 pt。离线会话从 874 ms 等到 1,030 ms，初始贴底误差小于 0.001 pt，4,265 ms 完成最后一步。输入框的最后一步在 5,676 ms。未重现 060 的主队列长停顿，不能证明此前的停顿已消除。

066_ui 的应用进程通过 89/89。首次滚动测量延后 165 ms，偏移与底部均为 2,142 pt。离线会话首项测量延后 162 ms，初始贴底误差小于 0.001 pt。离线会话最后一步在 4,292 ms，输入框最后一步在 5,698 ms。这两轮均未更改初始偏移或追加时的跟随条件。

## s17 长输入与键盘

旧的 `composer` 按是否出现换行字符选择 48 或 76 pt，验证编辑、草稿切换与取消。`daily` 的末段文字位于回复标签。两者都没有验证输入框的自动折行。s17 增加独立的 `long` 组，保留原有检查。

### 运行方式和数据范围

- `sim.yml` 在独立宿主中传 `extra=CC_TEST_HOST=1 CC_OS_GROUPS=long`。宿主只装兼容库，使用系统 `UITextView`。
- 两个应用分别选择 `app=chatgpt328`、`app=chatgpt342`，传 `extra=CC_SIM_OFFLINE=1 CC_APP_GROUPS=long`、`taps=none`。每组使用新模拟器，未登录。测试不触发网络、听写、上传或发送动作。只把本地构造的字符串交给测试控件，粘贴走 `NSItemProvider`，不读写通用剪贴板。日志只含类型标记、次数、几何数据和检查结果。窗口截图中只有合成内容。
- 应用内使用原生 `MessageInputUITextView`。工厂只在 arm64 模拟器编译，须通过 CGF 的 UUID、类、`sizeThatFits:` 入口及 Swift 初始化和可选高度方法的指令核对。失败时拒绝，不用系统控件充当应用证据。通过应用自己的 setter 设定最高可见高度并回读，逐步核对听写高度为 nil。只操作工厂新建并标记的对象，无全局替换。
- 两边使用同一自建窗口、`UIViewRepresentable`、代理和两个按钮。真实编辑器的固有测量、内容滚动和布局回调可被执行。实际聊天页的泛型模型、Coordinator、布局缓存、配置和按钮未装载。夹具的 SwiftUI 回答不能归给应用的 representable 见证。

### 测量方法

用 320 pt 宽的编辑区与 16 pt 等宽字体。底栏两个 64 × 44 pt 的按钮和 4 pt 间距共占 48 pt。这是夹具选值。每次编辑等待 UIKit 提交，不主动滚动、不重设光标到末尾、不用多次采样挑选通过结果。用 `UITextInput` 位置的纵坐标计算实际行数，避免读取 `layoutManager` 导致 TextKit 降级。另验选区、末尾插入符、末字符矩形、内容高度、滚动偏移和可见区。每个按钮检查边界与九点窗口命中，然后触发本地 `touchUpInside` 并要求动作次数恰好加一。命中和动作验证不代表触摸机器人真的按了按钮。

|文件后缀|编辑动作|
|---|---|
|single|插入三个字符|
|grow|追加 85 个字符|
|wrap|再追加 160 个字符，至少八行软折行|
|word|替换为 540 个无空格、无换行字符|
|paste|选中后通过 UIKit 粘贴 16 段，共 774 个 UTF-16 码元|
|delete|选中第 4 个字符到结尾，删除后剩一行|


### 三种放置方式与验收

以下是独立测试容器的行为。按钮位于编辑区下方。键盘组使用真实系统键盘和键盘通知获得的终帧，组内 PNG 由夹具窗口单独绘制，不包含系统的独立键盘窗口。可在对应的 `selftest_*.txt` 核对键盘矩形与按钮下缘间距。普通组使用空的自定义输入视图，底部留白 100 pt。

|组与输出|提议和放置|独立宿主 / 应用检查数|
|---|---|---|
|`long/selftest_composerlong.txt`、`long_*.png`|普通组。原生测量向上取整，有限正高度提议可降低回答。外层 `frame(minHeight: 44, maxHeight: 200)` 和纵向 `fixedSize` 约束放置。最高可见高度属性为 nil。|37 / 38|
|`long/selftest_composerhit.txt`、`hit_*.png`|键盘组。模拟扩大点击区域时的有限提议处理。原生编辑器设最高可见高度 200 pt。无高度提议时，回答取文本高度与 200 的较小值。有限正提议直接回答该高度。父布局取理想高度放置。|49 / 50|
|`parent/selftest_composerparent.txt`、`parent_*.png`|键盘组。使用相同编辑器、提议和回答规则，改为采用父布局实际提议的回答。单独选择 `CC_OS_GROUPS=parent` 或 `CC_APP_GROUPS=parent`，仍须分别提供宿主或离线开关。|49 / 50|

键盘两组都向 `LayoutSubview` 额外查询 0、600 pt 和未指定高度。600 pt 是人为对照，仅用于测量。只要实际父提议不同，就不能把该回答当成屏幕上的高度。`requests` 按“提议宽 × 高、原生测量高、代表层回答高”记录。`layout` 为父布局实际读到的高度。宽度取 320 pt。非有限提议保留在记录中，UIKit 测量使用最大有限值，测试不向 SwiftUI 返回无限框体。没有模拟听写、占位符、附件、环境配置值或父布局私有缓存。

普通与理想高度组对照逐步增长、达到上限、删短恢复。父提议组故意单列实际回答与理想高度之差 `delta`，并记录扣除 `adjustedContentInset` 的有效高度。答复一致和行尾可见不意味着外框一定随正文增长。三组都要求编辑成功、换行、选区在末尾、内容溢出时框内发生滚动、两按钮可见且可操作。窗口判据按屏幕像素比较末字符和插入符外框，要求整个外框在编辑区、安全区、面板、按钮行及键盘上方的交集中。另计与扣除 inset 后的滚动目标区域的像素差，保留 1 pt 容差。inset 本身不能证明像素被裁掉。对照 PNG 审核实际字形，插入符会闪烁，单张截图无法说明焦点状态。

完整版本证据、早期失败和限制见 `HANDOFF_int.md` 的 s17 节。

### 如何复核粘贴后的末行

以 `s17_15_3424` 的 iOS 16.4 为例，在 `sim-result/long` 核对同一组的 `paste.size`、`paste.end`、`paste.scroll` 和 `paste.keyboard`（有键盘时），再看 `long_paste.png` 或 `hit_paste.png`。坐标单位为 pt，截图为 3×。

- 原生高度 627，普通组在 nil 高度下回答 627，在高度 200 时回答 200。键盘组在 nil、0 和无穷高度下回答 200，在 247 和 600 时各自回答 247 和 600。此处的无穷分支是自测实现的保护逻辑。两组实际放置都为 200，内容偏移 419，内容坐标下的可见底边为 619。插入符从 599 到 620，末字符矩形从 599 到约 619.67。严格的 `paste.end` 分别测到 3 px 和 2 px 越界。
- 用 `parent/parent_paste.png` 对照。应用输入视图为 247，底部 inset 为 47，偏移仍是 419。插入符越过扣除 inset 的目标区域 3 px，但在实际窗口内。屏幕上蓝色插入符在前两图为 60 px，第三图为 63 px。
- 可按 `3 × (editor.minY + caret.minY − offset.y)` 定位首行蓝色像素，按 `3 × (editor.minX + caret.minX − offset.x)` 定位左缘，四舍五入到整像素。在预计宽度两侧各多取 1 px，按蓝色分量减红色分量大于 60 统计含蓝色的行。在编辑器左缘右侧 10 px 到插入符左侧 8 px 之间，取 RGB 三通道都低于 185 的像素，定位最后一条连续墨迹。上述三图的末行均高 27 px、含 3517 个深色像素，二值图相同。前两图末行墨迹到编辑器底部仍有 11 px。不能把末字符的排版矩形越界等同于字形缺失。

### 两版输入布局的静态核对

下表偏移均相对原始 `ChatGPT.framework/ChatGPT`，范围不含右端。两版分别从本地 arm64 映像的 `LC_FUNCTION_STARTS`、`__swift5_proto`、协议要求重定位、见证表、字段描述、ObjC 方法和 ivar 表交叉核对。S3 编号从 0 起。这里只说明代码路径，不能据此认定会话页面实际选用的开关、布局、样式或所获提议值。没有运行参考插件。

|内容|342|328|
|---|---|---|
|`MessageInputUITextViewRepresentable` 类型、`SwiftUI.UIViewRepresentable` 一致性|+0xb9aa660，S3/10968 +0x9d39da8|+0xb32c478，S3/9396 +0x9714d00|
|`sizeThatFits(_:uiView:context:) -> CGSize?` 协议要求记录 → 见证 → 实现|+0x9d39dfc → +0xe86718 → [0xe81b64, 0xe82030)|+0x9714d54 → +0xdce770 → [0xdc9fb4, 0xdca490)|
|`MessageInputLayout: SwiftUI.Layout` 的 `sizeThatFits`|S3/11177 +0xcfe610 → +0xcfe518，+0xcfe554 通过见证表 +0x18 间接调用|S3/9594 +0xc533dc → +0xc532ec，+0xc53324 通过相同槽调用|
|`MessageInputDoubleLineLayout: MessageInputVariantLayout` 的同一测量槽|S3/11176 +0x9d40fc0，表 +0xcc26818，槽 +0xcc26830 → +0xcffbf8 → [0xcff960, 0xcffbf4)|S3/9593 +0x971bcc8，表 +0xc524700，槽 +0xc524718 → +0xc54ab4 → [0xc54814, 0xc54ab0)|
|`MessageInputUITextView` 的听写高度读取|+0xe81d4c → [0x7d14968, 0x7d149d8)，另见 +0x7d15da8 的布局路径经 +0x7de0064|+0xdca1a0 → [0x76d58dc, 0x76d5948)，另见 +0x76d6d14 内的 +0x76d6da0、+0x76d6f18|
|输入框原生测量|闭包 +0x1034994 与 ObjC `sizeThatFits:` +0x7d15d70 共同进入 +0x7d1562c|闭包 +0xf653dc 与 ObjC `sizeThatFits:` +0x76d6cdc 共同进入 +0x76d6590|

**返回值和听写。** 两版第一个见证的 SwiftUI 导入符号均含 `So6CGSizeVSg`。有值出口（342 +0xe8200c，328 +0xdca46c）用 x0、x1 带宽高位模式，w2 为 0。无值出口的 w2 为 1。双行布局按 `CGSize` 使用 d0、d1。第三项以 x20 为 `MessageInputUITextView` 实例，查 `isDisplayingStreamingDictation`（+0xdac6728 / +0xd37a4f0），假时分别经 +0x2d16c / +0xb9da0 返回 x0=0、w1=1，即 `CGFloat?.none`。仅在听写时继续看 `usesFullDictationComposerHeight`，全高路径读取 `dictationParentMaximumHeight`（+0xdac67c8 / +0xd37a590），否则以 3 调用含字体、行距、文字内边距的辅助函数 +0x7d149d8 / +0x76d5948。该路径并不提供普通输入文本高度。不能把参考资料的四个寄存器一概解释成 min、ideal、max 等四个尺寸字段。

**父布局与提议。** 双行布局分别在 +0xcff9f0 / +0xc548a4 通过辅助函数查 `trailing`（枚举序号 6 / 7）。`input`（序号 2）由 +0xcffa18 / +0xc548cc 查找。未命中 `MessageInputLayoutCache.inputSizesByProposal` 缓存时，+0xcffb0c / +0xc549c4 调 `LayoutSubview.sizeThatFits`，传入原提议的宽、高及各自的 Optional 标志，未先扣除底栏。条件满足时，+0xcffb40 / +0xc549f8 以原宽、nil 高度测 `inputPlaceholder`（序号 4），取尺寸较大者。结果还取决于 `showsInputRow`、`inputCollapseProgress`、控件高度及 `verticalSpacing`。底栏不是常数 48 pt。这里能确认提议从 Layout 传给 input 子视图，不能证明经过外围修饰器后一定原样到达 representable，或父层一定给出某个高度。

两版的父布局分别在 +0xcfe50c / +0xc532e0 从 `updateCache` 中调用 `removeAll(keepingCapacity: false)` 清空上述字典。未观测会话页面每次编辑时是否实际执行此操作。

**尺寸与上限。** `ProposedViewSize.unspecified` 或显式宽 0 时，representable 返回 nil。其余提议以 `UILayoutFittingCompressedSize` 补缺维，走上表原生测量，调用父类 `sizeThatFits:` 及末行修正，再向上取整。`__Key_messageInputStyle: EnvironmentKey` 的 `defaultValue` 在 342 S3/79940 +0x7d07e54，经 +0x7d08714、+0x7d04cd4 调 +0x7d06f14，在 328 S3/75320 +0x76c8428，经 +0x76c8d1c、+0x76c5184 调 +0x76c73e8。两版 `MessageInputPartStyle` 的 `minHeight`、`minHeightDoubleLineLayout`、`maxHeight`、`maxHeightVerticalCompact` 位于 +0x60、+0x68、+0x70、+0x78，默认分别为 44、44、200、100 pt，末两项常量对在 +0xa35a0b0 / +0x9d0dc60。样式可被覆盖，200 pt 不是所有路径的无条件硬上限。

1. 342 +0xe82030 的条件 A 需 `usesDoubleLineLayout` 为真、`MessageInputPartModeling` 的布尔属性 `composerTextHitExtensionEnabled` 为真、`dictationLivePreview` 为 nil。属性由 +0xd8 见证槽 → +0xe55078 → +0xd12d04 → +0xde2dc4 的属性名定位。328 +0xdca490 的差异是 `_scrollsBehindControls` 环境值为真也可满足第二项，否则检查 +0xf0 → +0xda0a40 → +0xc66cd8 → +0xd2ca94 的同一属性。没有读取用户或服务器设置。
2. +0xe8208c / +0xdca4f8 读 `__dictationPublishedHeight` 的 `SwiftUI.LazyState<CGFloat?>.wrappedValue`。A 成立或该值存在时，取测量高与按 `verticalSizeClass` 选择的样式上限的较小者。两项均否时跳过这一步。把所得高度记作 h。
3. +0xe820c4 / +0xdca530 的条件 B 还要求 A、可编辑、`allowsTextInputFocus` 与 `isEnabled`。其中可编辑检查读实例 +0x12 的布尔位，按字段顺序及前两项引用布局推定对应 `canChangeText`。+0xe81f68 / +0xdca3c8 起，对缺失或非正提议高度保留 h。若有限正提议高度为 H，B 为假时取 min(h, H)，B 为真时取 H。于是即使先应用了样式上限，较大的 H 仍可能扩大输入视图。此处没有单独排除正无穷的判断。
4. +0xe82114 / +0xdca580 属于最后的 Coordinator 高度处理。它会查 `dictationLivePreviewController.preview`（ivar 偏移槽 +0xd70e418、+0xdac6700 / +0xcfd6580、+0xd37a4c8）。它与 published 均为空时，按需取消任务，清除 `dictationRequestedHeight`（+0xd70e460 / +0xcfd65c8），保留第 3 步传入的第二个高度参数 d1。其他分支可使用 `dictationInitialVisibleHeight` 或已发布高度，不能从无听写试验外推。
5. `updateUIView` 见证 +0xe866ec / +0xdce744 → +0xe83630 / +0xdcba1c，分别在 +0xe840b8 / +0xdcc394 调 `maximumVisibleTextHeight` 的 Swift setter +0x7d151bc / +0x76d6118。B 为真时写入样式上限，否则写入 nil。+0x7d1506c / +0x76d5fd4 按 `max(0, bounds.height - maximumVisibleTextHeight)` 算底部遮罩留白，缺值取 0，按差量调整 `contentInset.bottom`，必要时修正偏移，布局时也会复查。大框可能服务于扩大触摸区域，必须连同实际可见行、滚动、按钮命中和底栏位置判断。

**编辑器中间层。** `__swift5_typeref` +0xaabe146 / +0xa5bc460 的同一条 32 字节类型引用中有 `ModifiedContent`、`MessageInputUITextViewRepresentable`、`MessageInputEditorLayoutModifier` 与 `StrandedBoundsRepairModifier`。编辑器修饰器的 `ViewModifier.body` 见证 +0xe56274 / +0xda1ca4 进入 +0xe55b9c / +0xda158c。两版都先加 padding，再应用 `frame` 和 `fixedSize`。下文用 E 表示修饰器是否开放纵向伸展。按字段描述与分支可还原下列条件，未将无符号方法命名为特定业务功能。

- R 为 `hasDictationLivePreview || retainsDictationTranscriptRow`，见 +0xe55cd0 / +0xda16cc 起。D 为 `MessageInputPartModeling` 见证槽 +0xc8 的布尔返回值，见 +0xe55d08 / +0xda1700。对 `MessageInputViewModel`，该槽经 +0x1093160 / +0xfc1820 分别转向 +0xde2b6c / +0xc66bf4 的多条件判定，无法由系统版本或是否听写唯一确定。
- 342 在 +0xe55d24 取 +0xd8 槽，结果可简化为 `E = !R && D && composerTextHitExtensionEnabled`。328 在 +0xda172c 先读环境值，+0xda1734 才有条件取 +0xf0 槽，结果为 `E = !R && D && (scrollsBehindControls || composerTextHitExtensionEnabled)`。两版对 E 的栈写入分别在 +0xe55d50 / +0xda1760。
- E 为真时，修饰器把 `maxHeight` 传为 nil。为假时，根据垂直尺寸类别读取样式高度。见 +0xe55f8c / +0xda19bc 起及 +0xe5602c / +0xda1a54 的 `frame` 调用。外层在 +0xe56070 / +0xda1a9c 执行 `fixedSize(horizontal: false, vertical: !E)`。由此可知大正高度有可能通过父布局及修饰器，但应用并没有在此构造固定的大高度。是否真的到达编辑器，还取决于 SwiftUI 给出的提议、实际分支和外围修饰器。E 与 representable 自己是否采用较大提议的条件需分别核对。

**未决条件。** `composerTextHitExtensionEnabled` 是 `MessageInputViewModel` 的惰性属性。+0xde2dc4 / +0xd2ca94 首次读取走依赖对象的配置查询，之后读本地缓存。342 查询入口 +0x8f82700 把传入的布尔位交给闭包 +0x8f87124 选择间接调用的方法，传入 0 不足以证明默认返回 false。未观测实际设置及其服务端取值，也没有为测试修改设置。单测窗口中自建的 representable 和按钮不能替代该泛型模型、其 Coordinator 与实际父布局。即使原生编辑器测量通过，也只能对实测条件下的文本排版、滚动和合成界面下结论。

**模拟器构造依据。** 两版 `makeUIView` 见证分别为 +0xe866e8 / +0xdce740，闭包 +0x10355bc / +0xf6604c 进入 +0xe823e4 / +0xdca854。在 +0xe824fc / +0xdca990 以零矩形、x0=0、x1=1、x20 为已分配实例，调用初始化入口 +0x7d137f8 / +0x76d4794。对应 Swift 分配入口 +0x7d137b4 / +0x76d475c 使用相同显式参数和 x20 类元数据，先分配再调同一入口。直接创建此子类可以测其原生排版和滚动。完整 representable 另需真实的泛型模型、环境、Coordinator 与父布局。本次未调用真实聊天页的泛型见证或自行构造它的泛型参数。
