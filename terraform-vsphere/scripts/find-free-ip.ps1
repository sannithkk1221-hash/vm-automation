<#
Finds free static IPs for an environment. Works standalone (no portal needed), PowerShell 5.1+.
  .\scripts\find-free-ip.ps1 -Env dev            # show 5 candidates
  .\scripts\find-free-ip.ps1 -Env prod -Count 10 -Start 50 -End 120
Subnet is taken from ipv4_gateway in environments/<env>/terraform.tfvars (assumed /24, the module default).
A candidate is rejected if it is: the gateway or a DNS server, already used in vms.auto.tfvars /
portal.auto.tfvars.json, in -Exclude, answers ping, is in this host's ARP table, or has a DNS PTR record.
No tool can PROVE an address is free (ICMP may be blocked, hosts may be powered off). Confirm with your
IPAM / network team, ideally reserve a range for automation and pass it with -Start/-End.
#>
param(
  [Parameter(Mandatory)][ValidateSet('dev','test','prod')][string]$Env,
  [int]$Count = 5, [int]$Start = 20, [int]$End = 250,
  [string]$Exclude = '', [switch]$Json,
  [string]$Repo = (Join-Path $PSScriptRoot '..')
)
$ErrorActionPreference = 'Stop'
$envDir = Join-Path $Repo "environments\$Env"
$tv = Get-Content (Join-Path $envDir 'terraform.tfvars') -Raw
$gw = [regex]::Match($tv, '(?m)^\s*ipv4_gateway\s*=\s*"([^"]+)"').Groups[1].Value
if (-not $gw) { throw 'ipv4_gateway not found in terraform.tfvars' }
$prefix = (($gw -split '\.')[0..2]) -join '.'
$ipre = '\d{1,3}\.\d{1,3}\.\d{1,3}\.\d{1,3}'

$reason = @{}   # ip -> why it is not usable
$reason[$gw] = 'gateway/dns'
$dnsBlock = [regex]::Match($tv, '(?ms)^\s*dns_servers\s*=\s*\[(.*?)\]').Groups[1].Value
foreach ($m in [regex]::Matches($dnsBlock, $ipre)) { $reason[$m.Value] = 'gateway/dns' }
foreach ($f in 'vms.auto.tfvars', 'portal.auto.tfvars.json') {
  $p = Join-Path $envDir $f
  if (Test-Path $p) { foreach ($m in [regex]::Matches((Get-Content $p -Raw), "ipv4_address`"?\s*[=:]\s*`"($ipre)`"")) { $reason[$m.Groups[1].Value] = 'in tfvars' } }
}
foreach ($x in ($Exclude -split ',')) { if ($x.Trim()) { $reason[$x.Trim()] = 'pending request' } }

$cands = @($Start..$End | ForEach-Object { "$prefix.$_" } | Where-Object { -not $reason.ContainsKey($_) })

# 1) ping sweep (async)
$jobs = @{}
foreach ($ip in $cands) { $pg = New-Object Net.NetworkInformation.Ping; $jobs[$ip] = $pg.SendPingAsync($ip, 800) }
try { [void][Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]@($jobs.Values), 20000) } catch { }
foreach ($ip in $cands) { $t = $jobs[$ip]; if ($t.IsCompleted -and -not $t.IsFaulted -and $t.Result.Status -eq 'Success') { $reason[$ip] = 'answers ping' } }
# 2) ARP table (catches hosts that block ping, only if this host is on the same subnet)
foreach ($line in (& arp -a 2>$null)) { if ($line -match "^\s*($ipre)\s+([0-9a-f]{2}(-[0-9a-f]{2}){5})\s+dynamic") { if (-not $reason.ContainsKey($Matches[1])) { $reason[$Matches[1]] = 'in ARP table' } } }
# 3) reverse DNS, only for the ones we may hand out
$free = @()
foreach ($ip in $cands) {
  if ($free.Count -ge $Count) { break }
  if ($reason.ContainsKey($ip)) { continue }
  $named = $false
  try { $h = [Net.Dns]::GetHostEntry($ip); if ($h.HostName -and $h.HostName -ne $ip) { $named = $true } } catch { }
  if ($named) { $reason[$ip] = 'has DNS PTR record' } else { $free += $ip }
}
$counts = @{}; foreach ($v in $reason.Values) { $counts[$v] = 1 + [int]$counts[$v] }
$res = [ordered]@{ env = $Env; gateway = $gw; netmask = 24; range = "$prefix.$Start-$End"; free = $free; rejected = $counts }
if ($Json) { ConvertTo-Json -InputObject $res -Depth 5 -Compress; return }
Write-Host "Environment $Env  gateway $gw  /24  range $prefix.$Start-$End"
Write-Host ("Rejected: " + (($counts.GetEnumerator() | ForEach-Object { "$($_.Key)=$($_.Value)" }) -join ', '))
if ($free.Count -eq 0) { Write-Warning 'No free address found in range.' }
else {
  Write-Host "`nCandidate free IPs (confirm with IPAM/network team before use):"; $free | ForEach-Object { "  $_" }
  Write-Host "`nUse in vms.auto.tfvars:`n  networks = [{ ipv4_address = `"$($free[0])`" }]"
}
