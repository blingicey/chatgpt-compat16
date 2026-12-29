# Claude 1.261223.19 设备包操作

用 PowerShell 7 在工作树根目录运行，需要 Python 3。三份 iphoneos 库必须来自同一次 `build.yml`（`app=claude`，`platform=iphoneos`），且该构建的提交之后 shim、vendor、apps 和 tools/patch_bin.py 没有再改。主程序、两个桥接框架和 LinkKit 每次都从 claude-1.261223.19 的原始 Payload 重打，与 `apps/claude/data/report_*.txt` 逐行比对。见 [JOB L 交接](../HANDOFF_claude.md)和[头部限制](../HANDOFF_hdr.md)。

主清单的 **MinimumOSVersion 必须为 16.0**。两个桥接框架保持 16.0，LinkKit 保持 15.0。MAIN 使用 profile 下的 pack_MAIN.tsv 和 decoder_MAIN.tsv，保留原有的 16 项强导入改绑和 ActivityKit 的两个系统框架搜索路径。70 个必需的系统框架改由搜索路径 `@rpath/…` 指名，省出命令区的位置；弱引用的框架保持全路径。含 32 字节 mach_header_64 共 **145 条命令、14,896 字节**，距上限 16,384 字节余 **1,488 字节**，留给重签工具加载自己的库。iOS 16 遇到超过上限的主程序会直接拒绝启动，不留崩溃报告。

## 输入与命令

```powershell
$ErrorActionPreference = 'Stop'
$run = '<设备构建编号>'; $commit = '<该构建的提交>'; $tag = '<包号，如 c8>'
$request = "D:\AI\chatgpt\dev_logs\dev_$run"
if (Test-Path -LiteralPath $request) { throw 'Remove the old download first' }
gh run download $run -R blingicey/chatgpt-compat16 -D $request
if ($LASTEXITCODE) { throw 'Download failed' }
$receipt = gh run view $run -R blingicey/chatgpt-compat16 --json status,conclusion,headSha | ConvertFrom-Json
if ($receipt.status -ne 'completed' -or $receipt.conclusion -ne 'success' -or $receipt.headSha -notlike "$commit*") {
    throw 'Unexpected device build'
}
$changed = git diff --name-only $receipt.headSha HEAD -- shim vendor apps tools/patch_bin.py
if ($LASTEXITCODE -or $changed) { throw 'The library is older than the source, or its commit is not here' }
$src = 'D:\AI\claudeios\x\Payload'
$dl = "$request/gptcompat16/iphoneos"
$dest = ".ci/local/$tag-$(Get-Date -Format yyyyMMddHHmmssfff)"
$data = 'apps/claude/data'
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
if ($LASTEXITCODE -or (Get-Item -LiteralPath "$dl/missing_exports.txt").Length -or
    (Select-String -Path "$dl/stubs.s" -Pattern '^\s*\.globl\s' -Quiet)) { throw 'Review device library' }
New-Item -ItemType Directory -Path $dest | Out-Null
foreach ($pair in $cfg.BINARIES -split '\s+') {
    $k, $path = $pair -split '=', 2
    python tools/patch_bin.py "$bundle/$path" "$dest/$k.patched" "$data/genuine_$k.tsv" "$data/relocated_$k.tsv" --report "$dest/report_$k.txt"
    if ($LASTEXITCODE) { throw "Patch failed for $k" }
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

若 Python 未加入 PATH，本工作站可在当前 PowerShell 进程中先执行 `$env:Path = 'C:\Program Files\Datasolution\KoreaPlus Statistics\Statistics\28\Python3;' + $env:Path`。输出为 `D:\AI\claudeios\Claude_1.261223.19_ios16compat_<包号>.ipa`。已有文件不会覆盖。

`tools/program_header.py` 应输出 `MH_EXECUTE: 145 commands, 14896/16384 bytes`（须至少留 1,024 字节给重签工具加载自己的库，否则停止）。`make_ipa.ps1` 在压缩前对暂存包内的主程序再做同一检查，超过 16,384 字节即停止。设备安装流程如重签，需对最终主程序再次运行 `python -I tools/program_header.py <主程序路径> --signed`（只查 16,384 字节的上限，余量可以已被用掉），并独立核验签名和权限。解压核验成包的 `Payload/Claude.app/Info.plist` 时，确认 `MinimumOSVersion` 为 `16.0`，`GPTCompat16Build` 以包号开头。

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

命令块在打包前检查三库的共享导出、342 回归、Claude 的分类清单、补丁报告、MAIN 头部和参数包引用；verify_package.py 从原件独立重打映像，解析全部必需的兼容绑定，并确认包内没有框架与改名的系统框架重名。最终签名、设备安装、真实登录和登录后的会话不在这些检查之内。各版模拟器证据及限制见 [JOB L 交接](../HANDOFF_claude.md)。
