#requires -Version 7.0
# Assemble an iOS 16 test IPA for APP. -Src points to the extracted Payload directory.
param(
  [string]$Src = 'D:\AI\chatgpt\new\x\Payload',
  [string]$Patched = 'D:\AI\chatgpt\compat16\out',
  [string]$Dl = 'D:\AI\chatgpt\compat16\dl',
  [ValidatePattern('^[a-zA-Z0-9_.-]+$')][string]$Tag = 's1',
  [ValidatePattern('^\d{4}-\d{2}-\d{2}$')][string]$BuildDate = (Get-Date -Format 'yyyy-MM-dd'),
  [string]$OutDir = 'D:\AI\chatgpt',
  [string]$App = $(if ($env:APP) { $env:APP } else { 'chatgpt328' })
)
$ErrorActionPreference = 'Stop'
if ($App -ne 'chatgpt328' -and (!$PSBoundParameters.ContainsKey('Src') -or !$PSBoundParameters.ContainsKey('Patched'))) {
  throw 'Specify -Src <Payload>, -Patched <directory> and -Dl <iphoneos directory> for this app'
}
if (($PSBoundParameters.ContainsKey('Src') -or $PSBoundParameters.ContainsKey('Patched')) -and !$PSBoundParameters.ContainsKey('Dl')) {
  throw 'Specify -Dl <iphoneos directory> with explicit -Src or -Patched'
}
$config = python -I (Join-Path $PSScriptRoot 'app_profile.py') --app $App --json | ConvertFrom-Json
if ($LASTEXITCODE -or !$config) { throw "Cannot read app profile $App" }
$plistTool = Join-Path $PSScriptRoot 'compat_plist.py'
$bundle = Join-Path $Src $config.BUNDLE
$version = python -I $plistTool --app $App --check (Join-Path $bundle 'Info.plist')
if ($LASTEXITCODE -or !$version) { throw "Payload does not match $App" }

$OutDir = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($OutDir)
foreach ($root in (Split-Path -Parent $PSScriptRoot), (Convert-Path -LiteralPath $Src)) {
  $relative = [IO.Path]::GetRelativePath($root, $OutDir)
  if (![IO.Path]::IsPathRooted($relative) -and $relative -notmatch '^\.\.([\\/]|$)') {
    throw 'Choose -OutDir outside the repository and source Payload'
  }
}
$ipa = Join-Path $OutDir "$($config.EXE)_${version}_ios16compat_$Tag.ipa"
if (Test-Path -LiteralPath $ipa) { throw "Package already exists: $ipa. Choose another -OutDir or -Tag" }
$map = [ordered]@{}
foreach ($pair in $config.BINARIES -split '\s+') {
  $key, $path = $pair -split '=', 2
  $map[$key] = $path
  Get-Item -LiteralPath (Join-Path $bundle $path), (Join-Path $Patched "$key.patched") | Out-Null
}
$libs = 'libGPTCompat16.dylib', 'libswiftObservation.dylib', 'libswiftSynchronization.dylib'
foreach ($lib in $libs) { Get-Item -LiteralPath (Join-Path $Dl $lib) | Out-Null }
python -I (Join-Path $PSScriptRoot 'verify_package.py') --app $App --bundle $bundle --patched $Patched --compat $Dl
if ($LASTEXITCODE) { throw 'Package input verification failed before staging' }

$work = Join-Path $OutDir "build_$Tag"
if (Test-Path -LiteralPath $work) { $work = Join-Path $OutDir "build_${Tag}_$App" }
if (Test-Path -LiteralPath $work) { throw "Staging directory already exists: $work. Choose another -OutDir or -Tag" }
$staged = Join-Path $work 'Payload' $config.BUNDLE
New-Item -ItemType Directory -Path $staged | Out-Null
Get-ChildItem -LiteralPath $bundle -Force | Where-Object { $_.Name -notin 'PlugIns', 'Extensions', 'Watch', 'Frameworks' } |
  Copy-Item -Destination $staged -Recurse -Force
$frameworks = New-Item -ItemType Directory -Path (Join-Path $staged 'Frameworks')
$omit = $config.OMIT_FRAMEWORKS -split '\s+'
Get-ChildItem -LiteralPath (Join-Path $bundle 'Frameworks') -Force | Where-Object { $_.Name -notin $omit } |
  Copy-Item -Destination $frameworks.FullName -Recurse -Force
Get-ChildItem -LiteralPath $staged -Recurse -Filter '*.imports.txt' | Remove-Item -Force
foreach ($k in $map.Keys) { Copy-Item -LiteralPath (Join-Path $Patched "$k.patched") -Destination (Join-Path $staged $map[$k]) -Force }
foreach ($lib in $libs) {
  Copy-Item -LiteralPath (Join-Path $Dl $lib) -Destination (Join-Path $staged "Frameworks\$lib") -Force
}
foreach ($catalog in $config.SYMBOL_CATALOGS -split '\s+' -ne '') {
  python -I (Join-Path $PSScriptRoot 'flatten_symbols.py') (Join-Path $staged $catalog)
  if ($LASTEXITCODE) { throw "Cannot adapt the symbols of $catalog" }
}
$plists = @(Join-Path $staged 'Info.plist') + (Get-ChildItem -LiteralPath (Join-Path $staged 'Frameworks') -Directory | ForEach-Object { Join-Path $_.FullName 'Info.plist' } | Where-Object { Test-Path -LiteralPath $_ })
python -I $plistTool --app $App '--' $Tag $BuildDate @plists
if ($LASTEXITCODE) { throw 'Staged plist update failed' }
python -I (Join-Path $PSScriptRoot 'program_header.py') (Join-Path $staged $config.EXE)
if ($LASTEXITCODE) { throw 'Invalid staged main executable header' }
python -I -c @"
import os,sys,zipfile
w,out=sys.argv[1],sys.argv[2]
with zipfile.ZipFile(out,'x',zipfile.ZIP_DEFLATED) as z:
    for r,_,fs in os.walk(os.path.join(w,'Payload')):
        for f in fs:
            full=os.path.join(r,f); z.write(full, os.path.relpath(full,w).replace(os.sep,'/'))
print(out, round(os.path.getsize(out)/1048576,1),'MB')
"@ $work $ipa
if ($LASTEXITCODE) { throw 'Packaging failed' }
