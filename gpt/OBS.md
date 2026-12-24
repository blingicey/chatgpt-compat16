# Observation 桥接验证

目标是在 iOS 16 的 SwiftUI 中把每次 Observable 变更投递给读取该属性的视图，并保留该视图的局部状态。模拟器结果不能证明 16.6.1 真机的私有 AttributeGraph 接口与 16.4 一致。

## 本轮设备行为与诊断

兼容库启动后首次解析 AttributeGraph 会写入 `obs resolve`。base 四位依次表示当前属性、建立弱引用、解析弱引用和失效。update 两位表示清除与恢复更新指针。dynamic 七位依次表示属性信息、创建间接属性、重新指向间接属性、取得所属子图、读取当前子图、切换当前子图与取值。1 表示取得入口，不保证版本间语义一致。日志不含地址和属性名。首次遇到无法识别的 DynamicBody 输入时写入 `obs layout dynamic=1 supported=0`。

`obs stats launch` 约在启动后 10 秒记录，后台切换时记录 `obs stats background`。unmask_fail 和 root 用于判断属性识别是否失败，suppressed 和 trailing 记录限流及最终合并刷新，self 表示跳过同一图属性的写回。dyn_new、dyn_flip 和 plain 分别记录新接入、切换和普通失效。drain_pump 表示通过 SwiftUI 动作投递，drain_direct 表示显式关闭刷新宿主后的直接投递，retries 为重试次数。普通失效也包含不需重定向的静态读者，不能据此单独判断兼容性故障。

| 主应用 Info.plist | 环境覆盖项 | 值为 0 时 |
|---|---|---|
| GPTCompat16ObsDyn | CC_OBS_DYN | 只做普通失效。动态视图可能保留旧值。 |
| GPTCompat16ObsUnmask | CC_OBS_UNMASK | 不再还原被标记的更新指针。可能增加整窗重建，导致局部状态丢失。 |
| GPTCompat16ObsPump | CC_OBS_PUMP | 恢复旧版主队列直接投递，仅用于故障定位，不能保证与异步绘制互斥。 |

三个键默认开启，支持布尔值或整数，环境变量优先。修改主应用的 plist 需在签名前完成。库在首次解析时读取一次。没有在真机上验证私有更新锁的覆盖范围。S9 作为已知限制保留，异步投递不携带调用方的显式动画事务。iOS 16 没有公开的当前事务读取接口。由值变化触发的隐式动画和普通 State 动画另行验证。

### 渲染线程与动画

`088_host` 的异步 Canvas 三次均在主线程读取，动画 Shape.path 在 136 次读取中有 30 次发生在后台线程。旧实现在识别图属性前就跳过了这些读取。现由读取线程取得当前图属性的弱引用，统一在锁内去重。仅主线程清理过期弱引用和投递失效。设备汇总中 worker 表示后台读取总数，graph 表示其中找到图属性的次数，registered 包括新增订阅和命中已有订阅。后台读取没有图属性时不会触发整窗重建。

修复后，`095_render` 的 125 次路径计算都在主线程。`096_lifecycle` 在应用进程中观察到 136 次路径计算，30 次来自后台。对应窗口的后台读取、取得属性和完成登记计数均为 30，路径取到新值 4。异步 Canvas 的 3 次读取都在主线程，取到新值 7。该测试覆盖真实后台登记，没有独立验证只通过一次后台读取形成的静态图依赖。启动与后台日志采样发生在绘制测试前，测试统计取自绘制期间的计数差。

`088_host` 和 `096_lifecycle` 的独立动画对照中，普通 State 驱动的 Shape 记录到 133 次插值。仅在 `withAnimation` 内写入 Observable 时，AnimatableModifier 收到起点和终点，没有中间值。

### 本轮投递与刷新

`095_render` 中，屏蔽刷新宿主期间 direct=0，恢复后 pump=1，两个读者都更新为 8，再次外部写入后都读到 9。整窗重建测试在 673 ms 与 3,117 ms 各触发一次。`092_worker` 的模式 0 仍出现过期值，模式 1 的检查通过，pump=10、direct=0、无过期值。20 秒流式测试刷新 553 次、读到 2,400/2,400 字节、最大贴底偏差 0，未整窗重建。该次请求另有两个测试等待布局超时，之后在 `095_render`、`096_lifecycle` 均已通过。

## 早期应用内回归

`040_obs` 在 16.4 模拟器中通过。运行时未登录。75 项检查由 LazyState 20 项、首次图外写入后双读者 6 项、常规读点 36 项、导航 6 项和 sheet 7 项组成。以下规则来自首次读取时的实际图属性，后续读取可能发生在其他规则内。

| 读取位置 | 首次所属规则 | 结果 |
|---|---|---|
| ForEach、LazyVStack、List 的行闭包 | DynamicContainerInfo、RootGeometry、ListCoordinator | 两轮分别读到 1、2 |
| GeometryReader、修饰器、按钮标签 | GeometryReader.Child、DynamicBody、StaticBody | 两轮分别读到 1、2 |
| TimelineView、同步 Canvas、UIViewRepresentable.updateUIView | TimelineView.UpdateFilter、CanvasDisplayList、PlatformViewChild | 两轮分别读到 1、2 |
| task、onChange | 无图属性 | 单独改模型不触发，改变触发值后读到 1 |
| 导航目标、sheet 内容 | DynamicBody、HostPreferencesTransform<SheetPreference.Key> | 导航读到 0、4、5。sheet 实际展示，读到 0、3、4。两者各自的 UILabel 均已挂载，实际文字与三次读值一致 |

负对照模式 0 只让属性失效，逐步检查记录了 41 个过期读值。第一次写入时 StaticBody 已读到 x1，四个动态视图仍为 x0。默认模式 1 各阶段均无过期值，9 次 pump、1 次直接处理。窗口关闭后检查了 4 组间接属性，无孤立对象，ROOT 读取 0 次。后台写入、禁用 pump、body 内写入各自取得 x6、x7、x8，最终局部状态保留 s2、s7。20 秒流式测试 2,400/2,400 字节、397 次读值变更、1,276 次动画插值、内容高度增加 1,059 pt，最大和最终贴底偏差均为 0，整窗重建与 ROOT 读取均为 0。

首次写入时 owner 为 0，两个子视图分别经 getter 和投影 Binding 接收 41、42、43，没有整窗读取。在真实 body 中用测试上下文重复登记 128 次，确认只有 1 条订阅，发送释放通知后剩 0 条。两个仿照 DynamicBody、CanvasDisplayList 命名的非 SwiftUI 类型均被拒绝，偏移返回 -1。

`038_device` 设备库构建通过，未导出 `_cc_selftest_lazy*` 或 `_cc_selftest_obs*`。`cc_obs_selftest` 保留兼容入口，设备端为空实现。该次验证未覆盖设备运行、登录态和异步 Canvas。早期版本无 pump 时的主队列直接处理未取得 SwiftUI 私有更新锁，本轮默认已禁用该路径。

## 实现

1. 默认启用 `dyn_mode=1`，`CC_OBS_DYN=0` 可回退到单纯失效。重定向限于反射确认的 SwiftUI 规则和 AttributeGraph 输入字段。DynamicBody 使用偏移 0 的 `_container`，TimelineView.UpdateFilter、CanvasDisplayList、PlatformViewChild 分别使用偏移 0、4、0 的 `_view`，同时检查输入泛型。sheet 仅允许偏移 0 的 `_transform`，类型须为 `AttributeGraph.Attribute<(inout SwiftUI.SheetPreference.Key.Value) -> ()>`。未知布局回退到普通失效。每秒最多在刷新队列中清扫一次失效弱引用。间接属性创建于拥有视图的 subgraph 中，模拟器通过弱引用检查这两个属性是否在拥有者失效后一并消失。
2. 写入线程仅在锁内摘取订阅。主队列请求 SwiftUI 的 onChange 回调，在回调内处理失效。首次投递会在前台窗口安装一个透明且不可交互的独立宿主。默认路径没有回调时保留批次，150 ms 后重新请求，连续重试后间隔改为 750 ms。同一图属性读后写回时保留自身的订阅，只通知其他读者。每批使用独立序号，旧超时不能抢走较新批次。订阅种类与完整弱属性分开存储，一批内多项依赖指向同一视图时仅切换一次间接引用。registrar 销毁时清除对应订阅，跨线程访问次数使用原子计数。
3. 普通属性失效、自定义 DynamicBody 重定向分别计数。无可归属属性的图内读取按 registrar 和 key path 限流，3 秒内第 3 次触发时冷却 3 秒，期间保留订阅。全局单一计时器按最晚截止时间合并刷新所有已接入的窗口，计时器不保存注册对象。一次性 task 和 onChange 操作没有视图属性时不应订阅。
4. `CCLazyState<Value>` 保留可由应用内联构造的两个原始字段 `storage: Storage`、`location: AnyObject?`，不改枚举和访问器签名。位置字段注册成 SwiftUI 的 `State<Void>`。只有在其大小及对齐与单个可选对象引用相同且能取到字段偏移时才注册。首次取值时将缓存关联到系统分配的状态位置，移除视图时随位置释放。每个读者以缓存对象身份登记自身弱图属性，同一读者重复读取仅登记一次。由已存在的队列处理写入，缓存对象析构时清除订阅。图外读取无需重建窗口。手动 update 不向位置字段插入其他对象。编译开关 `-D CC_LEGACY_LAZY` 保留原栈地址版本，仅供回归定位。
5. 根视图更新通过 `ModifiedContent<AnyView, …>` 的泛型属性保留系统修饰符，拒绝未知结构。已有的内容类型名称匹配条件仍需实机验证。模拟器状态诊断仅输出选定的类型名和状态名。UIKit 资源的非可失败构造器先查询同一静态目录，缺失时返回透明色或空图，正常路径沿用系统的具名构造器。后者依赖连续两次查询返回一致。

## 复验方法和判断标准

`040_obs` 运行参数为 `CC_SELFTEST=lazy,lazyread,obs,obsnav,obssheet CC_OBSTEST=01s CC_OBS_AFTER=52 CC_QUICK=1`，wait 132、dump_at 120、taps none。先依次运行五个测试窗口，再运行负对照、默认模式和流式测试。

- `CC_OBSTEST=01` 依次运行两组，`0` 是负对照，`1` 需要所有动态读者拿到最新值。检查 `obstest.txt` 中 `background` 的 x6、`offscreen` 的 x7、`body` 的 x8，以及 `state` 保持 s2、`leaf` 保持 v2 和 s7。offscreen 通过让 pump 报告不可用来模拟无宿主路径，不会隐藏或改动前台应用窗口。本轮默认配置要求 pump 大于零、direct 为零、至少 4 个销毁记录、无存活的孤立间接属性，逐步检查不得有过期值。
- `CC_SELFTEST=lazy,lazyread,obs,obsnav,obssheet` 在不同的低层级测试窗口分别运行。查看 `selftest_obs.txt` 的每个读点首次读取所属规则、初始值和两轮写入后读值。task 和 onChange 仅在触发值改变时读取最新状态。查看 `selftest_obsnav.txt` 和 `selftest_obssheet.txt` 的呈现结果、两次写入及对应 UILabel 的实际文字。查看 `selftest_lazy.txt` 的布局、同类型字段、两个实例、父视图刷新、移除和重插入结果。查看 `selftest_lazyread.txt` 中两个子视图能否在首次图外写入后同步得到 41、42、43。若同时设置 `CC_OBSTEST=1s`，加上 `CC_OBS_AFTER=49` 并设置 wait 105，避免与冷启动时 UIKit 的第一次转场重叠。
- `CC_OBSTEST=1s` 在常规测试后运行 20 秒流式测试，建议 wait 60。后台串行队列按 30 Hz 产生 600 份文本。最后一帧必须与完整文本一致，存在实际动画插值、内容高度增长、无整窗重建、滚动位置贴底。记录 200 ms 采样到的最大偏差，允许布局和滚动修正之间一行的偏差，最终偏差须小于 3 pt。每次写入都渲染不属于要求，允许按帧合并。

## 前期证据和失败记录

- 交接记录 `obstest_result_run51546258204.txt` 证明旧实验中直接失效可刷新 StaticBody，动态视图需要间接容器。它未验证本轮刷新队列。
- `000_build` 是交接树的设备库构建。 `005_simcompile` 已导出 9 个 LazyState 目标符号和 `_cc_selftest_obs`、`_cc_selftest_lazy`。该次只编译，未启动应用。
- `007_compile` 的流式测试因 `defaultScrollAnchor` 同时匹配 SDK 和兼容层而失败。将调用移到按 iOS 16 解析的独立扩展后，`009_inventory` 模拟器构建通过。
- `011_welcome` 与 `012_obs` 的模拟器进程均在自测前中止。两者的调用栈都是 `swift::RefCounts::incrementSlow`、`ChatGPT+0x3cfd398`、`SwiftUI+0x5691a4`。两者均出现了四条 unmasked update 日志，尚没有 force body 记录。这些版本用了 `State<Storage>` 作为完整存储。没有证据可单独归因到此更改。
- `016_explore` 同样在启动时中止，但已记录一次根替换。 `018_legacy` 用旧双字段存储后到达登录界面，未出现相同崩溃。 `019_device` 证明对应设备库编译通过，未验证设备运行。
- `018_legacy` 的 `obstest.txt` 中 600 次后台追加产生 2,400 字节，视图末次读取 2,400 字节，483 次不同读值、1,254 次动画插值，内容高度增加 1,059 pt，采样最大与最终贴底偏差均为 0，整窗重建与 ROOT 读取均为 0。基础测试的后台写入、无 pump、body 内写入均取得期望值，6 组间接属性无孤立记录。但第 3 至 7 步的中间值过期，与同一进程中 sheet 展示的时间重叠，连普通 State 写入也未及时显示。该次不能算整体通过。
- `018_legacy` 的 `selftest_obs.txt` 显示 31 项通过、8 项失败。首次读取中 ForEach 对应 DynamicContainerInfo，LazyVStack 对应 RootGeometry，几何对应 GeometryReader.Child，修饰器对应 DynamicBody，按钮对应 StaticBody，List 对应 ListCoordinator。它们均在两轮变更后取得新值。task、onChange 无规则，只有改变触发条件才读到新值。导航目标对应 DynamicBody 并能刷新。TimelineView、CanvasDisplayList、PlatformViewChild 均未刷新，每项失败两次。sheet 初次内容未执行，两项失败。
- `022_obsfixture` 在独立壳中验证了双字段位置方案的 14 个检查，包括实际 `State<Void>` 的大小为 8，位置偏移为 0，4 个值类型与旧版大小、步长、对齐和位置字段偏移一致。删除行后原对象释放，重插生成新对象，另一行状态保留。流测试 479 次不同读值，2,400 字节完整到达，最大及最终偏差与重建数均为 0。但最早启动的 obs 主要计时器在图更新前到期，包含首次 task 未运行，14 项通过、25 项失败。基础模式第 3 步过期。该次不能作为刷新整体通过的证据。
- `023_route` 用双字段位置方案在应用内启动，完成登录页往返。第 1,500 次检测时记录了 26 次间接引用切换、2 个已回收记录和 0 次 ROOT 读取。该次工作流另有 safety、runtime、glyph 检查失败。
- `025_readers` 的独立壳 LazyState 20 项全部通过，包括 8 种值布局、未挂载状态、Optional 闭包持久性、移除释放和重插入。基础模式通过，9 次 pump、1 次直接处理、4 组间接属性销毁、0 个孤立对象、0 次 ROOT 读取，各阶段均无过期值。流式测试 2,400 字节、526 次读值变更、1,292 次动画插值、内容高度增加 1,059 pt，采样和最终偏差均为 0，整窗重建与 ROOT 读取均为 0。
- 同次 `selftest_obs.txt` 17 项通过、20 项失败。日志显示两轮写入和断言均早于第一次 force body，该次定位了三个新增字段类型及偏移，读值在后续 031 中复测。导航目标能够刷新。sheet 实际显示，初读属于 `HostPreferencesTransform<SheetPreference.Key>`，但变更后未取到新值，2 项通过、1 项失败。后续将导航和 sheet 分到独立窗口，每次执行后才安排下一个步骤，保留 7.7 秒总超时，防止主线程阻塞后定时器连续到期。当时仅在模拟器中探测 sheet 输入布局。
- `031_obscases` 的 LazyState 20 项、常规读点 35 项、导航 3 项和 sheet 4 项均通过。该次依赖闭包实际读值，尚未检查保留在导航或 sheet 中的标签内容。基础模式无过期值或孤立属性，流式测试 2,400 字节、449 次读值变更、1,266 次动画插值，最大贴底偏差和重建数均为 0。
- `032_compile` 的模拟器构建加入标签挂载和内容检查，以及首次图外写入的 `lazyread`。`033_launch` 在应用内、`034_daily` 在独立壳中都复现了首次访问来自图外的例外。首次写入时 owner 为 0，两个子视图首次读到 41。写入 42 和 43 后均停留在 41，两次均为 3 项通过、2 项失败。移除只记住首个 owner 的逻辑后在 `037` 通过。
- `037_readers` 73 项通过。间接属性检查 5 组，均随所在视图销毁。流式测试 2,400 字节、515 次读值变更、1,270 次动画插值，最大及最终贴底偏差均为 0，整窗重建与 ROOT 读取均为 0。`040_obs` 在同一批用例中增加了订阅去重与清理、拒绝非 SwiftUI 同名类型两项检查，并在同一进程下重跑负对照。

## 独立驱动的时序复核

068_combined 在同一个应用进程内完成了 250 项检查，包括 75 个状态读点与生命周期检查。该轮未开启单独的 CC_OBSTEST。两类结果要分别看。

070_hostgate 在独立宿主中通过 41 项组件检查和 Objective-C 盘点。基础模式 1 的初读为 x0，后续 11 次取样全部停在初值，普通 State 也没有更新。完成时 pump、direct、checked 全部为 0，首次 force body 记录出现在模式结束之后。之后的 20 秒流式测试读到 2,400/2,400 字节，渲染读值变化 561 次、动画插值 1,291 次、最大贴底偏差和重建均为 0。报告脚本因基础模式失败拒绝该轮。原日志缺少各次读写的独立时钟，不能确定主线程在哪个调用等待。

此前程序在建窗后一次排完全部步骤，按开始时刻计算每次写入、取样、关闭窗口和下一组的时间。若主队列长时间忙碌，所有过期回调都可能排在第一次刷新前。新驱动在每次写入步骤返回后 400 ms 只取一次样，随后等待 100 ms 再做下一步。最后一次取样后 200 ms 撤下窗口，同时恢复原模式，800 ms 后检查释放和刷新计数，再间隔 450 ms 启动下一组。各个读点的期望值保持不变，没有按结果重试。该轮负对照还要求触发两条投递路径且静态视图值全部正确。本轮默认取消直接投递，判据见上文。每轮记录 samples_ms 和 total_ms，工作流仍有固定总时限。模式报告中同时出现失败和成功时保留失败。这个调整限于模拟器验证代码。

071_ordered 和 072_modes 在编译时被 MainActor 隔离检查拦下，流式测试改回显式主队列调用。074_hostmain 与 070 使用相同参数，41/41 项组件检查通过，969 项清单与 31 个类核对完成，没有新增缺口或可见编码错误。基础模式首个样本在 4,466 ms，原定为 1,050 ms。11 次后续间隔为 504 至 529 ms，最后取样时间 10,147 ms，结束时间 11,189 ms。9 次泵送、1 次直接投递，4 组随视图销毁，无孤立属性和过期读值。20 秒流式更新为 2,400/2,400 字节、574 次读值变化、1,291 次动画插值、内容增长 1,059 pt，最大与最终贴底偏差及重建数均为 0。首次取样的延迟表明独立宿主可能错过按预定时刻排队的多个操作，仍不能定位 070 的耗时调用。

075_appmain 在模拟器实际应用进程使用 `CC_OBSTEST=01s CC_OBS_AFTER=18 CC_GLYPH=1 CC_GLYPH_FULL=1 CC_GLYPH_AT=8 CC_QUICK=1 CC_SAFETY_TEST=1`，wait 为 96、dump_at 为 87、taps 为 none。模式 0 的静态视图按期刷新，动态读者出现过期值。模式 1 在 7,797 ms 内完成取样与清理，后台、无泵和 body 三步分别读到 6、7、8，状态保持 s2，叶节点为 v2 和 s7，4 组间接属性均释放。两组均有 9 次泵送与 1 次直接投递。默认模式没有过期读值。20 秒流式更新读到 2,400/2,400 字节、506 次读值变化、1,273 次动画插值，增长 1,059 pt，最大与最终贴底偏差均为 0，整窗重建和无归属读点均为 0。同轮安全检查 24/24，图标全目录通过。
