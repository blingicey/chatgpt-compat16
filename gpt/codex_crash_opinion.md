# s11 Codex 首页崩溃独立复核

依据为 `3ab0270` 源码、给定的 SDK 内联表达式和设备日志中 00:17:18 开始的最后一次启动。未检查应用机器码、实际绑定地址或其他 SDK。以下是验证优先级，尚不能确定根因。

**首查 `CCListSectionSpacingTraitKey.Value` 与 `CCListSectionSpacing` 共同决定的布局，定位紧随 trait 的环境修饰器中那个强引用。** 若只能做一次测量，比较应用构造时写入可写键路径的位置与 iOS 16 销毁时读取它的位置。两者相同且首次读到的就是有效键路径时，应优先跟踪后续复制、覆盖和释放。

## 现场能说明什么

- `x19` 指向 `_EnvironmentKeyWritingModifier<Optional<GPTCompat16.CCListSectionSpacing>>`，size 18、stride 24、flags 0x10007。`shim/Misc17.swift:400–427` 的 spacing 只存一个 `CGFloat?`。按 arm64 布局推算，内层 8+1 字节，再包一层 Optional 为 10 字节，前置键路径引用 8 字节合计 18。这个大小与现场吻合。间距值没有可释放的对象，若当前帧确在析构这个修饰器，首要嫌疑是键路径槽。
- `x0=x20=0x14c614008`，起始两字与后面的代码地址不像正常键路径对象。该寄存器记录在释放路径深处，须确认传入 release 的原始值。元数据名称只标识类型，不能单凭 x19 判断字段偏移。帧 2–4 的值大小为 1840、1841、1857，类型名被截断。不能把其中任意一个直接当成最后添加了 18 字节环境修饰器的值，也不能把 stride 当成嵌套字段占用的 size。

## 候选与可证伪检查

1. **trait 的关联值与环境值之间的偏移**。`CCListSectionSpacingTraitKey.defaultValue` 推导出 `Value == CCListSectionSpacing?`，与环境值同型。CGF 对 trait 只列出 `ListSectionSpacingTraitKeyVMn`，没有单独的关联值布局断言。应用内联了两次包装。若构造端对 trait 采用不同可选层数、枚举表示或旧的专门化偏移，销毁就可能在相邻槽读引用。先核对 trait 的实际 `Value` 和 VWT，再对相同嵌套类型逐层比较字段偏移、size、alignment、extra inhabitants 和 Optional tag，追踪键路径写入及 destroy 加载的基址与偏移。用不加间距、只加 trait、只写环境、两者组合做对照，覆盖 nil、default、compact、custom 和前置不同尾填充。9 与 10 若都向上对齐到 16，单凭相差一字节不能解释偏移。若所有偏移都来自同一份动态元数据，单靠内联也不能证明错位。此处没有 Section 那样明确的元组位转换证据。
2. **`EnvironmentValues.listSectionSpacing` 键路径的属性描述符与访问器**。`data/genuine_CGF.tsv:7,931–932` 和 `data/report_CGF.txt:500–502` 将 `…VSgvpMV` 列为 D，`…VSgvg/vs` 为 F。`tools/aliases.py` 通过 AUTO 替换类型名并忽略扩展模块名，成功配对只证明规范化名称匹配。`tools/patch_bin.py` 会将 D 弱绑定。属性描述符本身不是要释放的键路径对象。核对三个导入实际落点与生成的别名、属性描述符组件及间接访问约定。用跨模块构造的原始键路径与兼容库内键路径分别读写同一 EnvironmentValues，反复复制、销毁并验证值。仅原始路径生成时就异常、偏移正确且纠正描述符后恢复，才支持此项。若两条路径都有效，先找首次变坏的复制步骤。
3. **系统 SPI 与替身混用**。`HANDOFF.md` 的 s6 已记录 iOS 16 存在同名 SPI。`data/genuine_CGF.tsv:968,1151,1743–1746` 已覆盖 custom、trait Mn、spacing Ma/Mn、default/compact，`x19` 也解析到了 CC 类型，故排在后面。逐一比对各构造分支、trait 关联类型、键路径叶类型的元数据指针和 VWT，检查系统引用与别名自绑定。只有同一路径确有两种元数据且混用导致写读不一致才支持它。
4. **更内层的 List 内容或相邻修饰器**。日志中的 `_GeometryActionModifier<CGFloat>` 与 `shim/SwiftUIView.swift` 双参数回调所返回的 `GeometryReader` 背景不同。没有证据将它、`ListRowInsetsTraitKey` 或 `ListSeparatorConfiguration` 直接归给替身。`CCSection` 已有四字段布局检查，截断栈也未明确显示它。若前三项排除，逐层展开父类型和字段偏移，用同样的 Optional 行、insets、separator、geometry 和 Section 逐项简化，比较构造、复制、图失效前的首个差异。若键路径一直在正确偏移而对象已失效，转查所有权或越界写。

仅用兼容库自身编译的视图能验证其内部一致性。证明跨 SDK 错位需要独立的调用端布局证据。现阶段不建议按 24 字节补齐字段、清空属性描述符或跳过释放。
