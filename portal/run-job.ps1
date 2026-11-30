# Runs terraform for one request. Started hidden by server.ps1, inherits the secrets in its environment.
param([string]$Repo, [string]$EnvName, [string]$Dir)
$ErrorActionPreference = 'Continue'
$log = Join-Path $Dir 'log.txt'; $status = Join-Path $Dir 'status.txt'
function L($t) { Add-Content -Path $log -Value $t }
$chdir = '-chdir=' + (Join-Path $Repo "environments\$EnvName")
L ('=== run started ' + (Get-Date -Format s) + ' ===')
$ok = $true
foreach ($step in @(@('init','-input=false','-no-color'), @('plan','-input=false','-no-color','-out=tfplan'), @('apply','-input=false','-no-color','tfplan'))) {
  L ('$ terraform ' + ($step -join ' '))
  & terraform $chdir @step 2>&1 | ForEach-Object { L $_.ToString() }
  if ($LASTEXITCODE -ne 0) { $ok = $false; break }
}
if ($ok) { & terraform $chdir output -json vms 2>$null | Set-Content -Path (Join-Path $Dir 'output.json') }
Set-Content -Path $status -Value $(if ($ok) { 'success' } else { 'failed' })
L ('=== run finished: ' + $(if ($ok) { 'success' } else { 'failed' }) + ' ===')
