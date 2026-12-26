# iOS 16 小版本的 ObjC 与 SwiftUI 对照

在装好指定运行时的 macOS 运行器上，从仓库根目录执行。每个版本单独生成一份系统清单，只保留压缩文本。探针通过 `simctl spawn` 独立运行，不加载应用和兼容层。

```bash
bash tools/os16_objc.sh com.apple.CoreSimulator.SimRuntime.iOS-16-4 out/16.4
bash tools/os16_objc.sh com.apple.CoreSimulator.SimRuntime.iOS-16-2 out/16.2
python3 tools/os16_objc.py out/16.4/objc.tsv.gz out/16.2/objc.tsv.gz "$DEVICE_LIB_DIR" \
    --logs "$HOST_164/stderr.txt" "$HOST_162/stderr.txt"
python3 -m unittest gpt.test_os16_objc
```

`DEVICE_LIB_DIR` 包含本次构建的三个设备版 dylib。各应用共用这三个库。可省略 `--logs`，有独立宿主同组测试结果时再加上。对照顺序始终为 16.4、待测版本。

- `class` 和 `protocol` 是设备库引用且只在基线中查到的名字。`unseen-both` 表示两次探针都没看到，可能是框架未加载。系统类枚举沿用 `ObjCInventory.m` 对 Swift 类型的过滤。实际加载绑定另由导出表核对。
- `selector-candidate` 表示整个已加载的 ObjC 方法列表中都未查到同名方法。`method-candidate` 表示按类、实例或类方法、选择器和父类链比较后方法缺少或编码不同。筛选条件包括设备库的 `__objc_selrefs`、源码中的动态查找、替补注册的名字和可能的接收类。类和选择器分别引用不证明存在对应调用，须复核接收者、可用性分支、转发和已有替补。编码变化也未必改变 ABI。
- `private` 单列 `Private16.m` 中两个 UIScrollView 方法的原生类型编码。缺少时已有空实现。`ObjC17.m` 的注册先检查现存方法。它查找的 `_cc_obs_in_link` 属于自带 Observation，不要求系统提供。
- `dlsym` 只列至少一侧查找失败的符号，1 表示可查到。涵盖 AttributeGraph、SwiftUI 调试和 ButtonBorderShape 钩子以及 Swift 反射入口。调试用的 `_UIHostingView` 方法查找失败时跳过导出。符号存在不证明签名或内存布局。
- `layout` 直接检查 `Scroll.swift` 依赖的 ForEach 标识和四类栈的 `root`、`content` 与固定节头。独立宿主日志另列 `ObsDyn.swift` 实际观察到的 Attribute 字段及选用偏移。DynamicBody 只接受偏移 0 的 `_container`。选择 -1 表示未使用间接输入。日志只覆盖已执行且输出的规则，不能证明未执行的私有路径安全。

## 2026-12-26 小版本复核

系统清单取自 `os004_scan`（51923721241，`d4ce23b`）。四个版本均有完整的 `DONE` 记录。16.3（20D47）下载返回 `iOS 20D47 is not available for download.`，该矩阵任务失败，整次工作流也标记失败。没有 16.3 运行时结论。

设备库取自 `os005_build`（51925282187，`b9f915d`）。三库共引用 65 个 ObjC 类、8 个协议和 530 个不同的静态选择器。补充源码中的动态名称和注册候选后共 704 个选择器。以 16.4 作为基线，四版共有 122 个可比接收类，沿父类链查到的 9,727 个「接收类、类或实例方法、选择器」组合及其方法编码完全一致。

| iOS | 构建 | 枚举的类 | 注册的协议 | 命中的候选选择器 | 较 16.4 缺少的候选方法或编码变化 | dlsym 成功 |
|---|---|---:|---:|---:|---:|---:|
| 16.4 | 20E247 | 19,431 | 3,365 | 503 | 基线 | 23/25 |
| 16.2 | 20C52 | 19,300 | 3,357 | 505 | 0 | 23/25 |
| 16.1 | 20B72 | 19,266 | 3,352 | 505 | 0 | 23/25 |
| 16.0 | 20A360 | 19,224 | 3,344 | 505 | 0 | 23/25 |

四版均查到 8 个引用协议和 61 个引用类。其余四个类的导出在四版 `exports.jsonl.gz` 中均可核实，分别为 CoreSpotlight 的 `CSSearchableItemAttributeSet`、HealthKit 的 `HKObjectType`、WebKit 的 `WKWebsiteDataStore` 和 libswiftCore 的 `_TtCs12_SwiftObject`。没有核对这四个类的完整方法列表。四版均有 418 个静态选择器在已加载系统类上匹配。三个较早版本额外查到的两个候选是 `DOCUserInterfaceState` 的 `selectedTab` 与 `setSelectedTab:`，不能据此断定 UITabBarController 实现了这两个方法。

两个私有 UIScrollView 方法均由系统提供。`_setAutomaticContentOffsetAdjustmentEnabled:` 的编码为 `v20@0:8B16`，`_updateScrollAnimationForChangedTargetOffset:` 为 `v32@0:8{CGPoint=dd}16`。四版都可通过 `keyPath` 获取 ForEach 的标识。VStack、HStack、LazyVStack、LazyHStack 都找到 `root` 与 `content`。探针只给两个懒加载栈设置固定节头，两者也都读到了该设置。

四版的 dlsym 结果逐项相同。`_UIHostingView._viewDebugData` 和 `_ViewDebug.serializedData` 的名字可解析。未查到的 `AGGraphCurrentAttributeWasModified` 只用于输出诊断字段 `wasmod`。另一项是 `$s7SwiftUI17ButtonBorderShapeVAA0E0AAMc`，由 `libGPTCompat16` 导出。另核实 `ObjC17.m` 查找的 `_cc_obs_in_link` 在 `libswiftObservation` 内导出。

16.2 独立宿主 c 组 `os001_c162`（51923352250，`3536a6d`）八项共 60/60。该次 `stderr.txt` 记录 `base=1111 update=11 dynamic=1111111`。DynamicBody 选用 `_container@0`，CanvasDisplayList 选用 `_view@4`，PlatformViewChild 和 TimelineView.UpdateFilter 均选用 `_view@0`。`obs layout dynamic=1 supported=0` 在 `obsdiag` 自测中由 `cc_obs_test_layout_warning` 主动触发，日志计数为 1。这次没有 HostPreferencesTransform 布局记录。现有证据未发现需要额外替补的 16.4 专有 ObjC 调用，不能证明每个动态接收者、私有结构布局或设备行为都相同。

## 最终构建复核

对 `717b78b` 的设备库（51933292647）重新运行上述 16.4 与 16.2 对照，接收类引用 65 个、协议引用 8 个、选择器候选 704 个、dlsym 目标 25 个。没有新增缺失类、协议、选择器或方法编码差异。两侧仍有上述四个未枚举到的类和两个未解析的 dlsym 名字。两个 UIScrollView 方法、五项 ForEach 和栈布局结果均相同。独立宿主 c 组日志（16.4 为 51930168557，16.2 为 51931050453）均输出四种规则，逐项复核后字段名、偏移和选用位置相同。没有从这些日志推断其他未执行的规则。
