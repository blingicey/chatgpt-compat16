# Claude c3 的 URL 组件核对

MAIN 的六个改绑只涉及带 `percentEncoded:` 的方法。普通属性、scheme、port 和 URL 构造方法的导入不变。c2 对调用点的计数不完整。复核 3 追踪折叠分支后，静态 BL 调用下限为 host 36、path 49、user 9、password 7、query 6、fragment 13，未统计独立尾跳。这是调用指令计数，不能据此推断运行频次。

## 上次的完整输入为何不能作对照

cj006_gap162（52016204904）、cj007_hosts164（52016666935）、cj008_hosts162（52018168114）的 `sim-result/compile.txt` 第 154 行都报告 `unknown attribute 'swift_self' ignored`。旧 `T_ClaudeGapC.c` 的函数指针虽有 `swiftcall`，却给第二个参数用了被忽略的 `swift_self`。Clang 的参数标记是 `swift_context`。在 arm64 上，旧声明将该指针作为普通第二个参数传入 x1，不能按 Swift 约定把 self 放进 x20。改传地址还是直接引用，都没有修复这个寄存器错误。MAIN +0xf7fa8 和 +0x85f18 使用间接 self。

旧宿主六项完整输入也都收到 SIGSEGV 或 SIGBUS。子进程没有保存故障指令，无法进一步归因到 Foundation 内部某一步。不能把这些信号计作缺失组件导致的原生陷阱。

## 重现

在 `sim.yml` 中设 `app=claude`、`taps=none`、`extra=CC_TEST_HOST=1 CC_OS_GROUPS=url`，每个系统使用独立 tag。该组只启动模拟器和命令行探针，不启动应用。样本全部是固定的本地解析输入。

- `tools/claude_url_probe.swift` 使用 Swift 编译器直接生成六种 Foundation 调用。脚本检查动态库依赖和六个未定义导入，原生进程还检查看不到兼容库的测试入口。每次原生取值都使用独立的 `simctl spawn`，不从已加载兼容层的宿主 fork。
- 对照进程单独加载本次模拟器构建的 libGPTCompat16，经只在模拟器导出的 C 入口 `cc16_url_part` 调用同一组兼容方法。设备库校验拒绝这个测试符号。
- 样本 0 为六个组件齐全的阳性对照，1 为不透明 URI，2 只有主机，3 为 IDNA 的 ASCII 形式，4 为带区域标识的 IPv6，5 和 6 为 ASCII、UTF-8 的转义主机，7 至 9 为带基址的相对路径、替换主机、仅查询，10 和 11 为无主机和含 localhost 的文件地址。
- 每个样本各测 6 个组件和两种编码模式。两侧按 UTF-8 字节映射到相同的固定值索引，只输出索引、nil 或空串。未列出的值作失败。原生侧只在成功构造 URL、输出就绪标记后收到 133（SIGTRAP）时允许检查降级值。此时可选项须为 nil，路径须为空串。首次完整样本的任何缺失或陷阱、启动或解析失败、超时以及其他信号均作失败。
- 证据位于 `sim-result/url/` 的 `url_imports.txt`、`url_pairs.tsv`、`url_summary.txt`。逐行表中 match 为正常返回完全一致，fallback 为原生中断、兼容层符合预设缺失值。后者不能计为正常返回相同。

实现沿用 c2 对 Encore-Lite af53e2a 的改编，来源见 `shim/URLParts16.swift` 文件头和 THIRD_PARTY_NOTICES.md。这里的独立对照只检查固定样本，不证明任意地址或其他设备系统的结果。

## 第一次成对测量和修正

两次都在 ba08c43 上失败，各有一个差异。两份 `url_imports.txt` 均列出 Foundation 的六个导入。完整输入的 12 个调用都正常返回，且两侧结果一致。

| 请求 | 系统 | 总数 | 正常返回且一致 | 原生 SIGTRAP、兼容降级符合预期 | 差异 |
|---|---|---:|---:|---:|---:|
| ck002_url162 · 52036980626 | 16.2 | 144 | 61 | 82 | 1 |
| ck003_url164 · 52036998488 | 16.4 | 144 | 139 | 4 | 1 |

- 16.2 原生中断分布为 user 18、password 18、host 4、path 4、query 18、fragment 20。16.4 仅 path 4 次，来自不透明 URI 和带基址但仅有查询的相对地址，各两种编码。由于两版共用一个包，六个入口在支持下限 16.2 都有实际缺项中断，保留六处改绑。此证据不能证明应用一定会在正常操作中传入这些缺项。
- 本轮六种取值都将 `self` 交给 CoreFoundation，不先把 URL 转成绝对地址。两版样本 7 都从基址继承 user、password 和 host，但 path 仍为相对路径，两个模式分别保留、解码路径中的空格转义。样本 8 改用新主机，不继承原来的用户信息。仅含查询的样本 9 继承主机，但原生 path 中断。不能统一取绝对地址的路径。
- 两版唯一差异都是样本 5 的 `host(percentEncoded: true)`。原生返回 v14，保留首字母的 `%65` 转义写法，兼容层先解码再编码，得到 v15。非编码模式两侧均为 v15。样本 3、4、6、10、11 在两版均无差异。
- 修正从 512c7f6 开始。主机名沿用原 URL 上的 CF 取值，编码模式另取 URLComponents 的主机范围，去掉 IPv6 外括号并核对解码后与 CF 名称相符，再保留原转义。不能取得有效范围时才重新编码。宿主 `claudegap` 中同步加入 IDNA、IPv6 区域、ASCII 转义、带基址的相对路径四例，两种模式合计由 20 组固定期望扩至 28 组。
