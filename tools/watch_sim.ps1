# Wait for the newest sim-run (and its build-compat sibling) and print the result summary.
param([string]$Run)
Set-Location (Split-Path $PSScriptRoot)
function Clean($lines) { $lines | ForEach-Object { ($_ -split "`t")[-1] -replace '^\S+Z ', '' } }
if (-not $Run) { $Run = gh run list -w sim-run -L 1 --json databaseId -q '.[0].databaseId' }
$build = gh run list -w build-compat -L 1 --json databaseId -q '.[0].databaseId'
while ((gh run view $Run --json status -q .status) -ne 'completed') { Start-Sleep 15 }
$c = gh run view $Run --json conclusion -q .conclusion
"sim-run $Run : $c"
$l = gh run view $Run --log 2>$null
if (-not $l) { $l = gh run view $Run --log-failed 2>$null }
$hit = Clean ($l | Select-String -Pattern 'error:|targets \d+|stubs:|missing exports|AMBIGUOUS' | ForEach-Object Line)
$hit | Select-Object -First 25
$i = ($l | Select-String '== summary' | Select-Object -Last 1).LineNumber
if ($i) { Clean $l[($i - 1)..($i + 24)] }
