# Request-portal backend. Pure PowerShell 5.1 (built into Windows). Listens on localhost only.
param([string]$Repo = (Join-Path $PSScriptRoot '..\terraform-vsphere'), [int]$Port = 8080)
$ErrorActionPreference = 'Stop'
$Repo = (Resolve-Path $Repo).Path
$Data = Join-Path $PSScriptRoot 'data'
New-Item -ItemType Directory -Force -Path $Data | Out-Null
$Envs = @('dev','test','prod')
$utf8 = New-Object Text.UTF8Encoding($false)

function Out-Json($ctx, [int]$code, $obj) {
  $b = $utf8.GetBytes((ConvertTo-Json -InputObject $obj -Depth 8 -Compress))
  $ctx.Response.StatusCode = $code; $ctx.Response.ContentType = 'application/json'
  $ctx.Response.OutputStream.Write($b, 0, $b.Length); $ctx.Response.Close()
}
function Fail($ctx, $code, $msg) { Out-Json $ctx $code @{ error = $msg } }
function ReqDir($id) { Join-Path $Data $id }
function Load($id) {
  if ($id -notmatch '^REQ\d{12}$') { return $null }
  $p = Join-Path (ReqDir $id) 'request.json'
  if (Test-Path $p) { Get-Content $p -Raw | ConvertFrom-Json }
}
function Save($r) { [IO.File]::WriteAllText((Join-Path (ReqDir $r.id) 'request.json'), (ConvertTo-Json -InputObject $r -Depth 8), $utf8) }
function Status($id) { $s = Join-Path (ReqDir $id) 'status.txt'; if (Test-Path $s) { (Get-Content $s -Raw).Trim() } else { '' } }
function AnyRunning() { foreach ($d in Get-ChildItem $Data -Directory) { if ((Status $d.Name) -eq 'running') { return $true } }; return $false }
function EnvVal($e, $key) {
  $f = Join-Path $Repo "environments\$e\terraform.tfvars"
  if (Test-Path $f) { $m = [regex]::Match((Get-Content $f -Raw), '(?m)^\s*' + $key + '\s*=\s*"([^"]+)"'); if ($m.Success) { return $m.Groups[1].Value } }
  return ''
}
function Out-Raw($ctx, [string]$json) {
  $b = $utf8.GetBytes($json); $ctx.Response.StatusCode = 200; $ctx.Response.ContentType = 'application/json'
  $ctx.Response.OutputStream.Write($b, 0, $b.Length); $ctx.Response.Close()
}
function PendingIps($e) {
  $l = @(); foreach ($d in Get-ChildItem $Data -Directory) { $q = Load $d.Name; if ($q -and $q.approval -eq 'pending' -and $q.ip -and (-not $e -or $q.env -eq $e)) { $l += $q.ip } }
  return $l
}
function EnvDomain($e) {
  $f = Join-Path $Repo "environments\$e\terraform.tfvars"
  if (Test-Path $f) { $m = [regex]::Match((Get-Content $f -Raw), '(?m)^\s*domain\s*=\s*"([^"]+)"'); if ($m.Success) { return $m.Groups[1].Value } }
  return ''
}

function Check($b) {
  if ($Envs -notcontains $b.env) { return 'Unknown environment.' }
  if ($b.vm -notmatch '^[A-Za-z0-9-]{1,63}$') { return 'VM name: letters, digits and hyphens only.' }
  if (@('windows','linux') -notcontains $b.os) { return 'Unknown operating system.' }
  if ($b.os -eq 'windows' -and $b.vm.Length -gt 15) { return 'Windows names are limited to 15 characters.' }
  $n = 0
  if (-not ([int]::TryParse("$($b.cpu)", [ref]$n)) -or $n -lt 1 -or $n -gt 16) { return 'vCPU must be 1 to 16.' }
  if (-not ([int]::TryParse("$($b.mem)", [ref]$n)) -or $n -lt 2 -or $n -gt 128) { return 'Memory must be 2 to 128 GB.' }
  if (-not ([int]::TryParse("$($b.disk)", [ref]$n)) -or $n -lt 60 -or $n -gt 1000) { return 'Disk must be 60 to 1000 GB.' }
  if ("$($b.ip)" -notmatch '^(\d{1,3}\.){3}\d{1,3}$') { return 'Enter a valid IPv4 address.' }
  $gw = EnvVal $b.env 'ipv4_gateway'
  if ($gw -and (($b.ip -split '\.')[0..2] -join '.') -ne (($gw -split '\.')[0..2] -join '.')) { return "IP must be in the $($b.env) subnet ($gw /24)." }
  if ($b.ip -eq $gw) { return 'IP cannot be the gateway.' }
  if (@(PendingIps $b.env) -contains $b.ip) { return 'IP is reserved by another pending request.' }
  if ("$($b.ou)" -notmatch '^[A-Za-z0-9=,._ -]*$') { return 'OU path contains invalid characters.' }
  $envDir = Join-Path $Repo "environments\$($b.env)"
  $txt = ''
  foreach ($f in 'vms.auto.tfvars', 'portal.auto.tfvars.json') { $p = Join-Path $envDir $f; if (Test-Path $p) { $txt += Get-Content $p -Raw } }
  if ($txt -match ('"' + [regex]::Escape($b.ip) + '"')) { return 'IP is already used by a VM in this environment.' }
  if ($txt -match ('"' + [regex]::Escape($b.vm) + '"\s*[=:]')) { return 'A VM with this name already exists in this environment.' }
  return $null
}

function View($r, [int]$from) {
  $dir = ReqDir $r.id; $st = 'Pending approval'
  if ($r.approval -eq 'rejected') { $st = 'Rejected' }
  elseif ($r.approval -eq 'approved') {
    switch (Status $r.id) { 'success' { $st = 'Complete' } 'failed' { $st = 'Failed' } default { $st = 'Running' } }
  }
  $lines = @(); $log = Join-Path $dir 'log.txt'
  if (Test-Path $log) { $lines = @(Get-Content $log | Select-Object -Skip $from) }
  $res = $null; $o = Join-Path $dir 'output.json'
  if ($st -eq 'Complete' -and (Test-Path $o)) {
    $j = Get-Content $o -Raw | ConvertFrom-Json; $v = $j.($r.vm)
    if ($v) { $res = @{ ip = $v.ip; uuid = $v.uuid } }
  }
  if ($st -eq 'Complete' -and -not $res) { $res = @{ ip = $r.ip; uuid = '' } }
  return @{ id = $r.id; state = $st; who = $r.who; env = $r.env; vm = $r.vm; os = $r.os; cpu = $r.cpu; mem = $r.mem; disk = $r.disk
            ou = $r.ou; ip = $r.ip; dj = [bool]$r.dj; domain = $r.domain; created = $r.created; lines = $lines; result = $res }
}

function Invoke-Run($r) {
  $dir = ReqDir $r.id
  Set-Content -Path (Join-Path $dir 'status.txt') -Value 'running'
  $args2 = @('-NoProfile','-ExecutionPolicy','Bypass','-File',"`"$PSScriptRoot\run-job.ps1`"",'-Repo',"`"$Repo`"",'-EnvName',$r.env,'-Dir',"`"$dir`"")
  Start-Process -FilePath powershell.exe -ArgumentList $args2 -WindowStyle Hidden | Out-Null   # inherits secrets from this process
}

function Approve($r) {
  $envDir = Join-Path $Repo "environments\$($r.env)"; $f = Join-Path $envDir 'portal.auto.tfvars.json'
  $entry = [ordered]@{ guest_type = $r.os; num_cpus = [int]$r.cpu; memory_mb = ([int]$r.mem * 1024); os_disk_size_gb = [int]$r.disk
                       join_domain = [bool]$r.dj; networks = [object[]]@([pscustomobject]@{ ipv4_address = $r.ip }); annotation = "$($r.id) requested by $($r.who) via portal" }
  if ($r.ou) { $entry['ou_path'] = $r.ou }
  if (Test-Path $f) { $o = Get-Content $f -Raw | ConvertFrom-Json } else { $o = [pscustomobject]@{ portal_vms = [pscustomobject]@{} } }
  $o.portal_vms | Add-Member -NotePropertyName $r.vm -NotePropertyValue ([pscustomobject]$entry) -Force
  [IO.File]::WriteAllText($f, (ConvertTo-Json -InputObject $o -Depth 8), $utf8)
  $r.approval = 'approved'; Save $r
  Invoke-Run $r
}

function Route($ctx) {
  $m = $ctx.Request.HttpMethod; $seg = $ctx.Request.Url.AbsolutePath.Trim('/').Split('/')
  if ($seg[0] -eq '' -or $seg[0] -eq 'index.html') {
    $b = [IO.File]::ReadAllBytes((Join-Path $PSScriptRoot 'index.html')); $ctx.Response.ContentType = 'text/html; charset=utf-8'
    $ctx.Response.OutputStream.Write($b, 0, $b.Length); $ctx.Response.Close(); return
  }
  if ($seg[0] -ne 'api') { return (Fail $ctx 404 'Not found') }
  if ($seg[1] -eq 'config') {
    $e = @{}; foreach ($x in $Envs) { $e[$x] = @{ domain = (EnvDomain $x); gateway = (EnvVal $x 'ipv4_gateway') } }
    return (Out-Json $ctx 200 @{ user = $env:USERNAME; envs = $e; terraform = [bool](Get-Command terraform -ErrorAction SilentlyContinue) })
  }
  if ($seg[1] -eq 'ips') {
    $en = $ctx.Request.QueryString['env']; if ($Envs -notcontains $en) { return (Fail $ctx 400 'Unknown environment.') }
    $sc = Join-Path $Repo 'scripts\find-free-ip.ps1'
    $out = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $sc -Env $en -Count 8 -Json -Exclude ((PendingIps $en) -join ',') 2>&1 | Out-String
    return (Out-Raw $ctx $out.Trim())
  }
  if ($seg[1] -ne 'requests') { return (Fail $ctx 404 'Not found') }
  if ($seg.Count -eq 2 -and $m -eq 'POST') {
    $b = (New-Object IO.StreamReader($ctx.Request.InputStream, $utf8)).ReadToEnd() | ConvertFrom-Json
    $err = Check $b; if ($err) { return (Fail $ctx 400 $err) }
    $id = 'REQ' + (Get-Date -Format 'yyMMddHHmmss'); New-Item -ItemType Directory -Force -Path (ReqDir $id) | Out-Null
    $r = [pscustomobject]@{ id = $id; created = (Get-Date).ToString('s'); who = $env:USERNAME; env = $b.env; vm = $b.vm; os = $b.os
          cpu = [int]$b.cpu; mem = [int]$b.mem; disk = [int]$b.disk; ip = "$($b.ip)".Trim(); ou = "$($b.ou)".Trim(); dj = [bool]$b.dj; why = "$($b.why)"
          domain = (EnvDomain $b.env); approval = 'pending' }
    Save $r; return (Out-Json $ctx 200 (View $r 0))
  }
  $r = Load $seg[2]; if (-not $r) { return (Fail $ctx 404 'Request not found') }
  if ($seg.Count -eq 3 -and $m -eq 'GET') {
    $from = 0; [void][int]::TryParse($ctx.Request.QueryString['from'], [ref]$from); return (Out-Json $ctx 200 (View $r $from))
  }
  if ($seg.Count -eq 4 -and $m -eq 'POST') {
    switch ($seg[3]) {
      'reject'  { if ($r.approval -ne 'pending') { return (Fail $ctx 409 'Already decided.') }; $r.approval = 'rejected'; Save $r }
      'approve' {
        if ($r.approval -ne 'pending') { return (Fail $ctx 409 'Already decided.') }
        if (AnyRunning) { return (Fail $ctx 409 'Another request is being fulfilled. Try again when it finishes.') }
        Approve $r }
      'retry'   {
        if ((Status $r.id) -ne 'failed') { return (Fail $ctx 409 'Only failed requests can be retried.') }
        if (AnyRunning) { return (Fail $ctx 409 'Another request is being fulfilled.') }
        Invoke-Run $r }
      default   { return (Fail $ctx 404 'Not found') }
    }
    return (Out-Json $ctx 200 (View $r 0))
  }
  Fail $ctx 404 'Not found'
}

$l = New-Object Net.HttpListener; $l.Prefixes.Add("http://localhost:$Port/"); $l.Start()
Write-Host "Portal running at http://localhost:$Port/   (Ctrl+C to stop)  repo: $Repo"
try {
  while ($l.IsListening) {
    $t = $l.GetContextAsync(); while (-not $t.AsyncWaitHandle.WaitOne(300)) { }
    $ctx = $t.Result
    try { Route $ctx } catch { try { Fail $ctx 500 $_.Exception.Message } catch { } }
  }
} finally { $l.Stop() }
