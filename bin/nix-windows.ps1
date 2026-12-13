<#
.SYNOPSIS
  nix-windows: declarative Windows configuration, evaluated by native Nix (nova-nix).

.DESCRIPTION
  Commands:
    init                 Write a starter configuration.nix (if there is none).
    build                Evaluate the configuration and summarise the plan; changes nothing.
    switch               Evaluate, record a new generation and apply it.
    switch -DryRun       Show what switch would do.
    rollback             Apply the previous generation again.
    switch-generation N  Apply generation N again.
    generations          List generations.
    plan                 Print the current generation's plan (JSON).
    gc                   Delete all generations but the current one, then run `nova-nix store gc`.
    doctor               Check that everything nix-windows needs is in place.
    displays             List monitors, their current mode and the modes they support.
    docs                 Regenerate the option reference (docs\options.json) and the docs site.

    flake init [DIR]     Start a flake-based configuration (default DIR: %APPDATA%\nix-windows).
    flake lock           Lock the flake's inputs that flake.lock is missing.
    flake update [NAME]  Re-lock every input, or only NAME.
    flake show           List the flake's windowsConfigurations.

  Options:
    -Flake REF      use windowsConfigurations.NAME of a flake: DIR#NAME, DIR (NAME defaults
                    to this computer's name, or the only configuration there is), or a
                    remote reference such as github:me/dotfiles#NAME
                    (default: $env:NIXWIN_FLAKE, else %APPDATA%\nix-windows if it holds a flake.nix)
    -OverrideInput NAME=DIR  use a local directory for one of the flake's inputs (repeatable: NAME=DIR,NAME2=DIR2)
    -Config PATH    configuration.nix (default: $env:NIXWIN_CONFIG, else %APPDATA%\nix-windows\configuration.nix)
    -DryRun         print the changes instead of making them
    -NoElevate      skip parts that need Administrator instead of asking for UAC elevation
    -NoRestartExplorer  don't restart Explorer after changing Explorer/taskbar settings
#>
[CmdletBinding()]
param(
  [Parameter(Position = 0)] [string] $Command = 'help',
  [Parameter(Position = 1)] [string] $Argument,
  [Parameter(Position = 2)] [string] $Argument2,
  [string] $Config,
  [string] $Flake,
  [string[]] $OverrideInput,
  [switch] $DryRun,
  [switch] $NoElevate,
  [switch] $NoRestartExplorer,
  # internal: used by the elevated child process
  [string] $PlanFile,
  [string] $StateDir
)

# Version 1 only: later versions break on PowerShell 5.1's scalar-vs-array quirks.
Set-StrictMode -Version 1
$ErrorActionPreference = 'Stop'

$RepoRoot = Split-Path -Parent $PSScriptRoot
if (-not $StateDir) {
  $StateDir = if ($env:NIXWIN_STATE) { $env:NIXWIN_STATE } else { Join-Path $env:LOCALAPPDATA 'nix-windows' }
}
$GenDir = Join-Path $StateDir 'generations'
$StatePath = Join-Path $StateDir 'state.json'
$StoreDrive = if ($env:NIXWIN_STORE_DRIVE) { $env:NIXWIN_STORE_DRIVE } else { 'C:' }
$Utf8NoBom = New-Object System.Text.UTF8Encoding $false
$Utf8Bom = New-Object System.Text.UTF8Encoding $true

$script:Changed = @{ env = $false; explorer = $false; signOut = $false; wallpaper = $false; cursor = $false }
$script:Notes = New-Object System.Collections.Generic.List[string]

# --------------------------------------------------------------------------
# output
# --------------------------------------------------------------------------
function Write-NwStep([string] $m) { Write-Host "==> $m" -ForegroundColor Cyan }
function Write-NwInfo([string] $m) { Write-Host "    $m" }
function Write-NwWarn([string] $m) { Write-Host "warning: $m" -ForegroundColor Yellow }

$script:Failures = 0

# Run a change, or only describe it under -DryRun. A failing change is
# reported and counted, and the rest of the activation goes on.
function Invoke-NwChange([string] $What, [scriptblock] $Do) {
  if ($DryRun) { Write-Host "    would $What" -ForegroundColor DarkGray; return }
  Write-Host "    $What"
  try { & $Do }
  catch {
    $script:Failures++
    Write-Host "error: could not $What`: $($_.Exception.Message)" -ForegroundColor Red
  }
}

# Number of non-null items ( @($null).Count is 1 in PowerShell ).
function Get-NwCount($x) { return @($x | Where-Object { $null -ne $_ }).Count }

function Test-NwAdmin {
  $p = New-Object Security.Principal.WindowsPrincipal ([Security.Principal.WindowsIdentity]::GetCurrent())
  return $p.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
}

# --------------------------------------------------------------------------
# JSON / files
# --------------------------------------------------------------------------
function ConvertTo-NwHashtable($o) {
  if ($null -eq $o) { return $null }
  if ($o -is [System.Management.Automation.PSCustomObject]) {
    $h = @{}
    foreach ($p in $o.PSObject.Properties) { $h[$p.Name] = ConvertTo-NwHashtable $p.Value }
    return $h
  }
  if ($o -is [System.Collections.IEnumerable] -and $o -isnot [string]) {
    $list = New-Object System.Collections.ArrayList
    foreach ($x in $o) { [void] $list.Add((ConvertTo-NwHashtable $x)) }
    return , $list.ToArray()
  }
  return $o
}

function Read-NwJson([string] $Path) {
  return ConvertTo-NwHashtable (ConvertFrom-Json ([IO.File]::ReadAllText($Path)))
}

function Write-NwText([string] $Path, [string] $Text, [System.Text.Encoding] $Encoding = $Utf8NoBom) {
  $dir = Split-Path -Parent $Path
  if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
  [IO.File]::WriteAllText($Path, $Text, $Encoding)
}

function Get-NwBytesHash([byte[]] $Bytes) {
  $sha = [Security.Cryptography.SHA256]::Create()
  try { return ([BitConverter]::ToString($sha.ComputeHash($Bytes))).Replace('-', '').ToLower() } finally { $sha.Dispose() }
}

# Hash of a file, or of a directory tree (relative names and file hashes).
function Get-NwPathHash([string] $Path) {
  if (Test-Path -LiteralPath $Path -PathType Leaf) { return Get-NwBytesHash ([IO.File]::ReadAllBytes($Path)) }
  if (Test-Path -LiteralPath $Path -PathType Container) {
    $root = (Resolve-Path -LiteralPath $Path).ProviderPath.TrimEnd('\')
    $sb = New-Object System.Text.StringBuilder
    Get-ChildItem -LiteralPath $root -Recurse -File -Force | Sort-Object FullName | ForEach-Object {
      [void] $sb.Append($_.FullName.Substring($root.Length)).Append(':').Append((Get-NwBytesHash ([IO.File]::ReadAllBytes($_.FullName)))).Append("`n")
    }
    return 'tree:' + (Get-NwBytesHash ($Utf8NoBom.GetBytes($sb.ToString())))
  }
  return $null
}

# Expand a path from the plan into a real Windows path.
#   ~ -> profile directory, %VARS% and %DOCUMENTS% expanded, / -> \,
#   drive-less /x/y (how Nix sees paths) -> <store drive>\x\y
function Resolve-NwPath([string] $p) {
  if (-not $p) { return $p }
  $p = $p.Replace('%DOCUMENTS%', [Environment]::GetFolderPath('MyDocuments'))
  $p = [Environment]::ExpandEnvironmentVariables($p)
  $p = $p.Replace('/', '\')
  if ($p -eq '~' -or $p.StartsWith('~\')) { $p = $env:USERPROFILE + $p.Substring(1) }
  elseif ($p.StartsWith('\') -and -not $p.StartsWith('\\')) { $p = $StoreDrive + $p }
  return [IO.Path]::GetFullPath($p)
}

# A PATH entry as it is stored: keep %VARS% unexpanded, expand ~ to %USERPROFILE%.
function Format-NwPathEntry([string] $p) {
  $p = $p.Replace('/', '\')
  if ($p -eq '~' -or $p.StartsWith('~\')) { $p = '%USERPROFILE%' + $p.Substring(1) }
  elseif ($p.StartsWith('\') -and -not $p.StartsWith('\\')) { $p = $StoreDrive + $p }
  return $p.TrimEnd('\')
}

# --------------------------------------------------------------------------
# state & generations
# --------------------------------------------------------------------------
function New-NwState {
  return @{
    registry = @{}; env = @{}; path = @{ user = @(); machine = @() }; files = @{}; blocks = @{}
    winget = @{}; nix = @{}; services = @{}
    displays = @{}; wallpaper = $null; power = @{ settings = @{}; duplicates = @{} }
  }
}

function Read-NwState {
  if (-not (Test-Path -LiteralPath $StatePath)) { return New-NwState }
  $s = Read-NwJson $StatePath
  $fresh = New-NwState
  foreach ($k in @($fresh.Keys)) { if (-not $s.ContainsKey($k) -or $null -eq $s[$k]) { $s[$k] = $fresh[$k] } }
  foreach ($k in 'user', 'machine') { if ($null -eq $s.path[$k]) { $s.path[$k] = @() } }
  foreach ($k in 'settings', 'duplicates') { if ($null -eq $s.power[$k]) { $s.power[$k] = @{} } }
  return $s
}

function Save-NwState($State) {
  if ($DryRun) { return }
  Write-NwText $StatePath (ConvertTo-Json $State -Depth 32)
}

function Get-NwGenerations {
  if (-not (Test-Path -LiteralPath $GenDir)) { return @() }
  return @(Get-ChildItem -LiteralPath $GenDir -Filter '*.json' | Where-Object { $_.BaseName -match '^\d+$' } |
      Sort-Object { [int] $_.BaseName })
}

function Get-NwCurrentGeneration {
  $f = Join-Path $StateDir 'current'
  if (Test-Path -LiteralPath $f) { return [int] ([IO.File]::ReadAllText($f).Trim()) }
  return 0
}

function Set-NwCurrentGeneration([int] $n) { Write-NwText (Join-Path $StateDir 'current') "$n" }

# --------------------------------------------------------------------------
# nova-nix
# --------------------------------------------------------------------------
function Find-NovaNix([string] $Preferred) {
  $candidates = @()
  if ($Preferred) { $candidates += (Resolve-NwPath $Preferred) }
  if ($env:NIXWIN_NOVA_NIX) { $candidates += $env:NIXWIN_NOVA_NIX }
  $cmd = Get-Command nova-nix -ErrorAction SilentlyContinue
  if ($cmd) { $candidates += $cmd.Source }
  $candidates += (Join-Path $env:LOCALAPPDATA 'Programs\nova-nix-windows-x64\bin\nova-nix.exe')
  foreach ($c in $candidates) { if ($c -and (Test-Path -LiteralPath $c)) { return $c } }
  throw "nova-nix not found. Run install.ps1, or set NIXWIN_NOVA_NIX to nova-nix.exe."
}

# Undo Nix string-literal escaping in what `eval` prints.
function ConvertFrom-NixString([string] $s) {
  $s = $s.Trim()
  if (-not ($s.Length -ge 2 -and $s.StartsWith('"') -and $s.EndsWith('"'))) {
    throw "unexpected output from nova-nix eval (not a string):`n$s"
  }
  $inner = $s.Substring(1, $s.Length - 2)
  return [regex]::Replace($inner, '\\(.)', {
      param($m)
      switch -CaseSensitive ($m.Groups[1].Value) { 'n' { "`n" } 'r' { "`r" } 't' { "`t" } default { $m.Groups[1].Value } }
    }, 'Singleline')
}

function Get-NwConfigPath {
  $p = if ($Config) { $Config } elseif ($env:NIXWIN_CONFIG -and $env:NIXWIN_CONFIG -match '^[A-Za-z]:') { $env:NIXWIN_CONFIG }
  else { Join-Path $env:APPDATA 'nix-windows\configuration.nix' }
  return [IO.Path]::GetFullPath($p)
}

# --------------------------------------------------------------------------
# flakes (nova-nix has none of its own: eval-flake.nix and lib/flake.nix do
# what `nix flake` would, and the lock file is written here)
# --------------------------------------------------------------------------

# The flake to use, or $null for a plain configuration.nix.
function Get-NwFlakeRef {
  if ($Flake) { return $Flake }
  if ($Config) { return $null }
  if ($env:NIXWIN_FLAKE) { return $env:NIXWIN_FLAKE }
  if ($env:NIXWIN_CONFIG) { return $null }
  $d = Join-Path $env:APPDATA 'nix-windows'
  if (Test-Path -LiteralPath (Join-Path $d 'flake.nix')) { return $d }
  return $null
}

# "DIR#NAME" -> @{ local = <full path or $null>; ref = <remote ref or $null>; name }
function Split-NwFlakeRef([string] $Ref) {
  $name = ''
  $i = $Ref.LastIndexOf('#')
  if ($i -ge 0) { $name = $Ref.Substring($i + 1); $Ref = $Ref.Substring(0, $i) }
  if ($Ref -eq '') { $Ref = '.' }
  if ($Ref.StartsWith('path:')) { $Ref = $Ref.Substring(5) }
  $isLocal = ($Ref -match '^[A-Za-z]:[\\/]') -or ($Ref -notmatch '^[A-Za-z][A-Za-z0-9+.-]*:')
  if ($isLocal) {
    $full = if ([IO.Path]::IsPathRooted($Ref)) { [IO.Path]::GetFullPath($Ref) } else { [IO.Path]::GetFullPath((Join-Path (Get-Location).ProviderPath $Ref)) }
    if (-not (Test-Path -LiteralPath (Join-Path $full 'flake.nix'))) { throw "no flake.nix in $full" }
    if (-not $full.StartsWith($StoreDrive, [StringComparison]::OrdinalIgnoreCase)) {
      throw "The flake must be on the store's drive ($StoreDrive): nova-nix reads drive-less paths there."
    }
    return @{ local = $full.TrimEnd('\'); ref = $null; name = $name }
  }
  return @{ local = $null; ref = $Ref; name = $name }
}

# Run eval-flake.nix. JSON arguments go through the environment, since
# PowerShell 5.1 mangles double quotes in native command arguments.
function Invoke-NwFlakeEval([hashtable] $ArgStr, [hashtable] $Json = @{}) {
  $nova = Find-NovaNix
  $a = @('eval', '--raw', '--extra-experimental-features', 'flakes', (Join-Path $RepoRoot 'eval-flake.nix'))
  # (an empty argument would be dropped by PowerShell 5.1; eval-flake.nix defaults to "")
  foreach ($k in $ArgStr.Keys) { if ([string] $ArgStr[$k] -ne '') { $a += @('--argstr', $k, [string] $ArgStr[$k]) } }
  $saved = @{}
  foreach ($k in $Json.Keys) {
    $var = "NIXWIN_FLAKE_$($k.ToUpper())"
    $saved[$var] = [Environment]::GetEnvironmentVariable($var)
    [Environment]::SetEnvironmentVariable($var, $Json[$k])
  }
  try {
    $out = & $nova @a
    if ($LASTEXITCODE -ne 0) { throw "evaluation failed (nova-nix exited with $LASTEXITCODE)" }
  } finally { foreach ($var in $saved.Keys) { [Environment]::SetEnvironmentVariable($var, $saved[$var]) } }
  return ($out | Out-String).Trim()
}

function Get-NwFlakeSrcArg($F) {
  if ($F.local) { return $F.local.Replace('\', '/') }
  return $F.ref
}

function Get-NwOverridesJson {
  $o = [ordered] @{}
  foreach ($item in @($OverrideInput | Where-Object { $_ })) {
    foreach ($pair in $item.Split(',')) {
      $n, $d = $pair.Split('=', 2)
      if (-not $d) { throw "-OverrideInput wants NAME=DIR, not '$pair'" }
      $o[$n.Trim()] = [IO.Path]::GetFullPath($d.Trim()).Replace('\', '/')
    }
  }
  return ConvertTo-NwJsonText $o
}

# Stable JSON (sorted keys, two-space indent), as Nix writes flake.lock.
function ConvertTo-NwJsonText($v, [string] $Indent = '') {
  $next = $Indent + '  '
  if ($null -eq $v) { return 'null' }
  if ($v -is [bool]) { if ($v) { return 'true' } else { return 'false' } }
  if ($v -is [int] -or $v -is [long] -or $v -is [double] -or $v -is [decimal]) { return [string] $v }
  if ($v -is [string]) {
    $s = $v.Replace('\', '\\').Replace('"', '\"').Replace("`n", '\n').Replace("`r", '\r').Replace("`t", '\t')
    return '"' + $s + '"'
  }
  if ($v -is [System.Collections.IDictionary]) {
    if ($v.Count -eq 0) { return '{}' }
    $parts = foreach ($k in @($v.Keys | Sort-Object { [string] $_ } -CaseSensitive)) { $next + (ConvertTo-NwJsonText ([string] $k)) + ': ' + (ConvertTo-NwJsonText $v[$k] $next) }
    return "{`n" + ($parts -join ",`n") + "`n$Indent}"
  }
  if ($v -is [System.Collections.IEnumerable]) {
    $items = @($v)
    if ($items.Count -eq 0) { return '[]' }
    $parts = foreach ($x in $items) { $next + (ConvertTo-NwJsonText $x $next) }
    return "[`n" + ($parts -join ",`n") + "`n$Indent]"
  }
  return ConvertTo-NwJsonText ([string] $v)
}

function Get-NwGitExe {
  $g = Get-Command git -ErrorAction SilentlyContinue
  if ($g) { return $g.Source }
  $c = Join-Path $env:ProgramFiles 'Git\cmd\git.exe'
  if (Test-Path -LiteralPath $c) { return $c }
  throw 'git is needed to lock git+ inputs; install it (windows.winget.packages = [ "Git.Git" ])'
}

# A flake reference (parsed, as parseFlakeRef gives it) -> its locked form.
function Resolve-NwFlakeRef($Ref, [string] $Base, [bool] $IsRoot) {
  $r = @{}; foreach ($k in $Ref.Keys) { $r[$k] = $Ref[$k] }
  switch ($r.type) {
    'indirect' {
      # the few registry names people use; anything else needs a full URL
      $known = @{
        'nixpkgs' = @{ type = 'github'; owner = 'NixOS'; repo = 'nixpkgs'; ref = 'nixpkgs-unstable' }
        'flake-utils' = @{ type = 'github'; owner = 'numtide'; repo = 'flake-utils' }
      }
      if (-not $known.ContainsKey($r.id)) { throw "the flake registry isn't supported; give the input '$($r.id)' a full url such as github:OWNER/REPO" }
      $t = $known[$r.id].Clone(); if ($r.ref) { $t.ref = $r.ref }; if ($r.rev) { $t.rev = $r.rev }
      return Resolve-NwFlakeRef $t $Base $IsRoot
    }
    { $_ -in 'github', 'gitlab' } {
      $rev = $r.rev
      if (-not $rev -and $r.ref -match '^[0-9a-f]{40}$') { $rev = $r.ref }
      if (-not $rev) {
        $want = if ($r.ref) { $r.ref } else { 'HEAD' }
        Write-NwInfo "resolving $($r.type):$($r.owner)/$($r.repo)/$want"
        $hdr = @{ 'User-Agent' = 'nix-windows' }
        if ($r.type -eq 'github') {
          $apiHost = if ($r.host) { "$($r.host)/api/v3" } else { 'api.github.com' }
          $hdr.Accept = 'application/vnd.github.sha'
          if ($env:GITHUB_TOKEN) { $hdr.Authorization = "Bearer $env:GITHUB_TOKEN" }
          $rev = [string] (Invoke-RestMethod -UseBasicParsing -Headers $hdr "https://$apiHost/repos/$($r.owner)/$($r.repo)/commits/$([uri]::EscapeDataString($want))")
        } else {
          $h = if ($r.host) { $r.host } else { 'gitlab.com' }
          $rev = (Invoke-RestMethod -UseBasicParsing -Headers $hdr "https://$h/api/v4/projects/$($r.owner)%2F$($r.repo)/repository/commits/$([uri]::EscapeDataString($want))").id
        }
        $rev = $rev.Trim()
      }
      $l = @{ type = $r.type; owner = $r.owner; repo = $r.repo; rev = $rev }
      foreach ($k in 'host', 'dir') { if ($r[$k]) { $l[$k] = $r[$k] } }
      return $l
    }
    'sourcehut' {
      if (-not $r.rev) { throw "sourcehut inputs need a rev to lock (sourcehut:~$($r.owner)/$($r.repo)/<rev>)" }
      return $r
    }
    'git' {
      if (-not $r.rev) {
        $git = Get-NwGitExe
        $want = if ($r.ref) { $r.ref } else { 'HEAD' }
        Write-NwInfo "resolving git+$($r.url) $want"
        $line = @(& $git ls-remote $r.url $want | Select-Object -First 1)
        if ($LASTEXITCODE -ne 0 -or -not $line.Count) { throw "git ls-remote $($r.url) $want found nothing" }
        $r.rev = ($line[0] -split '\s+')[0]
      }
      return $r
    }
    'path' {
      # relative paths stay relative in the root flake's own inputs
      $p = [string] $r.path
      if ($p -notmatch '^([A-Za-z]:)?[\\/]' -and -not $IsRoot) { $r.path = ($Base.TrimEnd('/') + '/' + $p.TrimStart('.', '/')) }
      return $r
    }
    'tarball' { return $r }
    default { throw "inputs of type '$($r.type)' aren't supported (github, gitlab, sourcehut, git, path and tarball are)" }
  }
}

# Write flake.lock for the flake in $Dir. $Refresh: input names to re-lock,
# '*' for all; other inputs keep what the old lock had.
function Update-NwFlakeLock([string] $Dir, [string[]] $Refresh = @()) {
  $lockPath = Join-Path $Dir 'flake.lock'
  $old = if (Test-Path -LiteralPath $lockPath) { Read-NwJson $lockPath } else { $null }
  $script:OldLock = if ($old -and $old.nodes) { $old.nodes } else { @{} }
  $script:OldRoot = if ($old -and $old.root) { $old.root } else { 'root' }
  $script:LockNodes = @{}
  $script:LockRefresh = $Refresh
  $root = @{ inputs = @{} }
  $script:LockNodes['root'] = $root
  $src = $Dir.Replace('\', '/')
  $specs = ConvertTo-NwHashtable (ConvertFrom-Json (Invoke-NwFlakeEval @{ flake = $src; what = 'inputs' }))
  Add-NwLockInputs $root $specs @() $src $script:OldRoot @{}
  $lock = [ordered] @{ nodes = $script:LockNodes; root = 'root'; version = 7 }
  $text = (ConvertTo-NwJsonText $lock) + "`n"
  $before = if (Test-Path -LiteralPath $lockPath) { [IO.File]::ReadAllText($lockPath) } else { '' }
  if ($text -eq $before) { Write-NwInfo 'flake.lock is up to date'; return }
  Write-NwText $lockPath $text
  Write-NwInfo "wrote $lockPath"
}

function New-NwLockKey([string] $Name) {
  if (-not $script:LockNodes.ContainsKey($Name)) { return $Name }
  $i = 2
  while ($script:LockNodes.ContainsKey("${Name}_$i")) { $i++ }
  return "${Name}_$i"
}

function Add-NwLockInputs($Node, $Specs, [string[]] $Path, [string] $Base, $OldKey, $Overrides) {
  if (-not $Specs) { return }
  # the root's own inputs get their plain names; inputs of inputs get _2, _3 ...
  if ($Path.Count -eq 0) { foreach ($n in $Specs.Keys) { if ($null -eq $Specs[$n].follows) { $script:LockNodes[$n] = $null } } }
  foreach ($name in @($Specs.Keys | Sort-Object)) {
    $spec = $Specs[$name]
    # `follows` is relative to the flake that says it: this one ($Path) for
    # its own inputs, its parent for the overrides the parent set
    $follows = $null
    if ($Overrides -and $Overrides[$name] -and $null -ne $Overrides[$name].follows) {
      $parent = if ($Path.Count -gt 1) { @($Path[0..($Path.Count - 2)]) } else { @() }
      $follows = @($parent) + @($Overrides[$name].follows.Split('/') | Where-Object { $_ })
    } elseif ($null -ne $spec.follows) {
      $follows = @($Path) + @($spec.follows.Split('/') | Where-Object { $_ })
    }
    if ($null -ne $follows) { $Node.inputs[$name] = [string[]] @($follows); continue }
    if (-not $spec.ref) { throw "flake input '$(($Path + $name) -join '/')' has no url" }

    $isTop = $Path.Count -eq 0
    $oldChild = $null
    if ($OldKey -and $script:OldLock.ContainsKey($OldKey) -and $script:OldLock[$OldKey].inputs) {
      $c = $script:OldLock[$OldKey].inputs[$name]
      if ($c -is [string] -and $script:OldLock.ContainsKey($c)) { $oldChild = $c }
    }
    $refresh = $isTop -and ($script:LockRefresh -contains '*' -or $script:LockRefresh -contains $name)
    $reuse = $oldChild -and -not $refresh -and
      ((ConvertTo-NwJsonText $script:OldLock[$oldChild].original) -eq (ConvertTo-NwJsonText $spec.ref))
    $locked = if ($reuse) { $script:OldLock[$oldChild].locked } else { Resolve-NwFlakeRef $spec.ref $Base $isTop }

    $key = if ($Path.Count -eq 0) { $name } else { New-NwLockKey $name }
    $entry = @{ locked = $locked; original = $spec.ref }
    if (-not $spec.flake) { $entry.flake = $false }
    $script:LockNodes[$key] = $entry
    $Node.inputs[$name] = $key

    if ($spec.flake) {
      $f = ConvertTo-NwHashtable (ConvertFrom-Json (Invoke-NwFlakeEval @{ flake = $script:LockRootSrc; what = 'fetch' } @{ locked = (ConvertTo-NwJsonText $locked) }))
      if (-not $f.isFlake) { throw "input '$(($Path + $name) -join '/')' has no flake.nix; add flake = false to it" }
      if ($f.inputs -and $f.inputs.Count) {
        $entry.inputs = @{}
        $childBase = $f.path
        if ($locked.dir) { $childBase = "$childBase/$($locked.dir)" }
        Add-NwLockInputs $entry $f.inputs ([string[]] @($Path + $name)) $childBase ($(if ($reuse) { $oldChild } else { $null })) $spec.inputs
      }
    }
  }
}

function Test-NwFlakeLockCurrent([string] $Dir) {
  $lockPath = Join-Path $Dir 'flake.lock'
  $specs = ConvertTo-NwHashtable (ConvertFrom-Json (Invoke-NwFlakeEval @{ flake = $Dir.Replace('\', '/'); what = 'inputs' }))
  $names = if ($specs) { @($specs.Keys) } else { @() }
  if (-not (Test-Path -LiteralPath $lockPath)) { return $names.Count -eq 0 }
  $lock = Read-NwJson $lockPath
  $rootInputs = $lock.nodes[$lock.root].inputs
  foreach ($n in $names) { if (-not $rootInputs -or -not $rootInputs.ContainsKey($n)) { return $false } }
  return $true
}

function Invoke-NwFlakeCommand {
  switch ($Argument) {
    'init' {
      $dir = if ($Argument2) { [IO.Path]::GetFullPath($Argument2) } else { Join-Path $env:APPDATA 'nix-windows' }
      foreach ($f in 'flake.nix', 'configuration.nix') {
        $dst = Join-Path $dir $f
        if (Test-Path -LiteralPath $dst) { Write-NwInfo "$dst already exists; leaving it alone"; continue }
        $text = [IO.File]::ReadAllText((Join-Path $RepoRoot "templates\default\$f"))
        if ($f -eq 'flake.nix') {
          # until nix-windows is fetched from a forge, point at this checkout
          $text = $text.Replace('github:wosahq/nix-windows', 'path:' + $RepoRoot.Replace('\', '/'))
        }
        Write-NwText $dst $text
        Write-NwStep "wrote $dst"
      }
      $host_ = $env:COMPUTERNAME.ToLower()
      Write-NwInfo "edit it, then run: nix-windows switch -DryRun   (configuration: windowsConfigurations.$host_ or the only one there)"
    }
    { $_ -in 'lock', 'update' } {
      $ref = Get-NwFlakeRef
      if (-not $ref) { $ref = '.' }
      $f = Split-NwFlakeRef $ref
      if (-not $f.local) { throw 'only a local flake can be locked' }
      $script:LockRootSrc = $f.local.Replace('\', '/')
      $refresh = if ($Argument -eq 'update') { if ($Argument2) { @($Argument2.Split(',')) } else { @('*') } } else { @() }
      Write-NwStep "locking $($f.local)"
      Update-NwFlakeLock $f.local $refresh
    }
    'show' {
      $ref = Get-NwFlakeRef
      if (-not $ref) { $ref = '.' }
      $f = Split-NwFlakeRef $ref
      if ($f.local -and -not (Test-NwFlakeLockCurrent $f.local)) { $script:LockRootSrc = $f.local.Replace('\', '/'); Update-NwFlakeLock $f.local @() }
      $names = ConvertFrom-Json (Invoke-NwFlakeEval @{ flake = (Get-NwFlakeSrcArg $f); what = 'names' } @{ overrides = (Get-NwOverridesJson) })
      Write-Host "windowsConfigurations:"
      foreach ($n in @($names)) { Write-Host "  $n" }
    }
    default { throw "unknown flake command '$Argument' (init, lock, update, show)" }
  }
}

# Evaluate the configuration; returns the plan's JSON text.
function Invoke-NwEval {
  $flakeRef = Get-NwFlakeRef
  if ($flakeRef) {
    $f = Split-NwFlakeRef $flakeRef
    if ($f.local -and -not (Test-NwFlakeLockCurrent $f.local)) {
      Write-NwStep 'flake.lock is missing inputs; locking them'
      $script:LockRootSrc = $f.local.Replace('\', '/')
      Update-NwFlakeLock $f.local @()
    }
    $label = if ($f.local) { $f.local } else { $f.ref }
    Write-NwStep "evaluating $label#$(if ($f.name) { $f.name } else { '<' + $env:COMPUTERNAME.ToLower() + '>' })"
    $text = Invoke-NwFlakeEval @{ flake = (Get-NwFlakeSrcArg $f); name = $f.name; host = $env:COMPUTERNAME.ToLower() } @{ overrides = (Get-NwOverridesJson) }
    if (-not $text.StartsWith('{')) { throw "unexpected output from nova-nix eval:`n$text" }
    return $text
  }

  $cfgPath = Get-NwConfigPath
  if (-not (Test-Path -LiteralPath $cfgPath)) { throw "No configuration at $cfgPath. Run: nix-windows init" }
  if (-not $cfgPath.StartsWith($StoreDrive, [StringComparison]::OrdinalIgnoreCase)) {
    throw "The configuration must be on the store's drive ($StoreDrive): nova-nix reads drive-less paths there."
  }
  $nova = Find-NovaNix
  Write-NwStep "evaluating $cfgPath"
  $old = $env:NIXWIN_CONFIG
  $env:NIXWIN_CONFIG = $cfgPath.Substring($StoreDrive.Length).Replace('\', '/')
  try {
    $out = & $nova eval --strict (Join-Path $RepoRoot 'eval-plan.nix')
    if ($LASTEXITCODE -ne 0) { throw "evaluation failed (nova-nix exited with $LASTEXITCODE)" }
  } finally { $env:NIXWIN_CONFIG = $old }
  $text = ($out | Out-String).Trim()
  if ($text.StartsWith('{')) { return $text }
  return ConvertFrom-NixString $text
}

# --------------------------------------------------------------------------
# registry
# --------------------------------------------------------------------------
function Get-NwRegBase([string] $Key) {
  $hive, $sub = $Key -split ':\\', 2
  $h = switch ($hive.ToUpper()) {
    'HKCU' { [Microsoft.Win32.RegistryHive]::CurrentUser }
    'HKLM' { [Microsoft.Win32.RegistryHive]::LocalMachine }
    'HKCR' { [Microsoft.Win32.RegistryHive]::ClassesRoot }
    'HKU' { [Microsoft.Win32.RegistryHive]::Users }
    default { throw "unknown registry hive in $Key" }
  }
  $base = [Microsoft.Win32.RegistryKey]::OpenBaseKey($h, [Microsoft.Win32.RegistryView]::Registry64)
  return @{ base = $base; sub = $sub; hive = $hive }
}

function Get-NwRegValue([string] $Key, [string] $Name) {
  $r = Get-NwRegBase $Key
  $k = $r.base.OpenSubKey($r.sub, $false)
  if ($null -eq $k) { return @{ existed = $false; keyExists = $false } }
  try {
    if (@($k.GetValueNames()) -notcontains $Name) { return @{ existed = $false; keyExists = $true } }
    $kind = $k.GetValueKind($Name).ToString()
    $v = $k.GetValue($Name, $null, [Microsoft.Win32.RegistryValueOptions]::DoNotExpandEnvironmentNames)
    if ($v -is [byte[]]) { $v = @($v | ForEach-Object { [int] $_ }) }
    elseif ($v -is [string[]]) { $v = @($v) }
    return @{ existed = $true; keyExists = $true; type = $kind; value = $v }
  } finally { $k.Close() }
}

function ConvertTo-NwRegData([string] $Type, $Value) {
  switch ($Type) {
    'DWord' { $n = [int64] $Value; if ($n -gt [int32]::MaxValue) { $n -= 4294967296 }; return [int32] $n }
    'QWord' { return [int64] $Value }
    # the comma keeps PowerShell from unrolling the typed array on return
    'MultiString' { return , ([string[]] @($Value)) }
    'Binary' { return , ([byte[]] @($Value)) }
    default { return [string] $Value }
  }
}

function Test-NwRegEqual($Current, [string] $Type, $Value) {
  if (-not $Current.existed) { return $false }
  if ($Current.type -ne $Type) { return $false }
  $a = ConvertTo-NwRegData $Type $Current.value
  $b = ConvertTo-NwRegData $Type $Value
  if ($Type -in 'MultiString', 'Binary') { return ((@($a) -join "`0") -ceq (@($b) -join "`0")) }
  return ($a -ceq $b)
}

# The topmost key that does not exist yet on the way to $Key ($null if it exists).
function Get-NwRegFirstMissing([string] $Key) {
  $r = Get-NwRegBase $Key
  $parts = $r.sub -split '\\'
  for ($i = 0; $i -lt $parts.Count; $i++) {
    $sub = ($parts[0..$i] -join '\')
    $k = $r.base.OpenSubKey($sub, $false)
    if ($null -eq $k) { return "$($r.hive):\$sub" }
    $k.Close()
  }
  return $null
}

function Set-NwRegValue([string] $Key, [string] $Name, [string] $Type, $Value) {
  $r = Get-NwRegBase $Key
  if ($Type -eq 'DeleteKey') { $r.base.DeleteSubKeyTree($r.sub, $false); return }
  if ($Type -eq 'Delete') {
    $k = $r.base.OpenSubKey($r.sub, $true)
    if ($k) { try { $k.DeleteValue($Name, $false) } finally { $k.Close() } }
    return
  }
  $k = $r.base.CreateSubKey($r.sub)
  try { $k.SetValue($Name, (ConvertTo-NwRegData $Type $Value), [Microsoft.Win32.RegistryValueKind]::$Type) } finally { $k.Close() }
}

function Test-NwRegTreeEmpty([string] $Key) {
  $r = Get-NwRegBase $Key
  $k = $r.base.OpenSubKey($r.sub, $false)
  if ($null -eq $k) { return $true }
  try {
    if ($k.ValueCount -gt 0) { return $false }
    foreach ($s in $k.GetSubKeyNames()) { if (-not (Test-NwRegTreeEmpty "$Key\$s")) { return $false } }
    return $true
  } finally { $k.Close() }
}

# Remember what a changed registry value needs in order to take effect.
function Register-NwRegChange($e) {
  if ($DryRun) { return }
  if ($e.restartExplorer) { $script:Changed.explorer = $true }
  switch ("$($e.notify)") {
    'signOut' { $script:Changed.signOut = $true }
    'wallpaper' { $script:Changed.wallpaper = $true }
    'cursor' { $script:Changed.cursor = $true }
  }
}

function Show-NwRegValue($v) { if ($v -is [array]) { return '[' + ($v -join ', ') + ']' } return "$v" }

function Sync-NwRegistry($Plan, $State, [bool] $Admin) {
  $desired = @{}
  foreach ($e in @($Plan.registry)) {
    if ($null -eq $e -or [bool] $e.admin -ne $Admin) { continue }
    $id = "$($e.key)|$($e.name)"
    $desired[$id] = $true
    $label = if ($e.name -eq '') { "$($e.key)\(Default)" } else { "$($e.key)\$($e.name)" }

    if ($e.type -eq 'DeleteKey') {
      $r = Get-NwRegBase $e.key
      $k = $r.base.OpenSubKey($r.sub, $false)
      if ($k) { $k.Close(); Invoke-NwChange "delete key $($e.key)" { Set-NwRegValue $e.key '' 'DeleteKey' $null }; Register-NwRegChange $e }
      continue
    }

    $cur = Get-NwRegValue $e.key $e.name
    if (-not $State.registry.ContainsKey($id)) {
      # a key created for an earlier value counts as created for this one too
      $created = Get-NwRegFirstMissing $e.key
      if (-not $created) {
        foreach ($s in $State.registry.Values) {
          if ($s.keyCreated -and ($e.key -eq $s.keyCreated -or $e.key.StartsWith("$($s.keyCreated)\", [StringComparison]::OrdinalIgnoreCase))) { $created = $s.keyCreated; break }
        }
      }
      $State.registry[$id] = @{
        key = $e.key; name = $e.name; admin = $Admin
        existed = $cur.existed; type = $(if ($cur.existed) { $cur.type } else { $null }); value = $(if ($cur.existed) { $cur.value } else { $null })
        keyCreated = $created
        restartExplorer = [bool] $e.restartExplorer
        notify = $e.notify
      }
    }
    if ($e.type -eq 'BinaryPatch') {
      if (-not $cur.existed -or $cur.type -ne 'Binary') { Write-NwWarn "$label is not a binary value (yet); skipped"; continue }
      $bytes = @($cur.value); $off = [int] $e.value.offset; $want = @($e.value.bytes)
      if ($bytes.Count -lt $off + $want.Count) { Write-NwWarn "$label is too short to patch; skipped"; continue }
      $same = $true
      for ($i = 0; $i -lt $want.Count; $i++) { if ([int] $bytes[$off + $i] -ne [int] $want[$i]) { $same = $false } }
      if (-not $same) {
        $patched = @($bytes)
        for ($i = 0; $i -lt $want.Count; $i++) { $patched[$off + $i] = [int] $want[$i] }
        Invoke-NwChange "patch $label at byte $off to $($want -join ',')" { Set-NwRegValue $e.key $e.name 'Binary' $patched }
        Register-NwRegChange $e
      }
      continue
    }
    if ($e.type -eq 'Delete') {
      if ($cur.existed) { Invoke-NwChange "delete $label" { Set-NwRegValue $e.key $e.name 'Delete' $null }; Register-NwRegChange $e }
      continue
    }
    if (-not (Test-NwRegEqual $cur $e.type $e.value)) {
      Invoke-NwChange "set $label = $(Show-NwRegValue $e.value) ($($e.type))" { Set-NwRegValue $e.key $e.name $e.type $e.value }
      Register-NwRegChange $e
    }
  }

  # keys nix-windows created: removed once every value in them is gone, so
  # this is checked after all the removals (several values can share a key)
  $createdKeys = @{}
  foreach ($id in @($State.registry.Keys)) {
    $o = $State.registry[$id]
    if ([bool] $o.admin -ne $Admin -or $desired.ContainsKey($id)) { continue }
    if ($o.existed) {
      Invoke-NwChange "restore $($o.key)\$($o.name) = $(Show-NwRegValue $o.value)" { Set-NwRegValue $o.key $o.name $o.type $o.value }
    } else {
      Invoke-NwChange "remove $($o.key)\$($o.name)" { Set-NwRegValue $o.key $o.name 'Delete' $null }
      if ($o.keyCreated) { $createdKeys[$o.keyCreated] = $true }
    }
    Register-NwRegChange $o
    $State.registry.Remove($id)
  }
  if ($DryRun) { return }
  # the deepest first, so a created parent can go once its children have
  foreach ($k in @($createdKeys.Keys | Sort-Object Length -Descending)) {
    $r = Get-NwRegBase $k
    $h = $r.base.OpenSubKey($r.sub, $false)
    if (-not $h) { continue }
    $h.Close()
    if (Test-NwRegTreeEmpty $k) { Invoke-NwChange "remove key $k" { Set-NwRegValue $k '' 'DeleteKey' $null } }
  }
}

# --------------------------------------------------------------------------
# environment variables & PATH (written to the registry directly so that
# REG_EXPAND_SZ and unexpanded %VARS% survive, then broadcast)
# --------------------------------------------------------------------------
function Get-NwEnvKey([string] $Scope) {
  if ($Scope -eq 'Machine') { return 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Environment' }
  return 'HKCU:\Environment'
}

function Set-NwEnv([string] $Scope, [string] $Name, $Value, [string] $Type) {
  $key = Get-NwEnvKey $Scope
  if ($null -eq $Value) { Set-NwRegValue $key $Name 'Delete' $null }
  else {
    if (-not $Type) { $Type = if ("$Value".Contains('%')) { 'ExpandString' } else { 'String' } }
    Set-NwRegValue $key $Name $Type "$Value"
  }
  $script:Changed.env = $true
}

function Sync-NwEnv($Plan, $State, [bool] $Admin) {
  $scope = if ($Admin) { 'Machine' } else { 'User' }
  $desired = @{}
  foreach ($e in @($Plan.env)) {
    if ($null -eq $e -or $e.scope -ne $scope) { continue }
    $id = "$scope|$($e.name)"
    $desired[$id] = $true
    $cur = Get-NwRegValue (Get-NwEnvKey $scope) $e.name
    if (-not $State.env.ContainsKey($id)) {
      $State.env[$id] = @{ scope = $scope; name = $e.name; existed = $cur.existed; value = $(if ($cur.existed) { $cur.value } else { $null }); type = $(if ($cur.existed) { $cur.type } else { $null }) }
    }
    if ($null -eq $e.value) {
      if ($cur.existed) { Invoke-NwChange "unset $scope variable $($e.name)" { Set-NwEnv $scope $e.name $null $null } }
    } elseif (-not $cur.existed -or "$($cur.value)" -cne "$($e.value)") {
      Invoke-NwChange "set $scope variable $($e.name) = $($e.value)" { Set-NwEnv $scope $e.name $e.value $null }
    }
  }
  foreach ($id in @($State.env.Keys)) {
    $o = $State.env[$id]
    if ($o.scope -ne $scope -or $desired.ContainsKey($id)) { continue }
    if ($o.existed) { Invoke-NwChange "restore $scope variable $($o.name) = $($o.value)" { Set-NwEnv $scope $o.name $o.value $o.type } }
    else { Invoke-NwChange "unset $scope variable $($o.name)" { Set-NwEnv $scope $o.name $null $null } }
    $State.env.Remove($id)
  }
}

function Sync-NwPath([string[]] $Wanted, $State, [string] $Scope) {
  $which = if ($Scope -eq 'Machine') { 'machine' } else { 'user' }
  $key = Get-NwEnvKey $Scope
  $cur = Get-NwRegValue $key 'Path'
  $entries = @()
  if ($cur.existed -and $cur.value) { $entries = @("$($cur.value)" -split ';' | Where-Object { $_ -ne '' }) }
  $norm = { param($x) $x.TrimEnd('\').ToLowerInvariant() }

  $managed = @{}
  foreach ($m in @($State.path[$which])) { if ($m) { $managed[(& $norm $m)] = $true } }

  # Entries that were there before nix-windows and that it never added stay
  # where they are and are not claimed.
  $front = New-Object System.Collections.Generic.List[string]
  $claimed = New-Object System.Collections.Generic.List[string]
  $seen = @{}
  foreach ($w in $Wanted) {
    $f = Format-NwPathEntry $w
    $n = & $norm $f
    if ($seen.ContainsKey($n)) { continue }
    $seen[$n] = $true
    $preexisting = (@($entries | Where-Object { (& $norm $_) -eq $n }).Count -gt 0) -and -not $managed.ContainsKey($n)
    if ($preexisting) { continue }
    $front.Add($f); $claimed.Add($f)
  }
  $frontSet = @{}
  foreach ($f in $front) { $frontSet[(& $norm $f)] = $true }
  $existing = @{}
  foreach ($x in $entries) { $existing[(& $norm $x)] = $true }
  # everything else keeps its order: drop what we manage (re-added at the front
  # if still wanted) and what we just put at the front
  $rest = @($entries | Where-Object { $n = & $norm $_; -not $managed.ContainsKey($n) -and -not $frontSet.ContainsKey($n) })
  $new = @($front) + $rest
  $newText = $new -join ';'
  $oldText = $entries -join ';'
  if ($newText -cne $oldText) {
    $added = @($front | Where-Object { -not $existing.ContainsKey((& $norm $_)) })
    $removed = @($entries | Where-Object { $n = & $norm $_; $managed.ContainsKey($n) -and -not $frontSet.ContainsKey($n) })
    $what = "update $Scope PATH"
    if ($added) { $what += " (+ $($added -join ', '))" }
    if ($removed) { $what += " (- $($removed -join ', '))" }
    Invoke-NwChange $what { Set-NwEnv $Scope 'Path' $newText 'ExpandString' }
  }
  $State.path[$which] = $claimed.ToArray()
}

# Win32 calls: setting-change broadcasts, SystemParametersInfo, display modes.
function Initialize-NwNative {
  if ('NixWindows.Native' -as [type]) { return }
  Add-Type -TypeDefinition @'
using System;
using System.Collections.Generic;
using System.Runtime.InteropServices;

namespace NixWindows {
  public static class Native {
    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern IntPtr SendMessageTimeout(IntPtr hWnd, uint Msg, UIntPtr wParam, string lParam, uint fuFlags, uint uTimeout, out UIntPtr lpdwResult);

    [DllImport("user32.dll", SetLastError = true, CharSet = CharSet.Unicode)]
    public static extern bool SystemParametersInfo(uint uiAction, uint uiParam, string pvParam, uint fWinIni);

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DISPLAY_DEVICE {
      public int cb;
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string DeviceName;
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceString;
      public int StateFlags;
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceID;
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 128)] public string DeviceKey;
    }

    [StructLayout(LayoutKind.Sequential, CharSet = CharSet.Unicode)]
    public struct DEVMODE {
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmDeviceName;
      public short dmSpecVersion, dmDriverVersion, dmSize, dmDriverExtra;
      public int dmFields;
      public int dmPositionX, dmPositionY, dmDisplayOrientation, dmDisplayFixedOutput;
      public short dmColor, dmDuplex, dmYResolution, dmTTOption, dmCollate;
      [MarshalAs(UnmanagedType.ByValTStr, SizeConst = 32)] public string dmFormName;
      public short dmLogPixels;
      public int dmBitsPerPel, dmPelsWidth, dmPelsHeight, dmDisplayFlags, dmDisplayFrequency;
      public int dmICMMethod, dmICMIntent, dmMediaType, dmDitherType, dmReserved1, dmReserved2, dmPanningWidth, dmPanningHeight;
    }

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplayDevices(string lpDevice, uint iDevNum, ref DISPLAY_DEVICE lpDisplayDevice, uint dwFlags);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern bool EnumDisplaySettings(string deviceName, int modeNum, ref DEVMODE devMode);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int ChangeDisplaySettingsEx(string lpszDeviceName, ref DEVMODE lpDevMode, IntPtr hwnd, uint dwflags, IntPtr lParam);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    static extern int ChangeDisplaySettingsEx(string lpszDeviceName, IntPtr lpDevMode, IntPtr hwnd, uint dwflags, IntPtr lParam);

    static DEVMODE NewDevMode() {
      DEVMODE d = new DEVMODE();
      d.dmSize = (short) Marshal.SizeOf(typeof(DEVMODE));
      return d;
    }

    // "\\.\DISPLAY1|1|Monitor name" for each display attached to the desktop; the middle field is 1 for the primary
    public static string[] Displays() {
      List<string> r = new List<string>();
      DISPLAY_DEVICE dd = new DISPLAY_DEVICE();
      dd.cb = Marshal.SizeOf(dd);
      for (uint i = 0; EnumDisplayDevices(null, i, ref dd, 0); i++) {
        if ((dd.StateFlags & 1) != 0) {
          DISPLAY_DEVICE mon = new DISPLAY_DEVICE();
          mon.cb = Marshal.SizeOf(mon);
          string monName = EnumDisplayDevices(dd.DeviceName, 0, ref mon, 0) ? mon.DeviceString : dd.DeviceString;
          r.Add(dd.DeviceName + "|" + ((dd.StateFlags & 4) != 0 ? "1" : "0") + "|" + monName);
        }
        dd.cb = Marshal.SizeOf(dd);
      }
      return r.ToArray();
    }

    // { width, height, refresh, orientation, x, y }, or null
    public static int[] Current(string dev) {
      DEVMODE d = NewDevMode();
      if (!EnumDisplaySettings(dev, -1, ref d)) return null;
      return new int[] { d.dmPelsWidth, d.dmPelsHeight, d.dmDisplayFrequency, d.dmDisplayOrientation, d.dmPositionX, d.dmPositionY };
    }

    // distinct "WIDTHxHEIGHT@HZ" modes the display supports (as oriented now)
    public static string[] Modes(string dev) {
      List<string> r = new List<string>();
      DEVMODE d = NewDevMode();
      for (int i = 0; EnumDisplaySettings(dev, i, ref d); i++) {
        string m = d.dmPelsWidth + "x" + d.dmPelsHeight + "@" + d.dmDisplayFrequency;
        if (!r.Contains(m)) r.Add(m);
      }
      return r.ToArray();
    }

    // stages a mode (CDS_NORESET); Apply() makes all staged changes take effect
    public static int Stage(string dev, int w, int h, int hz, int orient, int x, int y, bool setPos) {
      DEVMODE d = NewDevMode();
      if (!EnumDisplaySettings(dev, -1, ref d)) return -100;
      d.dmPelsWidth = w; d.dmPelsHeight = h; d.dmDisplayFrequency = hz; d.dmDisplayOrientation = orient;
      d.dmFields = 0x80000 | 0x100000 | 0x400000 | 0x80;   // PELSWIDTH | PELSHEIGHT | DISPLAYFREQUENCY | DISPLAYORIENTATION
      if (setPos) { d.dmPositionX = x; d.dmPositionY = y; d.dmFields |= 0x20; }  // POSITION
      return ChangeDisplaySettingsEx(dev, ref d, IntPtr.Zero, 0x1 | 0x10000000, IntPtr.Zero);  // UPDATEREGISTRY | NORESET
    }

    public static int Apply() {
      return ChangeDisplaySettingsEx(null, IntPtr.Zero, IntPtr.Zero, 0, IntPtr.Zero);
    }
  }
}
'@
}

function Send-NwSettingChange([string] $Area = 'Environment') {
  Initialize-NwNative
  $r = [UIntPtr]::Zero
  [void] [NixWindows.Native]::SendMessageTimeout([IntPtr] 0xffff, 0x1A, [UIntPtr]::Zero, $Area, 2, 5000, [ref] $r)
}

# --------------------------------------------------------------------------
# wallpaper
# --------------------------------------------------------------------------
function Set-NwWallpaper([string] $Path) {
  Initialize-NwNative
  # SPI_SETDESKWALLPAPER, SPIF_UPDATEINIFILE | SPIF_SENDCHANGE; "" = no picture (solid colour)
  if (-not [NixWindows.Native]::SystemParametersInfo(0x14, 0, $Path, 3)) { throw "SystemParametersInfo refused $Path" }
}

function Sync-NwWallpaper($Plan, $State) {
  $wp = if ($Plan.display) { $Plan.display.wallpaper } else { $null }
  $cur = "$((Get-NwRegValue 'HKCU:\Control Panel\Desktop' 'Wallpaper').value)"
  if ($wp) {
    $target = if ($wp.image) { Resolve-NwPath $wp.image } else { '' }
    if ($null -eq $State.wallpaper) { $State.wallpaper = @{ original = $cur } }
    if ($target -and -not (Test-Path -LiteralPath $target) -and -not $DryRun) { Write-NwWarn "wallpaper $target does not exist; skipped"; return }
    if ($cur -ne $target -or $script:Changed.wallpaper) {
      $what = if ($target) { "set the wallpaper to $target" } else { 'use a solid-colour background' }
      Invoke-NwChange $what { Set-NwWallpaper $target }
    }
  } elseif ($null -ne $State.wallpaper) {
    $orig = "$($State.wallpaper.original)"
    Invoke-NwChange "restore the wallpaper $(if ($orig) { "($orig)" } else { '(none)' })" { Set-NwWallpaper $orig }
    $State.wallpaper = $null
  } elseif ($script:Changed.wallpaper) {
    # only the style or colour changed: re-apply the current picture
    Invoke-NwChange 'refresh the wallpaper' { Set-NwWallpaper $cur }
  }
}

# --------------------------------------------------------------------------
# display modes
# --------------------------------------------------------------------------
function Get-NwDisplays {
  Initialize-NwNative
  $i = 0
  foreach ($line in [NixWindows.Native]::Displays()) {
    $i++
    $dev, $primary, $monitor = $line -split '\|', 3
    [pscustomobject] @{ Number = $i; Device = $dev; Primary = ($primary -eq '1'); Monitor = $monitor }
  }
}

function Resolve-NwDisplay([string] $Name, $Displays) {
  if ($Name -ieq 'primary') { return ($Displays | Where-Object Primary | Select-Object -First 1).Device }
  if ($Name -match '^\d+$') { return "\\.\DISPLAY$Name" }
  return $Name
}

$NwOrientations = @{ landscape = 0; portrait = 1; landscapeFlipped = 2; portraitFlipped = 3 }

function Format-NwMode($m) {
  $o = @('landscape', 'portrait', 'landscape (flipped)', 'portrait (flipped)')[$m[3]]
  return "$($m[0])x$($m[1]) @ $($m[2]) Hz, $o, at $($m[4]),$($m[5])"
}

function Sync-NwDisplays($Plan, $State) {
  $mons = @()
  if ($Plan.display) { $mons = @($Plan.display.monitors | Where-Object { $_ }) }
  if (-not $mons.Count -and -not $State.displays.Count) { return }
  Initialize-NwNative
  $displays = @(Get-NwDisplays)
  $desired = @{}
  $script:displayStaged = $false

  foreach ($m in $mons) {
    $dev = Resolve-NwDisplay $m.name $displays
    if (-not $dev) { Write-NwWarn "no display matches '$($m.name)'"; continue }
    $cur = [NixWindows.Native]::Current($dev)
    if ($null -eq $cur) { Write-NwWarn "display $dev ('$($m.name)') is not connected; skipped"; continue }
    $desired[$dev] = $true
    if (-not $State.displays.ContainsKey($dev)) { $State.displays[$dev] = @{ mode = @($cur) } }

    $orient = if ($m.orientation) { $NwOrientations[$m.orientation] } else { $cur[3] }
    $portrait = ($orient % 2) -eq 1
    if ($m.width) {
      $w = [int] $m.width; $h = [int] $m.height
      if ($portrait) { $w, $h = $h, $w }
    } else {
      $w = $cur[0]; $h = $cur[1]
      if ((($cur[3] % 2) -eq 1) -ne $portrait) { $w, $h = $h, $w }
    }
    $hz = if ($m.refreshRate) { [int] $m.refreshRate } else { $cur[2] }
    $setPos = $null -ne $m.x
    $x = if ($setPos) { [int] $m.x } else { $cur[4] }
    $y = if ($setPos) { [int] $m.y } else { $cur[5] }
    $want = @($w, $h, $hz, $orient, $x, $y)
    if ((@($cur) -join ',') -eq ($want -join ',')) { continue }

    # check the mode exists (modes are listed as currently oriented)
    $lw, $lh = $w, $h
    if ((($cur[3] % 2) -eq 1) -ne $portrait) { $lw, $lh = $h, $w }
    $modes = @([NixWindows.Native]::Modes($dev))
    if ($modes -notcontains "${lw}x${lh}@$hz") {
      Write-Host "error: $dev doesn't support ${w}x${h} @ $hz Hz; 'nix-windows displays' lists what it does" -ForegroundColor Red
      $script:Failures++
      continue
    }
    Invoke-NwChange "set $dev to $(Format-NwMode $want)" {
      $r = [NixWindows.Native]::Stage($dev, $w, $h, $hz, $orient, $x, $y, $setPos)
      if ($r -ne 0) { throw "ChangeDisplaySettingsEx returned $r" }
      $script:displayStaged = $true
    }
  }

  foreach ($dev in @($State.displays.Keys)) {
    if ($desired.ContainsKey($dev)) { continue }
    $o = @($State.displays[$dev].mode)
    $cur = [NixWindows.Native]::Current($dev)
    if ($cur -and (@($cur) -join ',') -ne ($o -join ',')) {
      Invoke-NwChange "restore $dev to $(Format-NwMode $o)" {
        $r = [NixWindows.Native]::Stage($dev, $o[0], $o[1], $o[2], $o[3], $o[4], $o[5], $true)
        if ($r -ne 0) { throw "ChangeDisplaySettingsEx returned $r" }
        $script:displayStaged = $true
      }
    }
    $State.displays.Remove($dev)
  }

  if ($script:displayStaged) {
    $r = [NixWindows.Native]::Apply()
    if ($r -ne 0) { Write-Host "error: applying display changes returned $r" -ForegroundColor Red; $script:Failures++ }
  }
}

function Show-NwDisplays {
  Initialize-NwNative
  foreach ($d in Get-NwDisplays) {
    $cur = [NixWindows.Native]::Current($d.Device)
    Write-Host ("{0}  {1}{2}  ({3})" -f $d.Number, $d.Device, $(if ($d.Primary) { '  [primary]' } else { '' }), $d.Monitor) -ForegroundColor Cyan
    if ($cur) { Write-Host "   now:   $(Format-NwMode $cur)" }
    $byRes = [ordered] @{}
    foreach ($m in [NixWindows.Native]::Modes($d.Device)) {
      $res, $hz = $m -split '@'
      if (-not $byRes.Contains($res)) { $byRes[$res] = New-Object System.Collections.Generic.List[int] }
      if (-not $byRes[$res].Contains([int] $hz)) { $byRes[$res].Add([int] $hz) }
    }
    $sorted = $byRes.Keys | Sort-Object { $w, $h = $_ -split 'x'; - ([int] $w * [int] $h) }
    Write-Host '   modes:'
    foreach ($res in $sorted) { Write-Host ("     {0,-11} {1} Hz" -f $res, (($byRes[$res] | Sort-Object -Descending) -join ', ')) }
  }
}

# --------------------------------------------------------------------------
# power (powercfg)
# --------------------------------------------------------------------------
function Get-NwActiveScheme {
  $out = (& powercfg /getactivescheme | Out-String)
  if ($out -match '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') { return $Matches[1].ToLower() }
  return $null
}

# { ac; dc } of a setting in the active plan, or $null if powercfg hides it
function Get-NwPowerValue([string] $Sub, [string] $Setting) {
  $out = (& powercfg /query SCHEME_CURRENT $Sub $Setting 2>$null | Out-String)
  # the last two hex numbers are the AC and DC indices (works in any UI language)
  $hex = @([regex]::Matches($out, '0x[0-9a-fA-F]+') | ForEach-Object { $_.Value })
  if ($LASTEXITCODE -ne 0 -or $hex.Count -lt 2) { return $null }
  return @{ ac = [Convert]::ToInt64($hex[-2], 16); dc = [Convert]::ToInt64($hex[-1], 16) }
}

function Set-NwPowerValue([string] $Sub, [string] $Setting, $Ac, $Dc) {
  if ($null -ne $Ac) { & powercfg /setacvalueindex SCHEME_CURRENT $Sub $Setting $Ac; if ($LASTEXITCODE -ne 0) { throw "powercfg /setacvalueindex $Sub $Setting failed" } }
  if ($null -ne $Dc) { & powercfg /setdcvalueindex SCHEME_CURRENT $Sub $Setting $Dc; if ($LASTEXITCODE -ne 0) { throw "powercfg /setdcvalueindex $Sub $Setting failed" } }
  $script:powerTouched = $true
}

function Set-NwPowerScheme([string] $Guid, $State) {
  $g = $Guid.ToLower()
  if ($State.power.duplicates.ContainsKey($g)) { $g = $State.power.duplicates[$g] }
  & powercfg /setactive $g 2>$null | Out-Null
  if ($LASTEXITCODE -eq 0) { return }
  # a built-in plan this PC hides (High/Ultimate performance): make a copy of it
  $out = (& powercfg /duplicatescheme $Guid | Out-String)
  if ($out -notmatch '([0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12})') { throw "powercfg could not create plan $Guid" }
  $State.power.duplicates[$Guid.ToLower()] = $Matches[1].ToLower()
  & powercfg /setactive $Matches[1] | Out-Null
  if ($LASTEXITCODE -ne 0) { throw "powercfg /setactive $($Matches[1]) failed" }
}

function Sync-NwPower($Plan, $State) {
  $p = $Plan.power
  $settings = @()
  if ($p) { $settings = @($p.settings | Where-Object { $_ }) }
  $planWanted = $p -and $p.plan
  $script:powerTouched = $false
  if (-not (Get-Command powercfg -ErrorAction SilentlyContinue)) { Write-NwWarn 'powercfg not found; skipping power settings'; return }
  if (-not $planWanted -and -not $settings.Count -and -not $State.power.settings.Count -and -not $State.power.ContainsKey('plan')) { return }

  if ($planWanted) {
    $active = Get-NwActiveScheme
    if (-not $State.power.ContainsKey('plan')) { $State.power.plan = $active }
    $want = $p.plan.ToLower()
    $wantResolved = if ($State.power.duplicates.ContainsKey($want)) { $State.power.duplicates[$want] } else { $want }
    if ($active -ne $wantResolved) { Invoke-NwChange "switch the power plan to $($p.plan)" { Set-NwPowerScheme $p.plan $State } }
  } elseif ($State.power.ContainsKey('plan')) {
    $orig = $State.power.plan
    if ($orig -and (Get-NwActiveScheme) -ne $orig) { Invoke-NwChange "restore the power plan $orig" { Set-NwPowerScheme $orig $State } }
    $State.power.Remove('plan')
  }

  $desired = @{}
  foreach ($s in $settings) {
    $id = "$($s.subgroup)/$($s.setting)"
    $desired[$id] = $true
    $cur = Get-NwPowerValue $s.subgroup $s.setting
    if (-not $State.power.settings.ContainsKey($id)) {
      $State.power.settings[$id] = @{ subgroup = $s.subgroup; setting = $s.setting; label = $s.label; ac = $(if ($cur) { $cur.ac }); dc = $(if ($cur) { $cur.dc }) }
    }
    $acChange = $null -ne $s.ac -and (-not $cur -or $cur.ac -ne [int64] $s.ac)
    $dcChange = $null -ne $s.dc -and (-not $cur -or $cur.dc -ne [int64] $s.dc)
    if ($acChange -or $dcChange) {
      $parts = @()
      if ($acChange) { $parts += "plugged in: $($s.ac)" }
      if ($dcChange) { $parts += "on battery: $($s.dc)" }
      Invoke-NwChange "set power setting '$($s.label)' ($($parts -join ', '))" {
        Set-NwPowerValue $s.subgroup $s.setting $(if ($acChange) { $s.ac }) $(if ($dcChange) { $s.dc })
      }
    }
  }
  foreach ($id in @($State.power.settings.Keys)) {
    if ($desired.ContainsKey($id)) { continue }
    $o = $State.power.settings[$id]
    if ($null -ne $o.ac -or $null -ne $o.dc) {
      Invoke-NwChange "restore power setting '$($o.label)'" { Set-NwPowerValue $o.subgroup $o.setting $o.ac $o.dc }
    }
    $State.power.settings.Remove($id)
  }
  if ($script:powerTouched) { & powercfg /setactive SCHEME_CURRENT | Out-Null }
}

function Sync-NwHibernate($Plan, $State) {
  $want = if ($Plan.power) { $Plan.power.hibernate } else { $null }
  $cur = (Get-NwRegValue 'HKLM:\SYSTEM\CurrentControlSet\Control\Power' 'HibernateEnabled')
  $on = $cur.existed -and [int] $cur.value -eq 1
  if ($null -ne $want) {
    if (-not $State.power.ContainsKey('hibernate')) { $State.power.hibernate = $on }
    if ([bool] $want -ne $on) {
      Invoke-NwChange "turn hibernation $(if ($want) { 'on' } else { 'off' })" { & powercfg /hibernate $(if ($want) { 'on' } else { 'off' }); if ($LASTEXITCODE -ne 0) { throw 'powercfg /hibernate failed' } }
    }
  } elseif ($State.power.ContainsKey('hibernate')) {
    $orig = [bool] $State.power.hibernate
    if ($orig -ne $on) { Invoke-NwChange "turn hibernation back $(if ($orig) { 'on' } else { 'off' })" { & powercfg /hibernate $(if ($orig) { 'on' } else { 'off' }) } }
    $State.power.Remove('hibernate')
  }
}

# --------------------------------------------------------------------------
# files and profile blocks
# --------------------------------------------------------------------------
function Get-NwFreeBackupPath([string] $Target) {
  $b = "$Target.nixwin-backup"
  if (-not (Test-Path -LiteralPath $b)) { return $b }
  return "$Target.nixwin-backup-$(Get-Date -Format yyyyMMddHHmmss)"
}

function Write-NwManagedFile($f, [string] $Target) {
  if (Test-Path -LiteralPath $Target) { Remove-Item -LiteralPath $Target -Recurse -Force }
  $dir = Split-Path -Parent $Target
  if (-not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
  if ($null -ne $f.text) { Write-NwText $Target $f.text }
  else { Copy-Item -LiteralPath (Resolve-NwPath $f.source) -Destination $Target -Recurse -Force }
}

function Sync-NwFiles($Plan, $State) {
  $desired = @{}
  foreach ($f in @($Plan.files)) {
    if ($null -eq $f) { continue }
    $target = Resolve-NwPath $f.target
    $desired[$target.ToLowerInvariant()] = $true
    if ($null -ne $f.text) { $want = Get-NwBytesHash ($Utf8NoBom.GetBytes($f.text)) }
    else {
      $src = Resolve-NwPath $f.source
      if (-not (Test-Path -LiteralPath $src)) { Write-NwWarn "source $src for $target does not exist; skipped"; continue }
      $want = Get-NwPathHash $src
    }
    $have = Get-NwPathHash $target
    $known = $State.files[$target]
    if ($known) {
      if ($have -eq $want) { continue }
      if ($null -ne $have -and $have -ne $known.hash -and -not $f.force) {
        $b = Get-NwFreeBackupPath $target
        Write-NwWarn "$target was changed outside nix-windows; keeping that copy as $b"
        Invoke-NwChange "move $target to $b" { Move-Item -LiteralPath $target -Destination $b }
      }
      Invoke-NwChange "write $target" { Write-NwManagedFile $f $target }
      $known.hash = $want
    } else {
      $backup = $null
      if ($null -ne $have -and $have -ne $want) {
        if ($f.force) { Invoke-NwChange "replace $target" { Write-NwManagedFile $f $target } }
        else {
          $backup = Get-NwFreeBackupPath $target
          Invoke-NwChange "move existing $target to $backup" { Move-Item -LiteralPath $target -Destination $backup }
          Invoke-NwChange "write $target" { Write-NwManagedFile $f $target }
        }
      } elseif ($null -eq $have) {
        Invoke-NwChange "write $target" { Write-NwManagedFile $f $target }
      }
      $State.files[$target] = @{ hash = $want; backup = $backup }
    }
  }
  foreach ($t in @($State.files.Keys)) {
    if ($desired.ContainsKey($t.ToLowerInvariant())) { continue }
    $o = $State.files[$t]
    $have = Get-NwPathHash $t
    if ($null -ne $have -and $have -ne $o.hash) {
      Write-NwWarn "$t was changed since nix-windows wrote it; leaving it in place, no longer managed"
    } elseif ($null -ne $have) {
      Invoke-NwChange "remove $t" { Remove-Item -LiteralPath $t -Recurse -Force }
    }
    if ($o.backup -and (Test-Path -LiteralPath $o.backup) -and -not (Test-Path -LiteralPath $t)) {
      Invoke-NwChange "put back $t from $($o.backup)" { Move-Item -LiteralPath $o.backup -Destination $t }
    }
    $State.files.Remove($t)
  }
}

function Set-NwBlock([string] $Target, [string] $Marker, [string] $Text) {
  $begin = "# >>> $Marker >>>"
  $end = "# <<< $Marker <<<"
  $content = if (Test-Path -LiteralPath $Target) { [IO.File]::ReadAllText($Target) } else { '' }
  $pattern = '(?s)\r?\n?' + [regex]::Escape($begin) + '.*?' + [regex]::Escape($end) + '\r?\n?'
  $stripped = [regex]::Replace($content, $pattern, "`r`n").TrimEnd()
  if ($Text) {
    $block = "$begin`r`n# Managed by nix-windows: edit your configuration, not this block.`r`n$($Text.Replace("`r`n", "`n").Replace("`n", "`r`n"))`r`n$end"
    $new = if ($stripped) { "$stripped`r`n`r`n$block`r`n" } else { "$block`r`n" }
  } else { $new = if ($stripped) { "$stripped`r`n" } else { '' } }
  return @{ old = $content; new = $new }
}

function Sync-NwBlocks($Plan, $State) {
  $desired = @{}
  foreach ($b in @($Plan.blocks)) {
    if ($null -eq $b) { continue }
    $target = Resolve-NwPath $b.target
    $desired[$target.ToLowerInvariant()] = $true
    $r = Set-NwBlock $target $b.marker $b.text
    if ($r.new -cne $r.old) {
      $enc = if ($target -like '*.ps1') { $Utf8Bom } else { $Utf8NoBom }
      Invoke-NwChange "update the nix-windows block in $target" { Write-NwText $target $r.new $enc }
    }
    $State.blocks[$target] = $b.marker
  }
  foreach ($t in @($State.blocks.Keys)) {
    if ($desired.ContainsKey($t.ToLowerInvariant())) { continue }
    if (Test-Path -LiteralPath $t) {
      $r = Set-NwBlock $t $State.blocks[$t] ''
      if ($r.new -cne $r.old) { Invoke-NwChange "remove the nix-windows block from $t" { Write-NwText $t $r.new $Utf8Bom } }
    }
    $State.blocks.Remove($t)
  }
}

# --------------------------------------------------------------------------
# winget
# --------------------------------------------------------------------------
function Test-NwWingetInstalled($p) {
  $wa = @('list', '--id', $p.id, '--exact', '--accept-source-agreements', '--disable-interactivity')
  if ($p.source) { $wa += @('--source', $p.source) }
  & winget @wa *> $null
  return ($LASTEXITCODE -eq 0)
}

function Sync-NwWinget($Plan, $State) {
  $w = $Plan.winget
  if ($null -eq $w -or -not $w.enable) { return }
  $hasWork = (Get-NwCount $w.packages) -gt 0 -or $State.winget.Count -gt 0
  if (-not $hasWork) { return }
  if (-not (Get-Command winget -ErrorAction SilentlyContinue)) { Write-NwWarn 'winget not found; skipping winget packages'; return }

  $desired = @{}
  foreach ($p in @($w.packages)) {
    if ($null -eq $p) { continue }
    $id = $p.id.ToLowerInvariant()
    $desired[$id] = $true
    $installed = Test-NwWingetInstalled $p
    if (-not $State.winget.ContainsKey($id)) { $State.winget[$id] = @{ id = $p.id; installedByUs = -not $installed } }
    if (-not $installed) {
      $a = @('install', '--id', $p.id, '--exact', '--source', $p.source, '--accept-package-agreements', '--accept-source-agreements', '--disable-interactivity')
      if ($p.version) { $a += @('--version', $p.version) }
      if ($p.scope) { $a += @('--scope', $p.scope) }
      if ($p.override) { $a += @('--override', $p.override) }
      $a += @($p.extraArgs)
      Invoke-NwChange "install $($p.id)$(if ($p.version) { " $($p.version)" })" {
        & winget @a
        if ($LASTEXITCODE -ne 0) { Write-NwWarn "winget install $($p.id) exited with $LASTEXITCODE" }
      }
    } elseif ($w.upgrade -and -not $p.version) {
      Invoke-NwChange "upgrade $($p.id) if there is a newer version" {
        & winget upgrade --id $p.id --exact --source $p.source --accept-package-agreements --accept-source-agreements --disable-interactivity *> $null
      }
    }
  }
  foreach ($id in @($State.winget.Keys)) {
    if ($desired.ContainsKey($id)) { continue }
    $o = $State.winget[$id]
    if ($w.cleanup -eq 'uninstall' -and $o.installedByUs) {
      Invoke-NwChange "uninstall $($o.id)" {
        & winget uninstall --id $o.id --exact --accept-source-agreements --disable-interactivity
        if ($LASTEXITCODE -ne 0) { Write-NwWarn "winget uninstall $($o.id) exited with $LASTEXITCODE" }
      }
    }
    $State.winget.Remove($id)
  }
}

# --------------------------------------------------------------------------
# nix packages (nova-nix)
# --------------------------------------------------------------------------
function Sync-NwNixPackages($Plan, $State) {
  $n = $Plan.nix
  $bins = New-Object System.Collections.Generic.List[string]
  $desired = @{}
  $roots = Join-Path $StateDir 'gcroots'
  $pkgs = @()
  if ($n) { $pkgs = @($n.packages | Where-Object { $_ }) }
  if ($pkgs.Count -gt 0) {
    $nova = Find-NovaNix $n.executable
    if (-not (Test-Path -LiteralPath $roots)) { New-Item -ItemType Directory -Force -Path $roots | Out-Null }
  }
  foreach ($p in $pkgs) {
    if ($null -eq $p) { continue }
    $file = if ($p.file -match '^<.*>$') { $p.file } else { Resolve-NwPath $p.file }
    $id = "$($p.file)#$($p.attr)"
    $desired[$id] = $true
    $link = Join-Path $roots (($p.attr -replace '[^A-Za-z0-9._-]', '_') + '-' + (Get-NwBytesHash ($Utf8NoBom.GetBytes($id))).Substring(0, 8))
    if ($DryRun) { Write-Host "    would build $($p.attr) from $($p.file) with nova-nix" -ForegroundColor DarkGray; continue }
    Write-NwInfo "building $($p.attr) from $($p.file)"
    $out = & $nova build $file -A $p.attr --out-link $link
    if ($LASTEXITCODE -ne 0) {
      Write-NwWarn "nova-nix could not make the $($p.attr) link (Developer Mode off?); building without a GC root"
      $out = & $nova build $file -A $p.attr --no-out-link
    }
    $lines = @($out | Where-Object { $_ -match '\S' })
    if ($LASTEXITCODE -ne 0 -or -not $lines.Count) { Write-NwWarn "building $($p.attr) failed"; continue }
    $path = Resolve-NwPath ("$($lines[-1])".Trim())
    $State.nix[$id] = @{ out = $path; link = $link }
    $bin = Join-Path $path 'bin'
    if (Test-Path -LiteralPath $bin) { $bins.Add($bin) } else { $bins.Add($path) }
  }
  foreach ($id in @($State.nix.Keys)) {
    if ($desired.ContainsKey($id)) {
      if ($DryRun) { $o = $State.nix[$id]; $b = Join-Path $o.out 'bin'; $bins.Add($(if (Test-Path -LiteralPath $b) { $b } else { $o.out })) }
      continue
    }
    $o = $State.nix[$id]
    if ($o.link -and (Test-Path -LiteralPath $o.link)) {
      Invoke-NwChange "drop the GC root for $id" { (Get-Item -LiteralPath $o.link -Force).Delete() }
    }
    $State.nix.Remove($id)
  }
  return , $bins.ToArray()
}

# --------------------------------------------------------------------------
# services and features (elevated)
# --------------------------------------------------------------------------
function Get-NwServiceStartup([string] $Name) {
  $s = Get-CimInstance Win32_Service -Filter "Name='$($Name.Replace("'", "''"))'"
  if (-not $s) { return $null }
  switch ($s.StartMode) {
    'Auto' { if ($s.PSObject.Properties['DelayedAutoStart'] -and $s.DelayedAutoStart) { 'AutomaticDelayedStart' } else { 'Automatic' } }
    'Manual' { 'Manual' }
    'Disabled' { 'Disabled' }
    default { $s.StartMode }
  }
}

function Set-NwServiceStartup([string] $Name, [string] $Startup) {
  $sc = switch ($Startup) { 'Automatic' { 'auto' } 'AutomaticDelayedStart' { 'delayed-auto' } 'Manual' { 'demand' } 'Disabled' { 'disabled' } }
  & sc.exe config $Name start= $sc | Out-Null
  if ($LASTEXITCODE -ne 0) { Write-NwWarn "sc.exe config $Name failed ($LASTEXITCODE)" }
}

function Sync-NwServices($Plan, $State) {
  $desired = @{}
  foreach ($s in @($Plan.services)) {
    if ($null -eq $s) { continue }
    $desired[$s.name.ToLowerInvariant()] = $true
    $cur = Get-NwServiceStartup $s.name
    if ($null -eq $cur) { Write-NwWarn "service $($s.name) not found"; continue }
    if (-not $State.services.ContainsKey($s.name)) { $State.services[$s.name] = @{ startup = $cur } }
    if ($s.startup -and $s.startup -ne $cur) {
      Invoke-NwChange "set service $($s.name) startup to $($s.startup)" { Set-NwServiceStartup $s.name $s.startup }
    }
    if ($s.state) {
      $svc = Get-Service -Name $s.name
      if ($s.state -eq 'Running' -and $svc.Status -ne 'Running') { Invoke-NwChange "start service $($s.name)" { Start-Service -Name $s.name } }
      if ($s.state -eq 'Stopped' -and $svc.Status -ne 'Stopped') { Invoke-NwChange "stop service $($s.name)" { Stop-Service -Name $s.name -Force } }
    }
  }
  foreach ($name in @($State.services.Keys)) {
    if ($desired.ContainsKey($name.ToLowerInvariant())) { continue }
    $o = $State.services[$name]
    $cur = Get-NwServiceStartup $name
    if ($cur -and $o.startup -and $cur -ne $o.startup) {
      Invoke-NwChange "restore service $name startup to $($o.startup)" { Set-NwServiceStartup $name $o.startup }
    }
    $State.services.Remove($name)
  }
}

function Sync-NwFeatures($Plan) {
  $admin = Test-NwAdmin
  foreach ($f in @($Plan.features)) {
    if ($null -eq $f) { continue }
    if (-not $admin) {
      # querying features needs elevation too; a dry run only lists them
      Write-Host "    would make sure $($f.kind) $($f.name) is $(if ($f.enable) { 'on' } else { 'off' })" -ForegroundColor DarkGray
      continue
    }
    if ($f.kind -eq 'capability') {
      $c = Get-WindowsCapability -Online -Name $f.name
      if (-not $c) { Write-NwWarn "capability $($f.name) not found"; continue }
      $on = $c.State -eq 'Installed'
      if ($f.enable -and -not $on) { Invoke-NwChange "add capability $($f.name)" { $r = Add-WindowsCapability -Online -Name $f.name; if ($r.RestartNeeded) { $script:Notes.Add("restart to finish adding $($f.name)") } } }
      if (-not $f.enable -and $on) { Invoke-NwChange "remove capability $($f.name)" { $r = Remove-WindowsCapability -Online -Name $f.name; if ($r.RestartNeeded) { $script:Notes.Add("restart to finish removing $($f.name)") } } }
    } else {
      $o = Get-WindowsOptionalFeature -Online -FeatureName $f.name
      if (-not $o) { Write-NwWarn "optional feature $($f.name) not found"; continue }
      $on = "$($o.State)" -eq 'Enabled'
      if ($f.enable -and -not $on) { Invoke-NwChange "enable feature $($f.name)" { $r = Enable-WindowsOptionalFeature -Online -FeatureName $f.name -All -NoRestart; if ($r.RestartNeeded) { $script:Notes.Add("restart to finish enabling $($f.name)") } } }
      if (-not $f.enable -and $on) { Invoke-NwChange "disable feature $($f.name)" { $r = Disable-WindowsOptionalFeature -Online -FeatureName $f.name -NoRestart; if ($r.RestartNeeded) { $script:Notes.Add("restart to finish disabling $($f.name)") } } }
    }
  }
}

function Invoke-NwScripts($Plan, [string] $Phase, [bool] $Elevated) {
  if ($null -eq $Plan.activation) { return }
  foreach ($s in @($Plan.activation[$Phase] | Sort-Object { $_.name })) {
    if ($null -eq $s -or [bool] $s.elevated -ne $Elevated) { continue }
    if ($DryRun) { Write-Host "    would run activation script '$($s.name)'" -ForegroundColor DarkGray; continue }
    Write-NwInfo "running activation script '$($s.name)'"
    try { & ([scriptblock]::Create($s.text)) } catch { Write-NwWarn "activation script '$($s.name)' failed: $_" }
  }
}

# --------------------------------------------------------------------------
# activation
# --------------------------------------------------------------------------
function Test-NwPlanNeedsAdmin($Plan) {
  if (Get-NwCount ($Plan.registry | Where-Object { $_ -and $_.admin })) { return $true }
  if (Get-NwCount ($Plan.env | Where-Object { $_ -and $_.scope -eq 'Machine' })) { return $true }
  if ($Plan.path -and (Get-NwCount $Plan.path.machine)) { return $true }
  if ((Get-NwCount $Plan.services) -or (Get-NwCount $Plan.features)) { return $true }
  if ($Plan.power -and $null -ne $Plan.power.hibernate) { return $true }
  if ($Plan.activation) { foreach ($ph in 'pre', 'post') { if (Get-NwCount ($Plan.activation[$ph] | Where-Object { $_ -and $_.elevated })) { return $true } } }
  return $false
}

function Test-NwStateHasAdmin($State) {
  if (Get-NwCount ($State.registry.Values | Where-Object { $_.admin })) { return $true }
  if (Get-NwCount ($State.env.Values | Where-Object { $_.scope -eq 'Machine' })) { return $true }
  if ((Get-NwCount $State.path.machine) -or $State.services.Count) { return $true }
  if ($State.power.ContainsKey('hibernate')) { return $true }
  return $false
}

function Invoke-NwAdminPhase($Plan, $State) {
  Write-NwStep 'applying machine-wide settings'
  Invoke-NwScripts $Plan 'pre' $true
  Sync-NwRegistry $Plan $State $true
  Sync-NwEnv $Plan $State $true
  $mp = if ($Plan.path) { @($Plan.path.machine) } else { @() }
  Sync-NwPath ([string[]] @($mp | Where-Object { $_ })) $State 'Machine'
  Sync-NwServices $Plan $State
  Sync-NwHibernate $Plan $State
  Sync-NwFeatures $Plan
  Invoke-NwScripts $Plan 'post' $true
}

function Invoke-NwActivate([string] $PlanPath) {
  $plan = Read-NwJson $PlanPath
  $state = Read-NwState
  if (-not $DryRun -and -not (Test-Path -LiteralPath $StateDir)) { New-Item -ItemType Directory -Force -Path $StateDir | Out-Null }

  Write-NwStep 'applying user settings'
  Invoke-NwScripts $plan 'pre' $false
  Sync-NwWinget $plan $state
  $bins = Sync-NwNixPackages $plan $state
  Sync-NwEnv $plan $state $false
  $up = if ($plan.path) { @($plan.path.user) } else { @() }
  Sync-NwPath ([string[]] (@($bins) + @($up | Where-Object { $_ }))) $state 'User'
  Sync-NwRegistry $plan $state $false
  Sync-NwFiles $plan $state
  Sync-NwBlocks $plan $state
  Sync-NwWallpaper $plan $state
  Sync-NwDisplays $plan $state
  Sync-NwPower $plan $state
  Save-NwState $state

  $needAdmin = (Test-NwPlanNeedsAdmin $plan) -or (Test-NwStateHasAdmin $state)
  if ($needAdmin) {
    if (Test-NwAdmin) {
      Invoke-NwAdminPhase $plan $state
      Save-NwState $state
    } elseif ($DryRun) {
      # reading is enough for a dry run, and needs no elevation
      try { Invoke-NwAdminPhase $plan $state } catch { Write-NwWarn "could not inspect machine-wide settings: $_" }
    } elseif ($NoElevate) {
      Write-NwWarn 'skipping machine-wide settings (-NoElevate); run again from an Administrator shell to apply them'
    } else {
      Write-NwStep 'machine-wide settings need Administrator; asking for elevation'
      $log = Join-Path $StateDir 'last-elevated.log'
      $exe = (Get-Process -Id $PID).Path
      $argLine = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" activate-elevated -PlanFile `"$PlanPath`" -StateDir `"$StateDir`""
      try {
        $p = Start-Process -FilePath $exe -ArgumentList $argLine -Verb RunAs -Wait -PassThru -WindowStyle Hidden
        # show the elevated run's own lines from its transcript, not the header
        if (Test-Path -LiteralPath $log) { Get-Content -LiteralPath $log | Where-Object { $_ -match '^(==>|    |warning:|note:|error:)' } | ForEach-Object { Write-Host $_ } }
        if ($p.ExitCode -ne 0) { Write-NwWarn "the elevated part exited with $($p.ExitCode)" }
      } catch { Write-NwWarn "elevation was refused; machine-wide settings were not applied ($_)" }
      $state = Read-NwState
    }
  }

  Invoke-NwScripts $plan 'post' $false

  if ($script:Changed.env -and -not $DryRun) { Send-NwSettingChange; $script:Notes.Add('environment changed: open a new terminal to see it') }
  if ($script:Changed.cursor -and -not $DryRun) {
    Initialize-NwNative
    [void] [NixWindows.Native]::SystemParametersInfo(0x57, 0, $null, 3)   # SPI_SETCURSORS: reload pointer settings
  }
  if ($script:Changed.signOut) { Send-NwSettingChange 'Policy'; $script:Notes.Add('some settings take effect after you sign out and back in') }
  if ($script:Changed.explorer -and -not $DryRun) {
    if ($NoRestartExplorer) { $script:Notes.Add('Explorer settings changed: sign out or restart Explorer to see them') }
    else {
      Write-NwInfo 'restarting Explorer to apply its settings'
      Stop-Process -Name explorer -Force -ErrorAction SilentlyContinue
      Start-Sleep -Seconds 2
      if (-not (Get-Process explorer -ErrorAction SilentlyContinue)) { Start-Process explorer.exe }
    }
  }
  foreach ($n in $script:Notes) { Write-Host "note: $n" -ForegroundColor Green }
  if ($script:Failures) { Write-Host "$($script:Failures) change(s) failed; see the errors above" -ForegroundColor Red; exit 1 }
}

# --------------------------------------------------------------------------
# commands
# --------------------------------------------------------------------------
function Show-NwPlanSummary($Plan) {
  $w = if ($Plan.winget) { Get-NwCount $Plan.winget.packages } else { 0 }
  $n = if ($Plan.nix) { Get-NwCount $Plan.nix.packages } else { 0 }
  $pu = if ($Plan.path) { Get-NwCount $Plan.path.user } else { 0 }
  Write-NwInfo ("winget packages: {0}   nix packages: {1}   env vars: {2}   PATH entries: {3}" -f $w, $n, (Get-NwCount $Plan.env), $pu)
  Write-NwInfo ("registry values: {0}   files: {1}   profile blocks: {2}   services: {3}   features: {4}" -f (Get-NwCount $Plan.registry), (Get-NwCount $Plan.files), (Get-NwCount $Plan.blocks), (Get-NwCount $Plan.services), (Get-NwCount $Plan.features))
  if (Test-NwPlanNeedsAdmin $Plan) { Write-NwInfo 'needs Administrator for part of it' }
}

function Invoke-NwSwitch {
  $json = Invoke-NwEval
  $plan = ConvertTo-NwHashtable (ConvertFrom-Json $json)
  Show-NwPlanSummary $plan
  if ($DryRun) {
    $tmp = Join-Path $env:TEMP "nix-windows-dry-$PID.json"
    Write-NwText $tmp $json
    try { Invoke-NwActivate $tmp } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    return
  }
  if (-not (Test-Path -LiteralPath $GenDir)) { New-Item -ItemType Directory -Force -Path $GenDir | Out-Null }
  $last = @(Get-NwGenerations | Select-Object -Last 1)
  $n = if ($last.Count) { [int] $last[0].BaseName + 1 } else { 1 }
  $genFile = Join-Path $GenDir "$n.json"
  Write-NwText $genFile $json
  Set-NwCurrentGeneration $n
  Write-NwStep "activating generation $n"
  Invoke-NwActivate $genFile
}

function Invoke-NwSwitchGeneration([int] $n) {
  $genFile = Join-Path $GenDir "$n.json"
  if (-not (Test-Path -LiteralPath $genFile)) { throw "no generation $n (see: nix-windows generations)" }
  if (-not $DryRun) { Set-NwCurrentGeneration $n }
  Write-NwStep "activating generation $n"
  Invoke-NwActivate $genFile
}

function Invoke-NwInit {
  $p = Get-NwConfigPath
  if (Test-Path -LiteralPath $p) { Write-NwInfo "$p already exists; leaving it alone"; return }
  $text = [IO.File]::ReadAllText((Join-Path $RepoRoot 'examples\configuration.nix'))
  Write-NwText $p $text
  Write-NwStep "wrote $p"
  Write-NwInfo 'edit it, then run: nix-windows switch -DryRun   and   nix-windows switch'
}

function Invoke-NwDoctor {
  $ok = $true
  function Show-Check([string] $name, [bool] $pass, [string] $hint) {
    if ($pass) { Write-Host "  [ok]   $name" -ForegroundColor Green } else { Write-Host "  [fix]  $name  -> $hint" -ForegroundColor Yellow; $script:doctorFailed = $true }
  }
  $script:doctorFailed = $false
  $nova = $null; try { $nova = Find-NovaNix } catch { }
  Show-Check 'nova-nix installed' ([bool] $nova) 'run install.ps1'
  if ($nova) {
    $v = (& $nova eval --expr '1 + 2' 2>$null | Out-String).Trim()
    Show-Check "nova-nix evaluates ($nova)" ($v -eq '3') 'nova-nix eval --expr "1 + 2" should print 3'
  }
  $dev = (Get-NwRegValue 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\AppModelUnlock' 'AllowDevelopmentWithoutDevLicense')
  Show-Check 'Developer Mode (store symlinks)' ($dev.existed -and $dev.value -eq 1) 'Settings > System > For developers, or windows.defaults.system.developerMode = true'
  Show-Check 'store directory C:\nix' (Test-Path -LiteralPath "$StoreDrive\nix") 'created by the first nova-nix build'
  Show-Check 'winget' ([bool] (Get-Command winget -ErrorAction SilentlyContinue)) 'install App Installer from the Microsoft Store'
  $cfg = Get-NwConfigPath
  Show-Check "configuration ($cfg)" (Test-Path -LiteralPath $cfg) 'nix-windows init'
  Write-Host "  state: $StateDir   generation: $(Get-NwCurrentGeneration)   elevated: $(Test-NwAdmin)"
  if ($script:doctorFailed) { exit 1 }
}

# Regenerate the option reference from the modules, then rebuild the docs site.
function Invoke-NwDocs {
  $nova = Find-NovaNix
  Write-NwStep 'evaluating every option declaration'
  $out = & $nova eval --strict (Join-Path $RepoRoot 'docs\options.nix')
  if ($LASTEXITCODE -ne 0) { throw "evaluating docs\options.nix failed ($LASTEXITCODE)" }
  $text = ($out | Out-String).Trim()
  if (-not $text.StartsWith('[')) { $text = ConvertFrom-NixString $text }
  $opts = ConvertFrom-Json $text   # (one array object in 5.1: @() around it would count 1)
  # indented, so that changes to it read well in a diff
  Write-NwText (Join-Path $RepoRoot 'docs\options.json') ((ConvertTo-NwJsonText (ConvertTo-NwHashtable $opts)) + "`n")
  Write-NwInfo "wrote docs\options.json ($($opts.Count) options)"
  $node = Get-Command node -ErrorAction SilentlyContinue
  if (-not $node) { Write-NwWarn 'node not found; run node docs\build.mjs to rebuild the site'; return }
  & $node.Source (Join-Path $RepoRoot 'docs\build.mjs')
}

switch ($Command) {
  'init' { Invoke-NwInit }
  'build' {
    $json = Invoke-NwEval
    Write-NwText (Join-Path $StateDir 'last-build.json') $json
    Show-NwPlanSummary (ConvertTo-NwHashtable (ConvertFrom-Json $json))
    Write-NwInfo "plan written to $(Join-Path $StateDir 'last-build.json'); run 'nix-windows switch -DryRun' to see the changes"
  }
  'switch' { Invoke-NwSwitch }
  'switch-generation' { Invoke-NwSwitchGeneration ([int] $Argument) }
  'rollback' {
    $cur = Get-NwCurrentGeneration
    $prev = @(Get-NwGenerations | Where-Object { [int] $_.BaseName -lt $cur } | Select-Object -Last 1)
    if (-not $prev.Count) { throw "no generation before $cur" }
    Invoke-NwSwitchGeneration ([int] $prev[0].BaseName)
  }
  'generations' {
    $cur = Get-NwCurrentGeneration
    foreach ($g in Get-NwGenerations) {
      $mark = if ([int] $g.BaseName -eq $cur) { '  (current)' } else { '' }
      '{0,5}   {1:yyyy-MM-dd HH:mm:ss}{2}' -f [int] $g.BaseName, $g.LastWriteTime, $mark
    }
  }
  'plan' {
    $f = Join-Path $GenDir "$(Get-NwCurrentGeneration).json"
    if (Test-Path -LiteralPath $f) { ConvertFrom-Json ([IO.File]::ReadAllText($f)) | ConvertTo-Json -Depth 32 } else { throw 'no current generation' }
  }
  'gc' {
    $cur = Get-NwCurrentGeneration
    foreach ($g in Get-NwGenerations) { if ([int] $g.BaseName -ne $cur) { Invoke-NwChange "delete generation $($g.BaseName)" { Remove-Item -LiteralPath $g.FullName } } }
    $nova = Find-NovaNix
    if (-not $DryRun) { & $nova store gc }
  }
  'doctor' { Invoke-NwDoctor }
  'displays' { Show-NwDisplays }
  'docs' { Invoke-NwDocs }
  'flake' { Invoke-NwFlakeCommand }
  'activate' {
    if (-not $PlanFile) { throw 'activate needs -PlanFile' }
    Invoke-NwActivate (Resolve-Path -LiteralPath $PlanFile).ProviderPath
  }
  'activate-elevated' {
    $log = Join-Path $StateDir 'last-elevated.log'
    Start-Transcript -LiteralPath $log -Force | Out-Null
    try {
      $plan = Read-NwJson $PlanFile
      $state = Read-NwState
      Invoke-NwAdminPhase $plan $state
      Save-NwState $state
      foreach ($n in $script:Notes) { Write-Host "note: $n" }
    } catch { Write-Host "error: $_"; Stop-Transcript | Out-Null; exit 1 }
    Stop-Transcript | Out-Null
    if ($script:Failures) { exit 1 }
  }
  default { Get-Help $PSCommandPath -Detailed | Out-String | Write-Host }
}
