---
title: Registry, services and features
group: System
summary: Any registry value, Windows services, optional features, Developer Mode, activation scripts.
---

# Registry, services and features

## Any registry value

When `windows.defaults` doesn't have it, write it yourself:

```nix
windows.registry = {
  "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced" = {
    ShowCopilotButton = false;          # bool  -> DWORD 0/1
    Start_TrackDocs = 0;                # int   -> DWORD
  };
  "HKCU\\Software\\MyApp" = {
    "(Default)" = "hello";              # the key's default value
    Name = "text";                      # string -> REG_SZ
    Paths = [ "C:\\a" "C:\\b" ];         # list   -> REG_MULTI_SZ
    Big = nwLib.reg.qword 4294967296;
    Home = nwLib.reg.expandString "%USERPROFILE%\\myapp";
    Blob = nwLib.reg.binary [ 1 2 255 ];
    Flag = nwLib.reg.patchBytes 8 [ 3 ]; # change bytes inside a binary value
    Legacy = nwLib.reg.delete;          # make sure it's absent
  };
};
```

Keys may be written `HKCU\...`, `HKEY_CURRENT_USER\...` or `HKCU:\...`, with
`/` or `\`. Anything outside HKCU, and HKCU's own `Software\Policies`, needs
elevation.

## System switches

```nix
windows.defaults.system = {
  developerMode = true;     # nova-nix's symlinks need it
  longPaths = true;
  sudo = "inline";          # off, newWindow, inputDisabled, inline
};
```

## Services

```nix
windows.services = {
  DiagTrack = { startup = "Disabled"; state = "Stopped"; };
  sshd      = { startup = "Automatic"; state = "Running"; };
};
```

## Optional features and capabilities

```nix
windows.optionalFeatures = {
  "Containers-DisposableClientVM" = true;          # Windows Sandbox
  "Microsoft-Windows-Subsystem-Linux" = false;
};
windows.capabilities."OpenSSH.Server~~~~0.0.1.0" = true;
```

nix-windows tells you when a feature needs a restart; it never restarts by
itself.

## Activation scripts

For anything else, run your own PowerShell on every switch:

```nix
system.activationScripts = {
  hello.text = ''Write-Host "switched as $env:USERNAME"'';

  wsl-shutdown = {
    elevated = true;
    phase = "pre";
    text = "wsl --shutdown";
  };
};
```

Scripts run in name order within their phase, should be safe to run again,
and see `$DryRun`.
