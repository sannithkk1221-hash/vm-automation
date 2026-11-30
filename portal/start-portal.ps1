# Asks for the secrets once (kept in this process only, never written to disk), then starts the portal.
# Anything already set in your environment is not asked again.
param([string]$Repo = (Join-Path $PSScriptRoot '..\terraform-vsphere'), [int]$Port = 8080)
function Ask($name, $prompt, [switch]$Secret) {
  if ([Environment]::GetEnvironmentVariable($name)) { return }
  if ($Secret) {
    $s = Read-Host $prompt -AsSecureString
    $v = [Runtime.InteropServices.Marshal]::PtrToStringAuto([Runtime.InteropServices.Marshal]::SecureStringToBSTR($s))
  } else { $v = Read-Host $prompt }
  if (-not $v) { throw "$name is required" }
  [Environment]::SetEnvironmentVariable($name, $v, 'Process')
}
if (-not (Get-Command terraform -ErrorAction SilentlyContinue)) { Write-Warning 'terraform.exe not found in PATH' }
if (-not (Get-Command bash -ErrorAction SilentlyContinue)) { Write-Warning 'bash not found in PATH (install Git for Windows): needed for the domain-join step' }
Ask 'TF_VAR_vsphere_user'            'vSphere user'
Ask 'TF_VAR_vsphere_password'        'vSphere password' -Secret
Ask 'TF_VAR_windows_admin_password'  'Windows local admin password for new VMs' -Secret
Ask 'DOMAIN_JOIN_USER'               'Domain-join account (user@domain)'
Ask 'DOMAIN_JOIN_PASSWORD'           'Domain-join password' -Secret
& (Join-Path $PSScriptRoot 'server.ps1') -Repo $Repo -Port $Port
