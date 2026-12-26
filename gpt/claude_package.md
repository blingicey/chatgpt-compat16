# Claude 1.261223.19 设备包操作 · c1b

由 lead 在本工作树执行。头部变更和回归见 [H2 交接](../HANDOFF_hdr.md)，设备库与原验证边界见 [JOB H 交接](../HANDOFF_claude.md)。下列命令从工作树根目录运行，PowerShell 7 的 PATH 需含 Python 3。步骤不联网，不改原包，不写仓库内的 IPA。导出检查通过仍需另看应用进程和回归记录。

**验证下限为 iOS 16.2。** 保留项目的 minos 16.0，并不支持据此向 16.0 或 16.1 部署。使用 H2 补丁与 JOB H 的原三库。JOB E 的部分授权入口只返回错误。仅 MAIN 同时读取 `pack_MAIN.tsv` 和 `decoder_MAIN.tsv`，两个表都应留在原位置。

## 输入与命令

使用未打补丁的 `claude-1.261223.19` 对应 `orig.ipa` 的解压目录。只读使用 `ch007_device` 的 **iphoneos** 构建 51967760093（627e1a1）。三库和三个框架与 c1 逐字节一致。MAIN 预期为 **143 条命令、16,256 字节**（含 32 字节头），距上限 16,384 字节还有 128 字节。禁止沿用 c1 的 148 条命令、16,576 字节主程序。其他 profile 合并后如果重建，需重跑双亲、导出和下限检查，并同步更新构建号和三库摘要。每次用不同的 `$tag`。不要混用不同 run 的库。

```powershell
$ErrorActionPreference = 'Stop'
$request = 'D:\AI\chatgpt\wt_gptc\.ci\results\ch007_device'
$receipt = Get-Content -Raw -LiteralPath "$request/status.json" | ConvertFrom-Json
if ($receipt.run_id -ne 51967760093 -or $receipt.conclusion -ne 'success' -or $receipt.commit -ne '627e1a1') {
    throw 'Unexpected device build'
}
$tag = 'c1b'
$src = 'D:\AI\claudeios\x\Payload'
$dl = "$request/gptcompat16/iphoneos"
$dest = ".ci/local/$tag-$(Get-Date -Format yyyyMMddHHmmss)"
$data = 'apps/claude/data'
$hashes = @{
    'libGPTCompat16.dylib' = 'F93D0A11CA9E711F567FD181D492E405FB8170A7EEC3A54E2AA466AE591AD53D'
    'libswiftObservation.dylib' = '020AF8CFC06BD83717A34FC149436FE4511D0733F0B965EC307CA97641043CB7'
    'libswiftSynchronization.dylib' = 'E8EE58EFA28C0BF57C0A033A18760B7AE837BDE763F69D3C0C14FC31A8F40067'
}
foreach ($name in $hashes.Keys) {
    if ((Get-FileHash -LiteralPath "$dl/$name" -Algorithm SHA256).Hash -ne $hashes[$name]) { throw "Wrong library $name" }
}
$patchedHashes = @{
    MAIN = '98B573341C82569DBF52276C66FE7F3BF977FFA1C4C0EC0DB0DA64D1E483ABF1'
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
        throw "Wrong c1b image $k"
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

若 Python 未加入 PATH，本工作站可在当前 PowerShell 进程中先执行 `$env:Path = 'C:\Program Files\Datasolution\KoreaPlus Statistics\Statistics\28\Python3;' + $env:Path`。示例输出为 `D:\AI\claudeios\Claude_1.261223.19_ios16compat_c1b.ipa`。已有文件不会覆盖。

哈希均为 SHA-256，对应重签前的文件。打包脚本压缩前还会复核暂存包内的主程序。设备安装流程如重签，需对最终主程序再次运行 `python -I tools/program_header.py <主程序路径>`，并独立核验签名和权限。

## 复核清单

| 键 | Claude.app 内路径 | Mach-O 与 Info.plist 最低版本 |
|---|---|---|
| MAIN | Claude | 16.0 |
| GMAPS | Frameworks/ClaudeGoogleMapsBridge.framework/ClaudeGoogleMapsBridge | 16.0 |
| BRIDGE | Frameworks/ClaudeLinkKitBridge.framework/ClaudeLinkKitBridge | 16.0 |
| LINK | Frameworks/LinkKit.framework/LinkKit | 15.0 |

- Frameworks 另放 `libGPTCompat16.dylib`、`libswiftObservation.dylib` 和 `libswiftSynchronization.dylib`，不含 pass0。剔除 Sentry.framework 空壳、Watch、PlugIns、Extensions、扫描产生的 *.imports.txt。失去手表应用、系统分享扩展、通知内容和服务扩展、两套 widget、对应控件与实时活动以及 widgetHelper 扩展注册。
- 主 Info.plist 和 37 份主包本地化 InfoPlist.strings 将 NSCalendarsFullAccessUsageDescription、NSRemindersFullAccessUsageDescription 原文分别补到 NSCalendarsUsageDescription、NSRemindersUsageDescription。保留原键及已有旧键，保留 URL、场景、后台模式和文件共享策略。设备主清单另记 GPTCompat16Build，三个已有 Observation 开关 GPTCompat16ObsDyn、GPTCompat16ObsUnmask、GPTCompat16ObsPump 缺省为 true。
- 不扩展 entitlements。替换映像后原签名已失效，make_ipa.ps1 不重签。沿用项目设备安装流程，核对最终签名是否保留原包的 com.apple.security.application-groups 及对应共享容器访问。模拟器的 SIM_APP_GROUPS 只在测试时从原件复制这一项，不改变设备打包，也不能作为设备签名模板。保留原包 bundle ID、CFBundleURLTypes 的 scheme 注册和原来的 GIDClientID。比较原有 Apple 登录、关联域名、钥匙串访问组与最终签名及描述文件。Google SDK 需要原注册 scheme，邮件链接、原生 Apple 和通行密钥依赖各自的系统能力。模拟器欢迎页不能验证这些能力。

## 核验范围

原主清单只读检查通过，版本为 1.261223.19。四个原始清单和 37 份二进制本地化在内存中验证了上述转换。以合成数据执行设备打包到压缩前和模拟器的解压过滤及清单更新，核对四个文件替换、三库和剔除项。另用 ch007_device 复跑四个原文件的补丁及上方检查，报告逐行一致，28 处参数包名称、六组类型与一致性、四份隔离的泛型描述符、空包协议记录及裁剪后的 JSONDecoder 覆盖表均通过检查。未执行最后的 make_ipa.ps1 实包命令，未验证设备签名或安装。离线用 `python -m unittest gpt.test_claude_package gpt.test_claude_decoder gpt.test_claude_packs gpt.test_profiles gpt.test_plist gpt.test_hdr` 复查清单与配置，原有 328 导出测试另需 build/iphoneos。
