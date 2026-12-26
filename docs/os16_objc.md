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
