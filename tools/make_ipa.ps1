# Assemble the iOS 16 test IPA: decrypted 1.2026.x payload + patched Mach-Os + shipped back-fill dylibs.
param(
  [string]$Src = 'D:\AI\chatgpt\new\x\Payload',
  [string]$Patched = 'D:\AI\chatgpt\compat16\out',
  [string]$Dl = 'D:\AI\chatgpt\compat16\dl',
  [string]$Tag = 's1',
  [string]$OutDir = 'D:\AI\chatgpt'
)
$ErrorActionPreference = 'Stop'
$map = [ordered]@{
  MAIN  = 'ChatGPT'
  CGF   = 'Frameworks\ChatGPT.framework\ChatGPT'
  XPLAT = 'Frameworks\OpenAIXPlat.framework\OpenAIXPlat'
  EXP   = 'Frameworks\ExperianIDVerifySDK.framework\ExperianIDVerifySDK'
  FIN   = 'Frameworks\ChatGPTFinanceExperianImplementation.framework\ChatGPTFinanceExperianImplementation'
}
$work = Join-Path $OutDir "build_$Tag"
if (Test-Path $work) { Remove-Item $work -Recurse -Force }
New-Item -ItemType Directory -Force $work | Out-Null
Copy-Item $Src (Join-Path $work 'Payload') -Recurse
$app = (Get-ChildItem (Join-Path $work 'Payload') -Directory | Select-Object -First 1).FullName
Get-ChildItem $app -Recurse -Filter '*.imports.txt' | Remove-Item -Force
foreach ($d in 'PlugIns', 'Extensions') { Remove-Item (Join-Path $app $d) -Recurse -Force -ErrorAction SilentlyContinue }
foreach ($k in $map.Keys) { Copy-Item (Join-Path $Patched "$k.patched") (Join-Path $app $map[$k]) -Force }
foreach ($l in 'libGPTCompat16.dylib', 'libswiftObservation.dylib', 'libswiftSynchronization.dylib') {
  Copy-Item (Join-Path $Dl $l) (Join-Path $app "Frameworks\$l") -Force
}
$plists = @(Join-Path $app 'Info.plist') + (Get-ChildItem (Join-Path $app 'Frameworks') -Directory | ForEach-Object { Join-Path $_.FullName 'Info.plist' } | Where-Object { Test-Path $_ })
python -I -c @"
import plistlib,sys
for p in sys.argv[1:]:
    raw=open(p,'rb').read(); fmt=plistlib.FMT_BINARY if raw.startswith(b'bplist') else plistlib.FMT_XML
    d=plistlib.loads(raw)
    if d.get('MinimumOSVersion') and float(d['MinimumOSVersion'].split('.')[0]) > 16:
        d['MinimumOSVersion']='16.0'; open(p,'wb').write(plistlib.dumps(d,fmt=fmt)); print('MinimumOSVersion=16.0', p.split('Payload')[-1])
"@ @plists
$ipa = Join-Path $OutDir "ChatGPT_1.2026.328_ios16compat_$Tag.ipa"
if (Test-Path $ipa) { Remove-Item $ipa -Force }
python -I -c @"
import os,sys,zipfile
w,out=sys.argv[1],sys.argv[2]
with zipfile.ZipFile(out,'w',zipfile.ZIP_DEFLATED) as z:
    for r,_,fs in os.walk(os.path.join(w,'Payload')):
        for f in fs:
            full=os.path.join(r,f); z.write(full, os.path.relpath(full,w).replace(os.sep,'/'))
print(out, round(os.path.getsize(out)/1048576,1),'MB')
"@ $work $ipa
