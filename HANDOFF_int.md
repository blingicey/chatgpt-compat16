# JOB F · iOS 16.0、16.1 启动与资料库兼容性

**可以交给 lead 制作两版设备包。** 起点 `5132864`，两版共用三库。已验证代码为 `b58d4c1c95b9778c49edb98488b736c647931d1d`，设备库取 build.yml **52014660446**（`jf042_build`）。之后的提交只改模拟器探针 `tools/url_parts.{sh,swift}` 与文档，不进入设备库。JOB D 的构建号与旧补丁只作对照，不可再用。最终矩阵 64 项、6,211 条检查全部通过，见下文“最终证据”。

### 16.0、16.1 特有的问题

- **ActivityKit 位置。** 342 在 16.1（20B72）的 `jf003_before161`（51961522381）未点击即退出，`crash_summary.txt` 为 DYLD code 4：CGF 强绑定 `Activity.ContentUpdates.makeAsyncIterator()`，系统没有该导出。两版都有。16.0 的 ActivityKit 只在私有目录，16.1 起在公开目录，16.2 之前只有旧的活动状态接口。改为 MAIN、CGF 的强加载保留原序号、改用 `@rpath/ActivityKit.framework/ActivityKit`，追加公开和私有两个系统搜索路径。每版 MAIN 3 处、CGF 51 处继续由系统提供，CGF 其余 16 处转到自带库。state、日期和分数交给不导出同名别名的 libswiftSynchronization（`vendor/Synchronization/SystemActivity.swift`），避免本库递归。16.0/16.1 的旧接口只有 state，日期为 nil、分数为零，stale 退化为 active。未请求真实活动或推送。
- **16.0 独缺 5 项。** 每版 CGF 转入 `fontDesign`、不透明返回类型和三个 StoreKit 分级常量。字体在 16.0 保留继承值，16.1 起走系统。分级常量是 NSString 指针，存在时取原生值，未发起归因或交易。
- **16.0 缺 SKAdNetwork 新选择子。** `+[SKAdNetwork updatePostbackConversionValue:coarseValue:lockWindow:completionHandler:]` 在 16.0 不存在，中间版本 51969989904 的 bare、a、b、f 四组都记录了缺失。CGF 发送点 328 `+2d651e4`、342 `+357632c`，block 参数是 NSError，非空时恢复 throwing continuation。现仅在方法不存在时安装，回调一次 `NSFeatureUnsupportedError`，不发归因请求，不报成功。16.1 起不改系统方法。宿主 `early16` 覆盖。
- **16.0 布局选项。** SwiftUI `_PlatformViewRepresentableLayoutOptions.init(rawValue:)` 在 16.0 缺失，CGF 调用来源只见协议见证。改前 16.0 另起进程直调 `UIViewRepresentable._layoutOptions` 在第一个断言前 SIGSEGV。现按相同间接返回约定写入单个 Int，16.1 起核对系统大小、步幅与对齐。
- 弱引用缺口按 16.0、16.1、16.2、16.4 分别为 61、59、42、0，不计为强缺口。

### URL 取值器（审计第 5 项，不限 16.0）

`tools/url_parts.{swift,sh}` 在模拟器内逐进程调用 Foundation 的六个 `percentEncoded:` 取值器（user、password、host、path、query、fragment），18 个本地合成 URL 各取编码与解码两种。jf040 三个系统逐行相同：16.0（52012135992）、16.1（52012154130）、16.2（52012172458）均为 192 次调用中 122 次 SIGTRAP（rc=133）。缺 user/password/query/fragment 必陷阱；`file:///`、自定义 scheme、相对 URL、mailto、data、about 的 host 陷阱；mailto、data、about 的 path 陷阱。16.4（jf041_url164，52014244582）216 次调用只有这三类 path 的 6 次陷阱，其余缺项返回 nil。

两版 MAIN 导入 host、user、password，CGF 导入全部六个（CGF 调用点 328 为 host 69、path 26、user 6、query 9、fragment 2、password 5，342 为 80、33、6、10、3、5）。现在两版 MAIN 3 项、CGF 6 项写入 genuine 表，改由 `shim/URLParts.swift` 提供：用 CoreFoundation 的 `CFURLCopyHostName`、`CFURLCopyPath` 和私有 `_CFURLCopyUserName/Password/QueryString/Fragment` 取值，缺项返回 nil，缺 path 返回空串，与 16.4 起的行为一致。这四个私有函数和两个公开函数在 16.0、16.1、16.2 的系统清单中都存在。兼容实现的比较结果见“最终证据”的 url 列：系统有值时须逐字相同，系统陷阱时须为 nil（path 为空串）。这一改动在 16.4 及以上同样生效。

### 资料库分析

[静态分析](docs/library_static.md) 和 [按报告行号列出的目标](docs/library_targets.tsv) 记录两版的原始映像偏移、类型、系统差分、弱导入调用与复跑命令。文件库和图片库是不同入口。两版的侧栏与 `SpaceNavigation` 都可抵达 `FileLibraryBranding` 的标题选择，`FileLibraryRoute` 有目录、收藏、图片和存储管理等分支。

已证实（模拟器上有改前失败、改后通过）：
- `DirectoryListContent` 用到滚动回弹。改前 16.0、16.2 切换回弹模式时网格重建（3 个状态标识，移除再插入后为 4），16.4 原生为 1 和 2。旧实现更换 AnyView 内的类型，延迟分离或复用时会把一个滚动视图的设置写到另一个上。现保持包裹类型固定，按所属滚动视图保存、恢复改过的轴。`bounce16` 覆盖。
- 16.0 直调布局选项 SIGSEGV（见上）。`layout16` 覆盖。
- Foundation 的 percentEncoded 取值器在 16.0–16.2 对缺项陷阱（见上），属于系统行为，已由探针在三个系统证实。

推测（静态可达，未在应用进程中触发）：
- 资料库调用图（`tools/library_calls.py`）可达 `host(percentEncoded:)` 和 `path(percentEncoded:)`，不可达其余四个。342 的 `+3344998`（由 `+335a408` 调用）先 `URL(string:)`，旧属性 user/password/query/fragment 任一非空即返回，再查 path，scheme 等于 `+3344ac0` 处的常量 "http" 时在 `+3344afc` 调 `host(percentEncoded: true)`。328 对应 `+2ba3548`（`+2bb5ef8` 调用）、`+2ba36a8`，调用顺序相同，未逐条核对分支。342 `+3315e14` 与 328 `+2b76cb0` 先调 `path(percentEncoded:)` 再取 scheme。按此结构，只有资料库处理无 host 的 http URL 或无 path 的 URL 时才会在 16.0–16.2 陷阱，没有证据表明机主遇到的是这种数据。
- CGF 视图见证及补充范围分别命中 313、306 个报告目标，16.4 到 16.2 少的 67 / 63 项为 SwiftUI 29 / 25、ARC 37 和静态数组头 1，16.0、16.1 在这一范围内没有更多差异。CGF 328 / 342 另有 74 / 73 个类、422 / 421 个选择子候选，涉及主操作、带附件的富文本、隐藏标签栏，342 另有无障碍矩形块（弱捕获失效时返回零，赋值时的快照可能滚动后过时）。
- 搜索与弹层（审计第 11 项）未改，见下。
- 反射、动态分发、泛型特化和运行期开关都可能改变实际执行范围。没有机主日志，不能把任何一项确定为该次闪退原因。

### 审计项处理

- **第 1 项，已做。** 16.0 的提前改写逐项对照实际提供者：`tools/os16_floor.py` 按每版 12 个映像的两级绑定、加载路径与重导出，在 16.0、16.1、16.2、16.4 解析到具体库，结果为 0 未解强导入、0 强加载缺口。表和库必须同批：`tools/verify_package.py` 重打并逐字节比对五件，再要求每条必需绑定在给定的三库中解析，原为强绑定、补丁里降为弱的数据项按强处理（原始强度闸门）。实测新表配 51979790428 旧库报 `unresolved ... URLV4host14percentEncoded...`，旧补丁配新库报 `MAIN.patched does not match`，均被拒绝。
- **第 5 项，已做。** 见“URL 取值器”。
- **第 6 项，部分。** 设备库 `__swiftImmortalRefCount` 绝对值为 `0x80000004ffffffff`，预检逐次核对，未改动。新增 app 组 `relaunch`（`tools/relaunch.sh`）：同一模拟器只安装一次，以 CC_BARE=1 冷启动三次，每次 30 秒，记录存活、PID、截图、容器内 `Library/Caches/com.apple.dyld` 的条目以及加载器或致命日志。结果见“最终证据”。模拟器不能代表真机的 dyld 闭包缓存，真机重复冷启动仍未测。
- **第 11 项，未做。** 16.2 的搜索与弹层行为不一致只能通过改全局 SwiftUI 行为处理，风险大；审计本身也指出它解释不了首行出现前的崩溃，并要求先取得资料库故障记录再改。
- **第 2 项，部分。** 新增 `tools/incident.py`：读入 `GPTCompat16.log`、`GPTCompat16.prev.log` 和若干 `.ips`，按 `launch build=` 分次，按启动时刻（10 秒内）与应用版本把崩溃报告对到某次启动，给出原因（异常、终止、DYLD 细节、0x8badf00d 挂起）、第一条失败记录、出错线程与最后异常的帧（标 MAIN/CGF/XPLAT/EXP/FIN/compat），并比对 UUID。没有对上的情况会明说。单测 `gpt/test_incident.py` 5/5，已加入 build.yml。设备端启动阶段环形记录未做：需要在启动早期新增持久写入，现有日志已有 launch 行和轮转文件，本轮无设备可验证其收益。

### 过程证据

- 改前 16.0 `jf001_before160`（51961381729，`jf007_recover` 取回）、16.1 `jf002_before161`（51961399648）宿主均 456/456。
- 中间设备库 51963286267（`8194b5f`）、51967605556（`d820922`）、51979790428（`428c0e8`）都已被替代。428c0e8 的四系统矩阵（48 项、4383 条检查）全部通过：宿主 16.0 51994932187、16.1 51999437593 + 52008792772、16.2 51981240375、16.4 52002294524；应用 342 16.0 51980025618、328 16.0 51987850854、328 16.1 51987830891、342 16.1 51990251624、328 16.2 51999170202、342 16.2 52005165153、328 16.4 52004196692、342 16.4 51999781760。该代码之后只加了 URL 取值器、两个测试时限与探针，最终矩阵在新代码上重跑。
- 16.1、16.4 宿主 os 组曾只因 7.7 秒时限失败（bounce16 9.3–9.6 秒、activity16 一次 53 秒主线程停顿，jf029、jf030、jf036、jf038），功能断言全过。现在 bounce16 限 40 秒、activity16 限 60 秒，仅模拟器测试代码。
- 资料库综合夹具改为按可见状态推进，9 步放在最后，单独限 35 秒。16.0 曾有挂载前 76.216 秒的模拟器墙钟停顿，未归因为真机故障。

### 最终证据

**设备构建** `jf042_build`，build.yml 52014660446，代码 b58d4c1。build.yml 内单测（含 `gpt.test_incident`）、`check_exports.py`、`check_342.py`、`os16_macho.py compat` 均通过。compile.txt 为 `stubs: 0 (of 922 targets; 922 real)`、`missing exports: 0`，NULL 数据名仍为 304。328 的 F/A 862、342 为 915，并集 922，比 428c0e8 多的 6 个就是 URL 取值器。读回导出树：相对 51936974040 主库 5050 → 5105、Observation 65 → 65、Synchronization 30 → 38，相对 51979790428 主库 5099 → 5105，两者旧导出移除均为 0，旧别名改向 0。设备库无测试入口。

**静态下限**（`tools/os16_floor.py`，系统清单 51923721241，libSystem 探针取下表 16.0、16.1、16.2、16.4 宿主的 `os/libsystem.tsv`）：328、342 各 12 个映像，带符号需求 25,658 / 26,386 条，在 16.0、16.1、16.2、16.4 均为 unanswered=0、missing_loads=0、lost_strong=0、unexpected_null=0，lost_weak 为 61、59、42、0。ObjC/SPI 对照未见相对 16.4 新增的类、协议、选择子缺失或签名变化。本地记录 `.ci/local/checked042.txt` 与 `.ci/local/jf042_build/<app>/floor-16.x.tsv`。

**独立宿主**（`app=chatgpt342`，不取原包，`CC_TEST_HOST=1 CC_OS_GROUPS=os,layout,profile,c,d,g,h`，每组独立模拟器）。前三次在 674ad82、16.4 在 5bcff50 上编译模拟器库，两者相对 b58d4c1 只多了 `tools/url_parts.*` 与文档。

| 系统 | run | os | layout | profile | c | d | g | h | 合计 | URL 探针：调用 / 系统陷阱 / 兼容不符 |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| 16.0 | 52019903926 | 80 | 2 | 54 | 60 | 85 | 98 | 138 | 517 | 216 / 130 / 0 |
| 16.1 | 52019928116 | 80 | 3 | 54 | 60 | 85 | 98 | 138 | 518 | 216 / 130 / 0 |
| 16.2 | 52019944645 | 80 | 3 | 54 | 60 | 85 | 98 | 138 | 518 | 216 / 130 / 0 |
| 16.4 | 52024394531 | 80 | 3 | 54 | 60 | 85 | 98 | 138 | 518 | 216 / 6 / 0 |

os 组含 library16 13、sweep16 24、bounce16 11、early16 4（16.0 为 `postback native=0`，其余为 1）、libc++ 主动终止 SIGABRT 和 libsystem 探针。四个布局探针在四个系统一致。URL 探针中兼容实现的结果来自同一份 libGPTCompat16 在一个进程内的 216 次调用：系统有值的调用逐字相同，系统陷阱的调用为 nil（path 为空串）。16.1 的 os 组这次一次通过（放宽时限前 jf036、jf038 曾只因时限失败）。

**应用进程**（sim.yml，`taps=none`，无登录、无脚本点击；`CC_APP_GROUPS`，每组独立模拟器）。bare 为 CC_BARE=1 的 60 秒未登录首屏，a、b、f 为既有自测组，meta 为资料库相关类型元数据，relaunch 为同一容器三次冷启动。

| 应用 | iOS | run | bare | a | b | f | meta | relaunch |
|---|---|---:|---|---:|---:|---:|---:|---|
| 342 | 16.0 | 52024417739 | 欢迎页 | 183 | 256 | 139 | 231/231 | 3/3 |
| 328 | 16.0 | 52025447647 | 欢迎页 | 183 | 256 | 139 | 226/226 | 3/3 |
| 342 | 16.1 | 52029426624 | 欢迎页 | 183 | 256 | 139 | 231/231 | 3/3 |
| 328 | 16.1 | 52031607074 | 欢迎页 | 183 | 256 | 139 | 226/226 | 3/3 |
| 342 | 16.2 | 52032789081 | 欢迎页 | – | – | – | 231/231 | 3/3 |
| 328 | 16.2 | 52035596746 | 欢迎页 | – | – | – | 226/226 | 3/3 |
| 342 | 16.4 | 52035626241 | 欢迎页 | – | – | – | 231/231 | 3/3 |
| 328 | 16.4 | 52037607184 | 欢迎页 | – | – | – | 226/226 | 3/3 |

- 两次 16.0 运行超过中继等待时限，GitHub 上已成功结束，按原 run ID 由 `jf047_recover342160`、`jf047_recover328160` 取回。
- 每次的 launch 行中应用版本、系统版本和 lib、obs 提交号与该次编译相符，`obs resolve base=1111 update=11 dynamic=1111111`，启动与结束 PID 相同，0 failed checks，未见崩溃摘要、缺失符号或致命诊断。images.txt 均有 CGF、XPLAT 和 libGPTCompat16。
- bare 第 10–50 秒的 5 张截图与 60 秒末图 RGB 完全相同，均为未登录欢迎页。
- relaunch 三次进程在 30 秒时都存活且 PID 与启动返回值相同，库日志 3 条 launch 行，系统日志与 stderr 中 0 条加载器或致命记录，无崩溃报告；342 16.0 的三张截图逐像素相同。模拟器容器里没有 `Library/Caches/com.apple.dyld`，所以这里得不到 dyld 启动记录的证据。
- 资料库元数据之外，没有进入资料库界面、登录后界面或真机。EXP、FIN 只做了重打、回读与静态解析。

### 设备日志

请一次导出故障时间对应的 `Documents/GPTCompat16.log`、若发生轮转时的 `GPTCompat16.prev.log` 及系统同一进程的 `.ips`，放在仓库之外的目录，然后运行：

```text
python -I tools/incident.py <GPTCompat16.log> [GPTCompat16.prev.log] <*.ips> --compat .ci/results/jf042_build/gptcompat16/iphoneos --patched .ci/local/jobF-52014660446/chatgpt342
```

它按启动分组并配对崩溃报告，列出第一处失败记录与帧，UUID 不符时提示用了别的构建。加载器在初始化前拒绝启动时可能没有库日志，以系统 DYLD 原因和缺失符号为准。仅记录固定 API 名、选择器及元数据，不输出输入内容、令牌、原始寄存器和内存字。不要把原始日志或崩溃报告提交到仓库。

### 设备包制作（由 lead 执行）

本次应用数据有变化（两版 MAIN、CGF 的 genuine 表与报告）。必须分别从原始 Payload 重打 328、342 各五件 MAIN、CGF、XPLAT、EXP、FIN，并使用同一份 **52014660446** 的 iphoneos 三库。不要混用 s14 补丁、51979790428 或更早的库、pass0 或模拟器库。标签只为保证目录唯一，可改为未占用的新标签。

```powershell
#requires -Version 7.0
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath 'D:\AI\chatgpt\wt_int'
$env:PATH = "$HOME\.cache\codex-runtimes\codex-primary-runtime\dependencies\python;$env:PATH"
$tag = 'jobF-52014660446'
$dl = (Resolve-Path '.ci/results/jf042_build/gptcompat16/iphoneos').Path
$payloads = [ordered]@{
    chatgpt328 = 'D:\AI\chatgpt\new\x\Payload'
    chatgpt342 = 'D:\AI\chatgpt\v342\x\Payload'
}
$stage = Join-Path $PWD ".ci/local/$tag"
if (Test-Path -LiteralPath $stage) { throw "Choose a new tag for $stage" }
foreach ($app in $payloads.Keys) {
    $bundle = Join-Path $payloads[$app] 'ChatGPT.app'
    $data = "apps/$app/data"
    $out = Join-Path $stage $app
    New-Item -ItemType Directory -Path $out | Out-Null
    $cfg = python -I tools/app_profile.py --app $app --json | ConvertFrom-Json
    if ($LASTEXITCODE -or !$cfg) { throw "Profile $app" }
    python -I tools/compat_plist.py --app $app --check "$bundle/Info.plist"
    if ($LASTEXITCODE) { throw "Source $app" }
    foreach ($pair in $cfg.BINARIES -split '\s+') {
        $key, $relative = $pair -split '=', 2
        $params = @("$bundle/$relative", "$out/$key.patched", "$data/genuine_$key.tsv",
                    "$data/relocated_$key.tsv", '--report', "$out/report_$key.txt")
        python tools/patch_bin.py @params
        if ($LASTEXITCODE) { throw "Patch $app $key" }
        if (Compare-Object (Get-Content "$data/report_$key.txt") (Get-Content "$out/report_$key.txt") -SyncWindow 0) {
            throw "Report $app $key"
        }
    }
    python -I tools/verify_package.py --app $app --bundle $bundle --patched $out --compat $dl
    if ($LASTEXITCODE) { throw "Preflight $app" }
    Get-ChildItem $out -Filter *.patched | ForEach-Object {
        '{0}  {1}' -f (Get-FileHash $_.FullName -Algorithm SHA256).Hash.ToLower(), $_.Name
    }
}
foreach ($app in $payloads.Keys) {
    ./tools/make_ipa.ps1 -App $app -Tag $tag -Src $payloads[$app] -Patched "$stage/$app" -Dl $dl -OutDir 'D:\AI\chatgpt'
}
```

预期：每版五份报告与 `apps/<app>/data/report_<key>.txt` 逐行一致；verify_package 输出 `chatgpt328: patched binaries match this profile and source, 1572 required compatibility binds resolved` 与 `chatgpt342: ... 1654 required compatibility binds resolved`（428c0e8 时为 1563、1645，各多 MAIN 3 处与 CGF 6 处 URL 取值器）。报告中 MAIN 为 `F=66 A=3 D=56`，CGF 为 328 `F=803 A=22 D=655`、342 `F=851 A=26 D=749`，XPLAT、EXP、FIN 与 428c0e8 的补丁逐字节相同。已在 `.ci/local/dry-F-52014660446` 用 PowerShell 7.6 跑完预检部分（未执行最后的 IPA 循环），十件摘要如下，与 `.ci/local/jf042_build/<app>/inputs.sha256` 相同。

| 文件 | 328 SHA-256 | 342 SHA-256 |
|---|---|---|
| MAIN.patched | `6261d6b7a52a66a45198f67fdbf5449fb706b96e910ba7251b6f7bb4a03502dc` | `8b502fbd577856cebcfd3b8e6fcd6da2b5a56558b3947f5c540a597ba80546da` |
| CGF.patched | `6d7805c6582ce51f5ca8bd33eff7d5a32008eda91e6f673215b5aceba162322d` | `e4b7a2e40ddfd97a1de4fc3c6346602d7058c4da030bd8d972662a5c19d9fc38` |
| XPLAT.patched | `6958085fa9f190d11ca93d7cc0d85a986a9bf4b7048eb80fc25c2fc33efe4c5f` | `319c8af83ecfd0b1944ef3d26a14cbcb59378bfe8a2b11e4669f6e0ae852aa03` |
| EXP.patched | `8937b3885b04d0af4bf087bc4598a33764ecf845adb77cc91bb34edbf834958b` | `5e5475eadd2d5ce8f0534a4ce193564d9104f27bbedd69a0769a4dbb38d92e85` |
| FIN.patched | `0d981d149c0020f84fd7e1c8541243fc4e869f30fe04a7374faf915f5f217832` | `354539b3838c2755bf886c291dddfffaf13986437cf38a548632a185f9b9aefa` |

| iphoneos 文件（52014660446） | SHA-256 |
|---|---|
| libGPTCompat16.dylib | `701c6b4d06b7f510657fe7690163d837f7d80e6d62ce904d4e382ca47f37dd19` |
| libswiftObservation.dylib | `05e99a0d606555c0a14a30388c7b17d06ee853113875a1144844aafd47c674c6` |
| libswiftSynchronization.dylib | `408651362b38a02cb8eb40ddcbc692b3e292c3468d37e00a64471a4488ba0431` |

`make_ipa.ps1` 在创建暂存目录前重做上述预检。预期输出 `D:\AI\chatgpt\ChatGPT_1.2026.328_ios16compat_jobF-52014660446.ipa` 与 `..._1.2026.342_...` 同名格式，本次未制作 IPA。

### 改编自 Encore-Lite 的文件

仓库为 GPL-3.0，`LICENSE` 与 `THIRD_PARTY_NOTICES.md` 已从 main 带入（与 main 的 blob 相同）。`shim/URLParts.swift`（取自 `shims/mobile/URL.swift`）和 `tools/url_parts.swift`（取自 `tests/mobile/URLParts.swift`）文件头写明来源提交 af53e2a 与改动，归入 THIRD_PARTY_NOTICES 已有的 “Adapted from px86-dev/Encore-Lite” 行。`tools/incident.py` 只借鉴 `scripts/crash.py` 与 `launch_log.sh` 的思路，代码为新写。未运行 Encore-Lite 的脚本或二进制。

### 合并注意

相对 `5132864` 修改的已有文件如下，其余为新文件。与 JOB G、另一应用合并时请保留各自的配置和测试注册，不整文件替换。

- 应用表为 `apps/chatgpt{328,342}/data/{genuine_MAIN.tsv,genuine_CGF.tsv,report_MAIN.txt,report_CGF.txt}`。构建、补丁和验证涉及 `.github/workflows/build.yml`、`tools/{aliases.py,build.sh,patch_bin.py,symkind.py,verify_package.py}` 及 `gpt/{test_backfill.py,test_package.py,test_profiles.py}`。`gpt/test_profiles.py` 的目标数现为 862 / 915。
- 运行层为 `shim/{G_Layout.swift,OS16Presentation.swift,OS16Arc.s,OS16Intents.swift,AppIntentsCompat.swift,G_Storefront.swift,SwiftUIObs.swift,Tabs18.swift,SafetyNet.m,missing.c}` 和 `vendor/Synchronization/SystemPresentation.swift`，多处仅加固定 API 名的终止日志。
- 模拟器为 `shim/{Survey.m,T_Round.swift}`、`tools/{os16_hosts.sh,sim_run.sh,test_host.sh}`。新增宿主组 `url`，os 组末尾也跑 URL 探针；新增 app 组 `relaunch`。文档为 `HANDOFF_int.md` 和 `gpt/STATUS_int.md`。

---

# JOB D · ChatGPT 1.2026.328 与 1.2026.342 共用 iOS 16 兼容库

**可以交给 lead 制作两版设备包。** 验证代码为 `eb0bf68432b83539e223f0426cb5f2635a8f5176`。两个包共用设备构建 **51936974040**。各用自己的原始 Payload、五份新补丁与数据目录。不能用首轮集成构建或任一父构建替换三库。

已逐提交比对 `eb0bf68` 之后用于测试的 `56f1885`、`26c0698`、`0b30501`、`703f918`，均仅变动 gpt/STATUS_int.md。最后的交接提交也只含文档。模拟器各次运行从对应提交编译 iphonesimulator 库，设备包只用同源的 iphoneos 库。

验证范围为 iOS 16.2 与 16.4 模拟器的独立宿主、未登录欢迎页及兼容组件，以及设备库静态绑定。未制作或安装 IPA，未验证登录后界面、真机签名、arm64e 和硬件渲染。机主报告 328 s13 可在 16.6.1 运行、在 16.2 无法打开。没有该设备的崩溃记录，不能把已补的绑定缺口认定为该次故障的确定原因。

## 合并与构建

基于 `wip/int` 的 `b01d03a`，合入 JOB A `8e88bcc` 与 JOB C `dbcf775`。用两个方向的 git diff 三点比较，逐一核对两边共同修改的五个文件。合并后的 build.yml 同时运行两边的检查，build.sh 从 10 份报告取并集，保留 SystemPresentation 和按应用选择的模拟器 ObjC 清单。aliases.py 同时包含 342 新类型及 PurchaseIntent、ForegroundContinuableIntent。patch_bin.py 保留 PaperKit 弱加载、按 fixups 长度限定字符串查找和静态数组的强数据绑定。symkind.py 同时识别 TL、ToggleButton 和绝对符号。sim.yml 支持 runtime，模拟器与打包都排除 Watch。两个应用各自在自己的数据目录重生成全部五份报告，328 的 CGF 仅新增两个原生弱 TL 数据项，之前计作弱函数。

| 设备库 | JOB A 51919067458 | JOB C 51933292647 | 合并 51936974040 | 相对父构建并集少了几项 |
|---|---:|---:|---:|---:|
| libGPTCompat16 | 4,830 | 4,750 | 5,050 | 0 |
| libswiftObservation | 65 | 65 | 65 | 0 |
| libswiftSynchronization | 22 | 30 | 30 | 0 |

读回三个构建的 arm64 导出 trie，合并后三库的导出集合逐库等于两个父构建的并集。328 有 844 个 F/A，342 有 897 个，两个父构建各自的 818 与 844 个目标全部保留，去重 **904/904**。compile.txt 记录 0 stubs、0 missing，实查 stubs.s 无桩、missing_exports.txt 为空。304 个 NULL 数据名与 A 完全相同，含保留的 37 个描述符，check_exports.py 和 check_342.py（以 A 为基线）均无失败。这里的无桩仅指生成的 F/A trap，不保证所有替代实现都具备新系统功能。

首个构建 51936407364 虽有 904 个实现，但比两个父构建的并集少了 iOS 16.4 扩展 `PurchaseIntent.g16_offer` 的 getter 和属性描述符。已恢复二者并加设备单测。对照编译日志内 1,264 个别名和见证映射，唯一相对 A 变化的是两版 CGF 都导入的 `PurchaseIntent.offer`。沿用 C 的 CCPurchaseIntent.offer，保证与 16.2 的替代类型一致，两个 getter 都返回 nil。

## 系统下限与静态证据

用系统清单 51923721241 和 16.4／16.2 的 libSystem 探针 51930168557、51931050453。两版各检查 12 个映像，包括未修改的四个内嵌映像与新三库。三库导入表条目依次为 2,026、174、82。以 16.4 20E247 为基线，在 16.2 20C52 用 `tools/os16_floor.py` 对配置重打、核对十份报告、按库解析导入和重导出。

| 应用 | 去重符号导入 | 16.4 未解强导入 / 强加载 | 16.2 未解强导入 / 强加载 | 意外降弱置空 | 两侧分别使用的强 / 弱探针证据 |
|---|---:|---:|---:|---:|---:|
| 328 | 25,570 | 0 / 0 | 0 / 0 | 0 | 447 / 4 |
| 342 | 26,298 | 0 / 0 | 0 / 0 | 0 | 448 / 4 |

342 在 A 的配置与设备库下有 **188** 处强绑定缺口，涉及 **103** 个符号。按 MAIN、CGF、XPLAT、EXP、FIN 分别为 32、98、36、2、20。按库为 libswiftCore 123、SwiftUI 47、StoreKit 10、AppIntents 4、PencilKit 3、libc++ 1。与 328 的 189 处相比只少 XPLAT 的 `_swift_retain_x10`，均复用 JOB C 实现。按原始库与符号逐项加入五份 genuine 表。读回补丁确认328、342 分别有 124 和 123 处 ARC 及静态数组引用指向 libGPTCompat16 且为强绑定，包括每版 4 处 `__swiftImmortalRefCount`，设备库绝对值为 `0x80000004ffffffff`。342 CGF 中 PaperKit 仍是弱加载。

两版各保留 45 处协议描述符引用和 2 处默认实现空引用。16.4 可解、16.2 不可解的原生弱引用各 42 处，其中 LinkKit 有 2 处，libGPTCompat16 有 2 处，libswiftSynchronization 有 38 处。合并设备库的 os16_objc.py 对照覆盖 67 类、8 协议、717 个候选选择子。未见新增差异，两个运行时均未枚举到 6 个类、未查到 2 个动态名称。静态结果不能保证所有弱调用路径、设备共享缓存或动态加载顺序。

用同一设备库对未配探针的低版本做纯静态差分，排除两边均无宿主转发证据的 libSystem 强项（328 为 447，342 为 448）。两个应用的差分相同。

| 系统 | 新缺强符号绑定 | 新缺强加载 | 内容 |
|---|---:|---:|---|
| 16.1 20B72 | 16 | 0 | CGF 的 ActivityKit 元数据、状态、迭代器及更新和结束等方法 |
| 16.0 20A360 | 75 | 2 | ActivityKit 70 处，其中 54 处仅有私有路径同名导出。另有 SwiftUI fontDesign 2 处和 StoreKit 转化值 3 处。MAIN 与 CGF 各缺一个公开 ActivityKit 加载 |

minos 和 plist 沿用 16.0，实际验证下限为 16.2。没有在 16.0、16.1、16.3 或 16.6.1 运行本次构建。

## 独立宿主和评审项

最终宿主均使用 `app=chatgpt342`，不取原包，`CC_TEST_HOST=1 CC_OS_GROUPS=profile,os,c,d,g,h`。每组独立模拟器，profile 沿用 A 的四项测试与 100/94 秒参数。两次 os 组的 libsystem.tsv 与上述同系统探针文件逐字节相同。

| 系统 | run | c | d 含 safety | g | h | os | std342 / ui342 / vision342 / objc342 | 合计 |
|---|---:|---:|---:|---:|---:|---:|---|---:|
| 16.2 | 51936989761 | 60 | 85 | 98 | 138 | 21 | 12 / 14 / 9 / 19 | 456/456 |
| 16.4 | 51937178976 | 60 | 85 | 98 | 138 | 21 | 12 / 14 / 9 / 19 | 456/456 |

两侧都读到预期的静态数组头，原生 retain/release 入口数依次为 0 和 50。libc++ 主动终止分支未触发。

### 任务取消

早期 16.2 的 51935711897 中 objc342 通过 19 项，std342 通过 9 项，最后一条为 nativeCancel，运行记录中进程消失，缺少崩溃摘要。不能据此判定是重入死锁或特定崩溃，也没有外部取消结果。相同代码 16.4 的 51935727003 四项共 54/54。51936690455 是调整前的 16.2 通用宿主 402/402，未覆盖上述失败。

`eb0bf68` 在 16.4 之前避免从取消回调重入 cancelAll，依靠结构化取消，并在组销毁前等待消费者退出。自取消在后台任务中执行。外部两项用 continuation 使提交方暂停，分别由另一个任务与 DispatchQueue.global 普通线程取消。两项均确认取消来源、所属任务状态及已有子任务收到取消。主队列独立执行 CCRoundLog 的 7.7 秒超时检查。

- 16.4 保留原回调及同步拒绝要求。三种取消均为 `rejected=true lateCancelled=0`。
- 16.2 三项均为 `rejected=false lateCancelled=1`。这里放弃 addTaskUnlessCancelled 同步拒绝的保证，实测新增子任务在计数器处已取消。检查要求拒绝或在观测点收到取消，未取消的新增提交会失败。不能保证执行闭包第一条指令时就已取消。测试位置和实现同时变化，未单独证明初次失败的原因。

## 应用进程证据

各项均为 sim.yml，`taps=none`，无登录或脚本点击。逐项对照 JOB A 的 223 至 226 请求，wait、dump_at 和 extra 保持相同。bare 设 CC_BARE=1，不开启 UI dump 或自测。a 含前后台切换，b 含 safety，f 含 tabreplacement。表头给出每次通过的断言数，表内为 run ID。

| 应用 | iOS | bare 60 秒 | a 183/183 | b 256/256 | f 139/139 |
|---|---|---:|---:|---:|---:|
| 1.2026.328 | 16.2 | 51940777997 | 51943220417 | 51945348834 | 51949054421 |
| 1.2026.328 | 16.4 | 51941567701 | 51945180847 | 51947421218 | 51949998331 |
| 1.2026.342 | 16.2 | 51939877078 | 51942631260 | 51945198150 | 51947657702 |
| 1.2026.342 | 16.4 | 51940921999 | 51943355911 | 51946900365 | 51949670064 |

- 以上 16 次均一次完成。复查 runtime、launch、running、checks、各测试文件和诊断。系统 build 与应用版本相符，lib、obs 的提交号匹配中继记录，`obs resolve base=1111 update=11 dynamic=1111111`。每次启动与结束的 PID 相同。未见崩溃摘要、缺失符号或致命诊断。每个应用与系统组合的应用内自测为 578/578，四组共 2,312 项。每组检查的是同一批兼容组件。
- 四次 bare 均显示未登录欢迎页。每次第 10、20、30、40、50 秒与 60 秒末图的 RGB 像素完全相同。同应用跨系统的差异限于底部 Home 指示条。328 有条款页脚，342 没有。
- 四次 a 的最终截图均为欢迎页上的系统通知权限提示，未选择。b、f 均为未登录界面，342 的 16.4 b 显示分开的邮件与电话入口，328 的 16.4 f 显示黑色底栏和关闭按钮。未推断布局变化的原因。a、b、f 的 wait / dump_at 秒数分别为 236 / 230、260 / 251、200 / 194。
- 16 份 images.txt 均看到 CGF、XPLAT 和 libGPTCompat16，未看到 EXP 或 FIN。后两件经过重打、回读与静态解析，未证明 dyld 实际加载或使用。FIN 还依赖 CGF、XPLAT、EXP、LinkKit 等应用框架，本轮独立宿主不引入应用文件。

### 342 欢迎页页脚

静态复核指向应用自身增加的显示条件。两版原始 ChatGPT.framework 都有 LoginDisclosureFooter。342 的该视图 body 通过 `+0x22c9eb0` 引用 `+0xb7280a0` 的文案。342 新增 `showsLoginDisclosureFooter`，`+0xb723460` 的开关名为 `chatgpt-ios-show-login-disclosure-footer`，初始化 `+0x2242fa0` 写入的默认值为 false。328 不含这个开关。342 在 `+0x22c7534` 附近检查页面变体。变体值为 1 时隐藏页脚，其他情况下取内容结构的 `+0x21` 字节，在 `+0x22c75b4` 写入按钮区的 includesDisclosureFooter。该位不为 1 时，`+0x22c9990…0x22c99cc` 构造 Optional.none。328 对应分支在 `+0x1ce0494` 直接取 true。

一次独立参考运行 51935623388 使用 `ref.yml`、iOS 18.6 和 `script=bare`，只做模拟器平台适配与签名。未注入自动化库或兼容库，refprep.txt 各映像均为 weakened=[]。进程存活，但第 5 至 60 秒的 12 张截图均为 “Something went wrong”，不能据此验证欢迎页。按静态条件，342 缺页脚符合原应用默认分支，不强制补画。未观察运行时开关实际值，也不能推断其他 Markdown 渲染正常。

## 已知降级与边界

- 16 次应用日志均记录四个图表视图换为占位，六个 Metal 3.2 效果库超出支持范围。未实测这些功能的最终体验。16 上 Vision 前景分割回退为空，部分文本、工具调色板和无障碍效果有限。
- 16.2 用旧接口处理滚动回弹和安全区，部分安全区按完整处理。部分弹层、菜单交互采用系统默认，圆形按钮边框回退胶囊，固定宽橡皮使用默认宽度。StoreKit 周期构造依赖已核实的字段布局，不符时会终止。
- 替代 PurchaseIntents 序列不发送事件，offer 为 nil，billingIssue 仅作本地比较，前台交接请求抛出 CancellationError。这些替代在较新系统也生效。没有模拟交易或授权。
- 保留 JOB A 的弱空策略，包括 342 新增的 154 个名称。无法覆盖全部间接调用。既有 IntentProjection 动态下标仍可能触发断言。未处理评审记录的高版本 Picker 所有权风险和无障碍矩形快照限制。详见 [JOB A 交接](HANDOFF.md#342) 与 [JOB C 交接](HANDOFF_os.md)。

## 两个设备包的制作步骤

由 lead 在本工作树用 PowerShell 7 执行。下列命令将两版的补丁分别写入忽略目录 `.ci/local/chatgpt328` 和 `.ci/local/chatgpt342`。未打包的输入只读，输出目录在仓库和原包之外。标签暂取 s14，如目录或目标文件已被使用，请指定新的标签。要求 PATH 中的 `python` 是 Python 3，当前环境可使用下方路径。

两版使用相同的五个键和相对路径，逐件传给 `tools/patch_bin.py`。不能互换两版的补丁或报告，也不能沿用 s13 的补丁。

| 键 | 相对 ChatGPT.app 的原始路径 | 补丁名 |
|---|---|---|
| MAIN | ChatGPT | MAIN.patched |
| CGF | Frameworks/ChatGPT.framework/ChatGPT | CGF.patched |
| XPLAT | Frameworks/OpenAIXPlat.framework/OpenAIXPlat | XPLAT.patched |
| EXP | Frameworks/ExperianIDVerifySDK.framework/ExperianIDVerifySDK | EXP.patched |
| FIN | Frameworks/ChatGPTFinanceExperianImplementation.framework/ChatGPTFinanceExperianImplementation | FIN.patched |

```powershell
# pwsh.exe 7
$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath 'D:\AI\chatgpt\wt_int'
$env:PATH = "$HOME\.cache\codex-runtimes\codex-primary-runtime\dependencies\python;$env:PATH"
$tag = 's14'
$dl = (Resolve-Path '.ci/results/int022_build/gptcompat16/iphoneos').Path
$payloads = [ordered]@{
    chatgpt328 = 'D:\AI\chatgpt\new\x\Payload'
    chatgpt342 = 'D:\AI\chatgpt\v342\x\Payload'
}
foreach ($app in $payloads.Keys) {
    $src = $payloads[$app]
    $bundle = Join-Path $src 'ChatGPT.app'
    $data = "apps/$app/data"
    $out = Join-Path $PWD ".ci/local/$app"
    New-Item -ItemType Directory -Force -Path $out | Out-Null
    $cfg = python -I tools/app_profile.py --app $app --json | ConvertFrom-Json
    if ($LASTEXITCODE -or !$cfg) { throw "Profile $app" }
    python -I tools/compat_plist.py --app $app --check "$bundle/Info.plist"
    if ($LASTEXITCODE) { throw "Source $app" }
    foreach ($pair in $cfg.BINARIES -split '\s+') {
        $key, $relative = $pair -split '=', 2
        python tools/patch_bin.py "$bundle/$relative" "$out/$key.patched" `
            "$data/genuine_$key.tsv" "$data/relocated_$key.tsv" --report "$out/report_$key.txt"
        if ($LASTEXITCODE) { throw "patch_bin $app $key" }
    }
    python -I tools/verify_package.py --app $app --bundle $bundle --patched $out --compat $dl
    if ($LASTEXITCODE) { throw "Preflight $app" }
}
./tools/make_ipa.ps1 -App chatgpt328 -Tag $tag -Src $payloads.chatgpt328 -Patched "$PWD/.ci/local/chatgpt328" -Dl $dl -OutDir 'D:\AI\chatgpt'
./tools/make_ipa.ps1 -App chatgpt342 -Tag $tag -Src $payloads.chatgpt342 -Patched "$PWD/.ci/local/chatgpt342" -Dl $dl -OutDir 'D:\AI\chatgpt'
```

只取 **51936974040** 的 `libGPTCompat16.dylib`、`libswiftObservation.dylib`、`libswiftSynchronization.dylib`，排除 pass0 和模拟器库。本地每版五个补丁和三个库的校验表位于 `.ci/local/<app>/inputs-51936974040.sha256`。三库 SHA-256 按上述顺序为

```text
4cc1e2db328dcf689249d5842680e994b70299ad2a0d8273e7973eef200d1246  libGPTCompat16.dylib
59746f7b69d61f63cdf67da91a82f06d82373d07040df0d9fd40ff4774a509e1  libswiftObservation.dylib
8aa5992cdca3094a5a139686894b7ffbcfe62bc42db5a7855b90f9c350731f7a  libswiftSynchronization.dylib
```

`make_ipa.ps1` 在创建暂存目录前重做上述预检。显式指定 Src 或 Patched 必须同时指定 Dl。预检按当前原包及配置重打后逐字节比对每一件，核实设备平台、安装名、绝对值、各自提供库的强绑定和原强改弱项。实测接受 328 的 1,534 处与 342 的 1,616 处必需绑定，拒绝错版 MAIN、旧库、缺少 Dl 的调用。PowerShell 7 语法检查通过。脚本排除 PlugIns、Extensions、Watch 和 `*.imports.txt`。预期输出为 `D:\AI\chatgpt\ChatGPT_1.2026.328_ios16compat_s14.ipa` 与 `D:\AI\chatgpt\ChatGPT_1.2026.342_ios16compat_s14.ipa`，本次未制作 IPA。
