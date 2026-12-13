<#
.SYNOPSIS
  Install nova-nix (native Nix for Windows) and put nix-windows on PATH.

.DESCRIPTION
  1. Downloads the nova-nix release for Windows x64, checks it against the
     release's SHA256SUMS, and unpacks it to %LOCALAPPDATA%\Programs.
  2. Adds nova-nix's bin and this repository's bin to the user PATH.
  3. Writes a starter configuration (nix-windows init) unless one exists.

  Nothing needs Administrator. Undo: remove the two PATH entries and delete
  %LOCALAPPDATA%\Programs\nova-nix-windows-x64 (and C:\nix, once nova-nix has
  created it).

.PARAMETER Version
  A nova-nix release tag such as v0.14.0.0. Default: the latest release.
#>
param([string] $Version = 'latest')

$ErrorActionPreference = 'Stop'
$repo = 'Novavero-AI/nova-nix'
$asset = 'nova-nix-windows-x64.zip'
$programs = Join-Path $env:LOCALAPPDATA 'Programs'
$novaDir = Join-Path $programs 'nova-nix-windows-x64'
$novaBin = Join-Path $novaDir 'bin'
$nwBin = Join-Path $PSScriptRoot 'bin'

$base = if ($Version -eq 'latest') { "https://github.com/$repo/releases/latest/download" } else { "https://github.com/$repo/releases/download/$Version" }
$tmp = Join-Path ([IO.Path]::GetTempPath()) ("nova-nix-install-" + [guid]::NewGuid())
New-Item -ItemType Directory -Path $tmp | Out-Null
try {
  Write-Host "==> downloading nova-nix ($Version)"
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  $ProgressPreference = 'SilentlyContinue'
  Invoke-WebRequest "$base/$asset" -OutFile (Join-Path $tmp $asset) -UseBasicParsing
  Invoke-WebRequest "$base/SHA256SUMS" -OutFile (Join-Path $tmp 'SHA256SUMS') -UseBasicParsing

  $line = Get-Content (Join-Path $tmp 'SHA256SUMS') | Where-Object { $_ -match "\s\*?$([regex]::Escape($asset))$" } | Select-Object -First 1
  if (-not $line) { throw "SHA256SUMS lists no $asset" }
  $expected = ($line -split '\s+')[0].ToLower()
  $actual = (Get-FileHash (Join-Path $tmp $asset) -Algorithm SHA256).Hash.ToLower()
  if ($expected -ne $actual) { throw "checksum mismatch for ${asset}: expected $expected, got $actual" }
  Write-Host "    checksum ok ($actual)"

  if (Test-Path -LiteralPath $novaDir) { Remove-Item -LiteralPath $novaDir -Recurse -Force }
  New-Item -ItemType Directory -Force -Path $programs | Out-Null
  Expand-Archive -LiteralPath (Join-Path $tmp $asset) -DestinationPath $programs -Force
  Write-Host "==> installed nova-nix to $novaDir"
} finally {
  Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
}

# Add to the user PATH, keeping it REG_EXPAND_SZ and its %VARS% unexpanded.
$key = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Environment', $true)
try {
  $path = [string] $key.GetValue('Path', '', [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
  $entries = @($path -split ';' | Where-Object { $_ })
  foreach ($dir in $novaBin, $nwBin) {
    if (-not ($entries | Where-Object { $_.TrimEnd('\') -ieq $dir.TrimEnd('\') })) {
      $entries += $dir
      Write-Host "==> adding $dir to your PATH"
    }
  }
  $key.SetValue('Path', ($entries -join ';'), [Microsoft.Win32.RegistryValueKind]::ExpandString)
} finally { $key.Close() }
$env:Path = "$env:Path;$novaBin;$nwBin"

& (Join-Path $novaBin 'nova-nix.exe') eval --expr '"nova-nix works: " + builtins.currentSystem'

& (Join-Path $nwBin 'nix-windows.ps1') init

$dev = Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' -ErrorAction SilentlyContinue
if (-not $dev -or $dev.AllowDevelopmentWithoutDevLicense -ne 1) {
  Write-Host ''
  Write-Host 'Developer Mode is off. nova-nix needs it to create symlinks in the store:' -ForegroundColor Yellow
  Write-Host '  Settings > System > For developers > Developer Mode, or set' -ForegroundColor Yellow
  Write-Host '  windows.defaults.system.developerMode = true; in your configuration.' -ForegroundColor Yellow
}

Write-Host ''
Write-Host 'Done. Open a new terminal, then:'
Write-Host '  nix-windows doctor'
Write-Host '  nix-windows switch -DryRun'
Write-Host '  nix-windows switch'
