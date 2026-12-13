{ config, lib, nwLib, ... }:
let
  inherit (lib) mkOption types;
  inherit (nwLib) regSet b2i;
  cfg = config.windows.defaults.system;
  opt = type: description: mkOption { type = types.nullOr type; default = null; inherit description; };
in
{
  options.windows.defaults.system = {
    developerMode = opt types.bool ''
      Developer Mode. nova-nix needs it (or an elevated shell) to create
      symlinks in the store and `result` links. Needs elevation.
    '';
    longPaths = opt types.bool "Allow paths longer than 260 characters (Win32 long paths). Needs elevation.";
    sudo = opt (types.enum [ "off" "newWindow" "inputDisabled" "inline" ]) ''
      Windows' built-in `sudo` (24H2+): off, or how it runs elevated commands.
      Needs elevation.
    '';
  };

  config.windows.registryEntries = lib.concatLists [
    (regSet cfg.developerMode "HKLM\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\AppModelUnlock" "AllowDevelopmentWithoutDevLicense" b2i { })
    (regSet cfg.longPaths "HKLM\\SYSTEM\\CurrentControlSet\\Control\\FileSystem" "LongPathsEnabled" b2i { })
    (regSet cfg.sudo "HKLM\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Sudo" "Enabled"
      (v: { off = 0; newWindow = 1; inputDisabled = 2; inline = 3; }.${v}) { })
  ];
}
