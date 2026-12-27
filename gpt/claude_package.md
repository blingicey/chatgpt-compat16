# Claude 1.261223.19 设备包操作 · c4

由 lead 使用 PowerShell 7 在工作树根目录运行，PATH 须含 Python 3。详见 [JOB K 交接](../HANDOFF_claude.md)和[头部限制](../HANDOFF_hdr.md)。打包按本页的单次构建取三库，四个映像都从原始 Payload 生成。c4 的四映像与 c3 逐字节一致，设备库请全部使用下列构建。

**主清单 MinimumOSVersion 为 16.0。** 两个桥接框架保持 16.0，LinkKit 保持 15.0。仅 MAIN 同时读取 pack_MAIN.tsv 和 decoder_MAIN.tsv，须保留在 profile 数据目录。使用原件 claude-1.261223.19 的 orig.ipa 解压目录和 cl015_build 的 **iphoneos** 构建 52076259960（d9ada89）。本页 SHA-256 均为重签前的值。

本轮保留 c3 的 16 项强导入改绑和 ActivityKit 的两个系统框架搜索路径。没有新增加载命令。头部含 32 字节 mach_header_64，共 **145 条命令、16,344 字节**，距 16,384 字节上限还剩 **40 字节**。gpt/verify_hdr.py 的逐字节比对限定于旧版 c1b。

## 输入与命令

```powershell
$ErrorActionPreference = 'Stop'
$request = 'D:\AI\chatgpt\wt_gptc\.ci\results\cl015_build'
$receipt = Get-Content -Raw -LiteralPath "$request/status.json" | ConvertFrom-Json
if ($receipt.state -ne 'completed' -or $receipt.run_id -ne 52076259960 -or $receipt.conclusion -ne 'success' -or $receipt.commit -ne 'd9ada89') {
    throw 'Unexpected device build'
}
$tag = 'c4'
$src = 'D:\AI\claudeios\x\Payload'
$dl = "$request/gptcompat16/iphoneos"
$dest = ".ci/local/$tag-$(Get-Date -Format yyyyMMddHHmmss)"
$data = 'apps/claude/data'
$hashes = @{
    'libGPTCompat16.dylib' = 'D661DBD92D9A709F7D4CE5F93956C938F055793894520DB741EC1A0C0038652E'
    'libswiftObservation.dylib' = '1206A4C0787B9E83B20476B021677896BB93AE849642D891BD8D28AC44E13DE0'
    'libswiftSynchronization.dylib' = 'E63D72C0DC40D73E9E0D3E742F1ACEA300DA436B30FC8A9ECD6186E019FF1DB0'
}
foreach ($name in $hashes.Keys) {
    if ((Get-FileHash -LiteralPath "$dl/$name" -Algorithm SHA256).Hash -ne $hashes[$name]) { throw "Wrong library $name" }
}
$patchedHashes = @{
    MAIN = '463D68A60DE82D25CDEC80C54217C877DC0BE865E2931BC17DC0CC6C91C0023B'
    GMAPS = 'E1712709701296781603247FA307D23ED512485BAD93BB61EBB2793B2F3DCF26'
    BRIDGE = '262AA6E4BADFBF745AEA9474906242969D83B40831DC920A14FDF6C70B95673E'
    LINK = 'F54FE38AE7A0A8DE976C4E3E994EE94DDB2B41A4AD2C33E0BECA13D25590ED2F'
}
$env:APP = 'claude'
$cfg = python -I tools/app_profile.py --app claude --json | ConvertFrom-Json
if ($LASTEXITCODE -or !$cfg) { throw 'Profile error' }
$bundle = Join-Path $src $cfg.BUNDLE
python -I tools/compat_plist.py --app claude --check "$bundle/Info.plist"
if ($LASTEXITCODE) { throw 'Unexpected source' }
if ((Get-FileHash -LiteralPath "$bundle/Claude" -Algorithm SHA256).Hash -ne 'D4D1005E6D728CED1BA33488352183722907A897ED2AA55AF9D501449BF51C98') {
    throw 'Wrong original MAIN'
}
python gpt/check_exports.py $dl
if ($LASTEXITCODE) { throw 'Shared profile regression' }
python gpt/check_342.py $dl
if ($LASTEXITCODE) { throw '342 regression' }
python gpt/verify_claude.py --device $dl
if ($LASTEXITCODE -or (Get-Item -LiteralPath "$dl/missing_exports.txt").Length) { throw 'Review device library' }
New-Item -ItemType Directory -Path $dest | Out-Null
foreach ($pair in $cfg.BINARIES -split '\s+') {
    $k, $path = $pair -split '=', 2
    python tools/patch_bin.py "$bundle/$path" "$dest/$k.patched" "$data/genuine_$k.tsv" "$data/relocated_$k.tsv" --report "$dest/report_$k.txt"
    if ($LASTEXITCODE) { throw "Patch failed for $k" }
    if ((Get-FileHash -LiteralPath "$dest/$k.patched" -Algorithm SHA256).Hash -ne $patchedHashes[$k]) {
        throw "Wrong c4 image $k"
    }
    if (Compare-Object (Get-Content "$data/report_$k.txt") (Get-Content "$dest/report_$k.txt") -SyncWindow 0 -CaseSensitive) {
        throw "Report differs for $k"
    }
}
python -I tools/program_header.py "$dest/MAIN.patched"
if ($LASTEXITCODE) { throw 'Invalid main executable header' }
python gpt/verify_claude.py --main "$dest/MAIN.patched"
if ($LASTEXITCODE) { throw 'Check the pinned pack and decoder layouts' }
python -I tools/verify_package.py --app claude --bundle $bundle --patched $dest --compat $dl
if ($LASTEXITCODE) { throw 'Package input verification failed' }
# The lead runs the packaging command below.
./tools/make_ipa.ps1 -App claude -Src $src -Patched $dest -Dl $dl -Tag $tag -OutDir 'D:\AI\claudeios'
```

若 Python 未加入 PATH，本工作站可在当前 PowerShell 进程中先执行 `$env:Path = 'C:\Program Files\Datasolution\KoreaPlus Statistics\Statistics\28\Python3;' + $env:Path`。示例输出为 `D:\AI\claudeios\Claude_1.261223.19_ios16compat_c4.ipa`。已有文件不会覆盖。

哈希均为 SHA-256，对应重签前的文件。`tools/program_header.py` 应输出 `MH_EXECUTE: 145 commands, 16344/16384 bytes`。`make_ipa.ps1` 在压缩前对暂存包内的主程序再做同一检查，超过 16,384 字节即停止。设备安装流程如重签，需对最终主程序再次运行 `python -I tools/program_header.py <主程序路径>`，并独立核验签名和权限。打包后请确认 `Payload/Claude.app/Info.plist` 的 `MinimumOSVersion` 为 `16.0`。

## 复核清单

| 键 | Claude.app 内路径 | Mach-O minos / Info.plist MinimumOSVersion |
|---|---|---|
| MAIN | Claude | 16.0 / **16.0** |
| GMAPS | Frameworks/ClaudeGoogleMapsBridge.framework/ClaudeGoogleMapsBridge | 16.0 / 16.0 |
| BRIDGE | Frameworks/ClaudeLinkKitBridge.framework/ClaudeLinkKitBridge | 16.0 / 16.0 |
| LINK | Frameworks/LinkKit.framework/LinkKit | 15.0 / 15.0 |

- Frameworks 另放 `libGPTCompat16.dylib`、`libswiftObservation.dylib` 和 `libswiftSynchronization.dylib`，不含 pass0。剔除 Sentry.framework 空壳、Watch、PlugIns、Extensions、扫描产生的 *.imports.txt。失去手表应用、系统分享扩展、通知内容和服务扩展、两套 widget、对应控件与实时活动以及 widgetHelper 扩展注册。
- 主 Info.plist 和 37 份主包本地化 InfoPlist.strings 将 NSCalendarsFullAccessUsageDescription、NSRemindersFullAccessUsageDescription 原文分别补到 NSCalendarsUsageDescription、NSRemindersUsageDescription。保留原键及已有旧键，保留 URL、场景、后台模式和文件共享策略。设备主清单另记 GPTCompat16Build，三个已有 Observation 开关 GPTCompat16ObsDyn、GPTCompat16ObsUnmask、GPTCompat16ObsPump 缺省为 true。
- 不扩展 entitlements。替换映像后原签名已失效，make_ipa.ps1 不重签。沿用项目设备安装流程，核对最终签名是否保留原包的 com.apple.security.application-groups 及对应共享容器访问。保留原包 bundle ID、CFBundleURLTypes 的 scheme 注册和原来的 GIDClientID。比较原有 Apple 登录、关联域名、钥匙串访问组与最终签名及描述文件。模拟器欢迎页不能验证这些能力。

## 核验范围

上述打包命令之前的检查包括三个库文件的摘要、共享导出、342、Claude 1,906 行分类和 1,848 个独立名称（F/A/D 分别 822/33/633）、四个补丁报告和摘要、主程序头、28 个参数包引用及 JSONDecoder 覆写。设备构建检查 1,221 个函数及异步目标，缺失导出和陷阱桩均为 0。verify_package.py 从原件独立重打四个映像并比对，已解析 1,361 个必需兼容绑定。本地在隔离目录加载同一设备构建的链接别名、导出、桩清单和主库，79 项 Python 测试全部通过。未执行 make_ipa.ps1 实包步骤，未验证真机安装、签名或登录。各版模拟器实测与限制见 [JOB K 交接](../HANDOFF_claude.md)。
