# Observation 桥接验证

目标是在 iOS 16 的 SwiftUI 中把每次 Observable 变更投递给读取该属性的视图，并保留该视图的局部状态。模拟器结果不能证明 16.6.1 真机的私有 AttributeGraph 接口与 16.4 一致。

## 实现

1. 默认启用 `dyn_mode=1`，`CC_OBS_DYN=0` 可回退到单纯失效。仅对反射确认的 DynamicBody、偏移为 0 且类型为 Attribute 的 `_container` 做间接引用重定向。找不到字段时回退到普通失效。每秒最多在刷新队列中清扫一次失效弱引用。间接属性创建于拥有视图的 subgraph 中，模拟器通过弱引用检查这两个属性是否在拥有者失效后一并消失。
2. 写入线程仅在锁内摘取订阅。主队列请求 SwiftUI 的 onChange 回调，在回调内处理失效。无宿主或回调超时 150 ms 时由主队列接管。每批使用独立序号，旧超时不能抢走较新批次。订阅种类与完整弱属性分开存储，一批内多项依赖指向同一视图时仅切换一次间接引用。registrar 销毁时清除对应订阅，跨线程访问次数使用原子计数。
3. 普通属性失效、自定义 DynamicBody 重定向分别计数。无可归属属性的图内读取按 registrar 和 key path 限流，3 秒内第 3 次触发时冷却 3 秒，期间保留订阅，后续写入可重新触发。一次性 task 和 onChange 操作没有视图属性时不应订阅。
4. `CCLazyState<Value>` 保留可由应用内联构造的两个原始字段 `storage: Storage`、`location: AnyObject?`，不改枚举和访问器签名。候选实现将位置字段注册成 SwiftUI 的 `State<Void>`。只有在其大小及对齐与单个可选对象引用相同且能取到字段偏移时才注册。首次取值时将缓存关联到系统分配的状态位置，移除视图时随位置释放。写入仍走弱属性失效队列。手动 update 不向位置字段插入其他对象。编译开关 `-D CC_LEGACY_LAZY` 保留原栈地址版本，仅供回归定位。
5. 根视图更新通过 `ModifiedContent<AnyView, …>` 的泛型属性保留系统修饰符，拒绝未知结构。已有的内容类型名称匹配条件仍需实机验证。模拟器状态诊断仅输出选定的类型名和状态名。UIKit 资源的非可失败构造器先查询同一静态目录，缺失时返回透明色或空图，正常路径沿用系统的具名构造器。后者依赖连续两次查询返回一致。

## 复验方法和判断标准

- `CC_OBSTEST=01` 依次运行两组，`0` 是负对照，`1` 需要所有动态读者拿到最新值。检查 `obstest.txt` 中 `background` 的 x6、`offscreen` 的 x7、`body` 的 x8，以及 `state` 保持 s2、`leaf` 保持 v2 和 s7。offscreen 通过让 pump 报告不可用来模拟无宿主路径，不会隐藏或改动前台应用窗口。检查 pump 和 direct 均大于零、至少 4 个销毁记录、无存活的孤立间接属性，逐步检查不得有过期值。
- `CC_SELFTEST=obs,lazy` 在不同的低层级测试窗口分别运行。查看 `selftest_obs.txt` 的每个读点所属规则、初始值和两轮写入后读值。task 和 onChange 仅在触发值改变时读取最新状态。sheet 和导航目标在展示后单独写入。查看 `selftest_lazy.txt` 的布局、同类型字段、两个实例、父视图刷新、移除和重插入结果。
- `CC_OBSTEST=1s` 在常规测试后运行 20 秒流式测试，建议 wait 60。后台串行队列按 30 Hz 产生 600 份文本。最后一帧必须与完整文本一致，存在实际动画插值、内容高度增长、无整窗重建、滚动位置贴底。记录 200 ms 采样到的最大偏差，允许布局和滚动修正之间一行的偏差，最终偏差须小于 3 pt。每次写入都渲染不属于要求，允许按帧合并。

## 证据

- 交接记录 `obstest_result_run51546258204.txt` 证明旧实验中直接失效可刷新 StaticBody，动态视图需要间接容器。它未验证本轮刷新队列。
- `000_build` 是交接树的设备库构建。 `005_simcompile` 已导出 9 个 LazyState 目标符号和 `_cc_selftest_obs`、`_cc_selftest_lazy`。该次只编译，未启动应用。
- `007_compile` 的流式测试因 `defaultScrollAnchor` 同时匹配 SDK 和兼容层而失败。将调用移到按 iOS 16 解析的独立扩展后，`009_inventory` 模拟器构建通过。
- `011_welcome` 与 `012_obs` 的模拟器进程均在自测前中止。两者的调用栈都是 `swift::RefCounts::incrementSlow`、`ChatGPT+0x3cfd398`、`SwiftUI+0x5691a4`。两者均出现了四条 unmasked update 日志，尚没有 force body 记录。这些版本用了 `State<Storage>` 作为完整存储。没有证据可单独归因到此更改。
- `018_legacy` 用旧双字段存储复核启动。 `019_device` 证明对应设备库编译通过，未验证设备运行。位置字段候选实现和独立模拟器自测待验证。
