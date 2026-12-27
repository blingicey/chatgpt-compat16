# Claude 1.261223.19 设备包操作 · c2

由 lead 在本工作树执行。改动、证据和逐项处置见 [JOB I 交接](../HANDOFF_claude.md)。头部预算规则来自 [H2 交接](../HANDOFF_hdr.md)。下列命令从工作树根目录运行，PowerShell 7 的 PATH 需含 Python 3。步骤不联网，不改原包，不写仓库内的 IPA。导出检查通过仍需另看应用进程和回归记录。

**验证下限为 iOS 16.2，包内主 Info.plist 的 `MinimumOSVersion` 应为 `16.2`。** `tools/compat_plist.py` 在打包时只对 Claude 的主清单写入 16.2，两个框架清单保持 16.0，LinkKit 保持 15.0。Mach-O 的 minos 仍为 16.0，不表示支持 16.0 或 16.1。16.0/16.1 由 wip/int 的下限工作完成后另出构建。仅 MAIN 同时读取 `pack_MAIN.tsv` 和 `decoder_MAIN.tsv`，两个表都应留在原位置。

## 输入与命令

使用未打补丁的 `claude-1.261223.19` 对应 `orig.ipa` 的解压目录。只读使用 `cj009_build` 的 **iphoneos** 构建 52022527275（d535cb9）。MAIN 预期为 **143 条命令、16,256 字节**（含 32 字节头），距 16,384 字节上限 128 字节。与 c1b 相比，c2 的 MAIN 多了 ClaudeAskCard 三处按钮补丁、0x7580 的第二个空参数包缓存和六个 URL 组件取值导入的改绑，加载命令不变。`gpt/verify_hdr.py` 逐字节对照 c1，只适用于 c1b，不用于 c2。不要混用不同 run 的库，每次用不同的 `$tag`。

```powershell
$ErrorActionPreference = 'Stop'
$request = 'D:\AI\chatgpt\wt_gptc\.ci\results\cj009_build'
$receipt = Get-Content -Raw -LiteralPath "$request/status.json" | ConvertFrom-Json
if ($receipt.run_id -ne 52022527275 -or $receipt.conclusion -ne 'success' -or $receipt.commit -ne 'd535cb9') {
    throw 'Unexpected device build'
}
$tag = 'c2'
$src = 'D:\AI\claudeios\x\Payload'
$dl = "$request/gptcompat16/iphoneos"
$dest = ".ci/local/$tag-$(Get-Date -Format yyyyMMddHHmmss)"
$data = 'apps/claude/data'
$hashes = @{
    'libGPTCompat16.dylib' = '0177411D5E47EEE2AD11B2CC18BE7A059141DDBF848080A1EC29B38DE520198D'
    'libswiftObservation.dylib' = '575BB69E9D8100F38CA93A9153535D7AFD37291D98444E7B4D783E972E6B5EEE'
    'libswiftSynchronization.dylib' = 'E8EE58EFA28C0BF57C0A033A18760B7AE837BDE763F69D3C0C14FC31A8F40067'
}
foreach ($name in $hashes.Keys) {
    if ((Get-FileHash -LiteralPath "$dl/$name" -Algorithm SHA256).Hash -ne $hashes[$name]) { throw "Wrong library $name" }
}
$patchedHashes = @{
    MAIN = '353FD61E1A6F8385BBCC8B784D007E8CD360A53AED9E72BA67F61998271D04D2'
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
python gpt/verify_claude.py --device $dl
if ($LASTEXITCODE -or (Get-Item -LiteralPath "$dl/missing_exports.txt").Length) { throw 'Review device library' }
New-Item -ItemType Directory -Path $dest | Out-Null
foreach ($pair in $cfg.BINARIES -split '\s+') {
    $k, $path = $pair -split '=', 2
    python tools/patch_bin.py "$bundle/$path" "$dest/$k.patched" "$data/genuine_$k.tsv" "$data/relocated_$k.tsv" --report "$dest/report_$k.txt"
    if ($LASTEXITCODE) { throw "Patch failed for $k" }
    if ((Get-FileHash -LiteralPath "$dest/$k.patched" -Algorithm SHA256).Hash -ne $patchedHashes[$k]) {
        throw "Wrong c2 image $k"
    }
    if (Compare-Object (Get-Content "$data/report_$k.txt") (Get-Content "$dest/report_$k.txt") -SyncWindow 0 -CaseSensitive) {
        throw "Report differs for $k"
    }
}
python -I tools/program_header.py "$dest/MAIN.patched"
if ($LASTEXITCODE) { throw 'Invalid main executable header' }
python gpt/verify_claude.py --main "$dest/MAIN.patched"
if ($LASTEXITCODE) { throw 'Check the pinned pack and decoder layouts' }
./tools/make_ipa.ps1 -App claude -Src $src -Patched $dest -Dl $dl -Tag $tag -OutDir 'D:\AI\claudeios'
```

若 Python 未加入 PATH，本工作站可在当前 PowerShell 进程中先执行 `$env:Path = 'C:\Program Files\Datasolution\KoreaPlus Statistics\Statistics\28\Python3;' + $env:Path`。示例输出为 `D:\AI\claudeios\Claude_1.261223.19_ios16compat_c2.ipa`。已有文件不会覆盖。

哈希均为 SHA-256，对应重签前的文件。`tools/program_header.py` 应输出 `MH_EXECUTE: 143 commands, 16256/16384 bytes`。`make_ipa.ps1` 在压缩前对暂存包内的主程序再做同一检查，超过 16,384 字节即停止。设备安装流程如重签，需对最终主程序再次运行 `python -I tools/program_header.py <主程序路径>`，并独立核验签名和权限。打包后请确认 `Payload/Claude.app/Info.plist` 的 `MinimumOSVersion` 为 `16.2`。

## 复核清单

| 键 | Claude.app 内路径 | Mach-O minos / Info.plist MinimumOSVersion |
|---|---|---|
| MAIN | Claude | 16.0 / **16.2** |
| GMAPS | Frameworks/ClaudeGoogleMapsBridge.framework/ClaudeGoogleMapsBridge | 16.0 / 16.0 |
| BRIDGE | Frameworks/ClaudeLinkKitBridge.framework/ClaudeLinkKitBridge | 16.0 / 16.0 |
| LINK | Frameworks/LinkKit.framework/LinkKit | 15.0 / 15.0 |

- Frameworks 另放 `libGPTCompat16.dylib`、`libswiftObservation.dylib` 和 `libswiftSynchronization.dylib`，不含 pass0。剔除 Sentry.framework 空壳、Watch、PlugIns、Extensions、扫描产生的 *.imports.txt。失去手表应用、系统分享扩展、通知内容和服务扩展、两套 widget、对应控件与实时活动以及 widgetHelper 扩展注册。
- 主 Info.plist 和 37 份主包本地化 InfoPlist.strings 将 NSCalendarsFullAccessUsageDescription、NSRemindersFullAccessUsageDescription 原文分别补到 NSCalendarsUsageDescription、NSRemindersUsageDescription。保留原键及已有旧键，保留 URL、场景、后台模式和文件共享策略。设备主清单另记 GPTCompat16Build，三个已有 Observation 开关 GPTCompat16ObsDyn、GPTCompat16ObsUnmask、GPTCompat16ObsPump 缺省为 true。
- 不扩展 entitlements。替换映像后原签名已失效，make_ipa.ps1 不重签。沿用项目设备安装流程，核对最终签名是否保留原包的 com.apple.security.application-groups 及对应共享容器访问。保留原包 bundle ID、CFBundleURLTypes 的 scheme 注册和原来的 GIDClientID。比较原有 Apple 登录、关联域名、钥匙串访问组与最终签名及描述文件。模拟器欢迎页不能验证这些能力。

## 核验范围

本机已用 cj009_build 的三库和本工作树执行到 make_ipa.ps1 之前的全部步骤：三库摘要、导出检查（failures 0）、verify_claude.py（1,890 行、1,832 个名称，F/A/D 为 817/31/624，缺失 0）、四份补丁报告逐行一致、四个补丁映像摘要与上表一致、主程序头 143 条 / 16,256 字节、28 处参数包与 JSONDecoder 复核。未执行 make_ipa.ps1 实包命令，未验证设备签名或安装。离线单测用 `python -m unittest` 运行 gpt/test_*.py：62 项，59 项通过，3 项因缺少本地 build 目录或链接别名清单跳过。其中 test_claude_package 检查 Claude 主清单的 `MinimumOSVersion` 为 16.2，test_hdr 检查头部预算。
