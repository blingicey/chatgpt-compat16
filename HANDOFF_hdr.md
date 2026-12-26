# H2 · Claude 1.261223.19 · c1b

基线为 `86cbbc1`。使用 [c1b 打包步骤](gpt/claude_package.md)，设备三库仍取 **ch007_device · 51967760093 · 627e1a1**。未修改 shim、Apple 库或应用资源。原件和 c1 包只读。没有制作实际设备 IPA，也未重签或装机。支持验证下限仍为 iOS 16.2。

| MAIN | ncmds | 32 + sizeofcmds | 距 16,384 字节上限 |
|---|---:|---:|---:|
| 原件 | 143 | 16,256 | 余 128 |
| c1 | 148 | 16,576 | 超 192 |
| c1b | 143 | 16,256 | 余 128 |

原 MAIN 的 SHA-256 为 `D4D1005E6D728CED1BA33488352183722907A897ED2AA55AF9D501449BF51C98`，c1 为 `E389DEB2BEE9A6FABB9C61B1EF1739E7BF7C8C64613249DBE84AE7FFEFF56734`，c1b 为 `98B573341C82569DBF52276C66FE7F3BF977FFA1C4C0EC0DB0DA64D1E483ABF1`。核对了 c1 IPA 与其暂存目录中的全部七个映像。其余六个映像均与 c1b 逐字节一致。

## 方案与证据

采用方案 a。仅在原版 Claude 的 MH_EXECUTE UUID 匹配时，先按 c1 规则完成导入改写和描述符调整，再检查完整的 format 1 chained imports 表，最后分配五个序号。下面的 Swift 库均位于 `/usr/lib/swift/`。S/W 分别统计强、弱导入，位置数来自逐页遍历实际指针链。

| 序号 | 原加载项 | 原 S/W | c1 剩余 S/W | c1b 强加载项 | cmdsize | 新 S/W | 绑定位置 |
|---:|---|---:|---:|---|---:|---:|---:|
| 114 | libswift_Builtin_float.dylib | 0/0 | 0/0 | libswiftCoreGraphics.dylib | 72 | 34/0 | 35 |
| 121 | libswift_math.dylib | 1/0 | 0/0 | libswiftNetwork.dylib | 64 | 94/0 | 102 |
| 122 | libswift_errno.dylib | 4/0 | 0/0 | libswiftPhotosUI.dylib | 64 | 24/0 | 26 |
| 123 | libswift_stdio.dylib | 1/0 | 0/0 | libswiftUIKit.dylib | 64 | 138/0 | 151 |
| 124 | libswift_signal.dylib | 1/0 | 0/0 | @rpath/libGPTCompat16.dylib | 64 | 848/851 | 6,436 |

- 两版系统清单都缺少这五个旧路径。#114 原本是弱加载，末四项经旧规则改为弱加载，七个原强导入已全部交给 libswiftDarwin。保留了两版清单都存在的 ExtensionFoundation，也保留了其余所有框架。五个新目标都有强导入，因此按 c1 使用 LC_LOAD_DYLIB，复制相同的路径、时间戳和版本字段。最后一个槽位多出的 8 字节补零。兼容库仍在最末，五个新增依赖的相对次序不变，CoreGraphics 提前至 #114。
- 既有依赖的序号不平移。没有 LC_DYLD_INFO、LC_DYLD_INFO_ONLY、外部重定位或导出转发。LC_SYMTAB 的旧 n_desc 仍保留原链接时的序号，与 c1 相同，不用它推断运行时绑定。代码检查所有强弱条目，源序号若仍在使用则拒绝输出。针对五个源序号分别注入强弱残留的合成测试均触发拒绝。
- 方案 b 只追加一个 56 字节的 compat 命令会得到 16,312 字节，还需让共用库重新导出四个 overlay 并重建，290 个直接导入的查找路径会改变。方案 c 的 LC_SOURCE_VERSION 和空 LC_DATA_IN_CODE 各 16 字节，即使都删掉还超 160 字节，且没有足够证据允许移除额外的签名或诊断元数据。均未采用。
- 程序上限依据本地审计 `.ci/handoff/encore_gap.md` 与 Encore-Lite af53e2a 的 `tweak/patcher/main.mm:90,253–269`、`docs/TWEAK.md:124–127` 所述机型报告。独立实现，没有引入参考项目源码或它的安装方式。

## 离线比较

以 `os004_scan` 的 16.2 (20C52)、16.4 (20E247) 系统清单、实际三库及各包内映像分别建立 c1 和 c1b 的查找空间。按映像和索引比较全部 17,112 条导入，保留重复项，比较强弱、库路径、符号、重导出后的提供方及可达映像集合。两个系统均无变化。MAIN 的 9 项特殊 -3 查找各自仅有一个最终提供方 libc++abi，16.4 的 libc++ 转发到同一处。表中的空值全为既有弱导入。

| 映像 | 导入数 | 16.2 弱空值 | 16.4 弱空值 |
|---|---:|---:|---:|
| MAIN | 11,882 | 449 | 449 |
| GMAPS | 1,202 | 0 | 0 |
| BRIDGE | 303 | 0 | 0 |
| LINK | 1,175 | 93 | 91 |
| libGPTCompat16 | 2,282 | 37 | 35 |
| libswiftObservation | 174 | 0 | 0 |
| libswiftSynchronization | 94 | 39 | 0 |

逐字节比较 MAIN，允许头部计数、五个槽位、原追加区还原及 1,989 个导入项的最低序号字节变化。73,447 处绑定位置覆盖 11,882 个索引，指针链、符号串及弱标志不变。首节和 LC_MAIN 入口仍在 32,768，`0x7000` 起的参数包数据保留。__LINKEDIT 起点 81,035,264、长度 3,640,048。LC_CODE_SIGNATURE 仍为末条命令，签名区始于 82,557,312，长 2,118,000，结束于文件末尾 84,675,312。签名数据保留，内容改写后原签名失效。此检查只证明布局和字节差异，设备最终签名还需单独核验。

两个系统的 libSystem 补测表通过 relay 取回原 run 51968564619 和 51970022987，分别为 `h2ref162`、`h2ref164`。16.2 原宿主任务整体失败，只使用带 DONE 的完整 209 项 libSystem 表。每版均补证强 265、弱 2 条。用 `os16_floor.py` 按映像去重后共 17,111 项，未解析强绑定、缺失强加载、意外空值均为 0。16.2 仍有 7 个缺失的弱加载，较 c1 减少 5 个。

在 PowerShell 7 中先按打包文档执行到压缩之前。以下复核使用本工作树的只读结果和本地原件。

```powershell
$inv = 'D:\AI\chatgpt\wt_gpto\.ci\results\os004_scan'
$old = 'D:\AI\claudeios\build_c1\Payload\Claude.app'
$p162 = '.ci/results/h2ref162/sim-result/os/libsystem.tsv'
$p164 = '.ci/results/h2ref164/sim-result/os/libsystem.tsv'
python gpt/verify_hdr.py --original "$bundle/Claude" --c1 $old --patched $dest --device $dl --inventory $inv --libsystem $p162 $p164
python tools/os16_floor.py --app claude --bundle $bundle --compat $dl --baseline "$inv/os16-16.4/exports.jsonl.gz" --floor "$inv/os16-16.2/exports.jsonl.gz" --libsystem $p162 $p164
$modules = Get-ChildItem gpt -Filter 'test_*.py' -File | ForEach-Object { "gpt." + $_.BaseName }
python -m unittest @modules
```

- Claude 四个映像从原件重跑。MAIN 报告仅加载命令部分变化，三个框架的报告与基线的 Git blob 逐字节一致。新版打包命令执行至生成 IPA 之前，七个 SHA-256、导出、参数包和 JSONDecoder 核验通过。ChatGPT 328 的五个输出与 s14 逐字节相同，MAIN 为 8,144 → 8,200 字节。
- 60 项本地单测中 57 项通过。3 项依赖本地 build 目录或链接别名清单而跳过，另用 ch007 实查 844 个 328 F/A 导出无桩、静态数组引用计数绝对值及两项 ButtonBorderShape 导出同址。合成打包测试对本分支的两个 profile 均在压缩前拒绝 16,576 字节的 MAIN，接受 16,384 字节的 MAIN 和 17,000 字节的框架。超限补丁在 Python -O 下也拒绝写出。

## 模拟器回归

四个 `sim.yml` 任务均基于 `da1ea4a`，指定 `app=claude`、`taps=none`。启动组用 `CC_CLAUDE_RUNS=1`，探针组用 `CC_CLAUDE_PROBES=all`。四份 `device-patch.sha256` 与本机 c1b 摘要一致。模拟器按项目规则转换平台、重签，并以相同库源码构建 iphonesimulator 库。ch007 的 iphoneos 文件只用于设备包及离线比较。每组的 `signed-header.txt` 均为 143 条命令、16,256 字节。保留原应用组 1 项。

| 项目 | iOS 16.2 · 20C52 | iOS 16.4 · 20E247 |
|---|---|---|
| 应用进程探针 | h201_probes162 · 51995824717 | h204_probes164 · 51998810517 |
| chat / load / empty / query / plot | 10 / 7 / 16 / 2 / 5，40/40 | 10 / 7 / 16 / 2 / 5，40/40 |
| 启动任务 | h202_app162 · 51995868960，经 h206_fetch162 取回 | h203_app164 · 51995889843 |
| welcome，配置 63 秒 | PID 7007 | PID 7984 |
| cycle，配置 79 秒 | PID 24717，scene 3/3 | PID 19954，scene 3/3 |
| bare，配置 60 秒 | PID 47932 | PID 39011 |

16.2 启动任务首次等待超时，按原 run_id 取回成功结果。h205_fetchp162 也是原探针结果的副本，均未增加试次。逐一查看六张 `screen.png`，均为带插图、标题、Google、Apple 和邮箱入口的欢迎页。每次 `launch.txt` 和 `running.txt` 的 PID 一致，检查失败数均为 0，未见崩溃报告或桩命中。两轮 ready、background、active 的值均保持 37，重置 0 次。两版仍报告设置和语音界面的 Metal 3.2 特效不可用。

`da1ea4a` 中的临时 CI 检查在启动前验证补丁摘要，并用临时规则阻断非回环新 TCP 连接及 UDP 流量，关闭模拟器后释放。各次 `offline.txt` 记录了规则，未进行网络抓包。未登录、未点击或请求供应商服务。临时逻辑随交接恢复至基线，以免改变其他任务。若需复现实验，使用该次 CI 检查和相同的网络隔离。模拟器仅验证加载和启动，无法证明手机内核限制、最终签名、所有机型或登录后的行为。

## 合并范围

相对 `86cbbc1` 最终共 11 个文件。请合并分支的完整差异。中间提交还临时修改了 `tools/sim_run.sh`，最终该文件与基线相同。无库实现、导出目标、工作流或 profile 配置变更。

- `tools/patch_bin.py`、`tools/claude_header.py`、`tools/program_header.py`、`tools/make_ipa.ps1` 实施序号复用、程序头统计与超限拒绝。打包前按 profile 的 EXE 复查实际暂存文件。
- `apps/claude/data/report_MAIN.txt`、`apps/chatgpt328/data/report_MAIN.txt` 同步 MAIN 报告。后者仅增加一行统计。合并到另有 profile 的分支时，也要同步其 MAIN 报告的统计行，避免下限工具把旧报告判为过期。
- `gpt/test_hdr.py`、`gpt/verify_hdr.py` 分别提供合成测试和本地逐项核验。
- `gpt/claude_package.md`、`gpt/STATUS_hdr.md`、`HANDOFF_hdr.md` 记录 c1b 命令、状态与证据。
