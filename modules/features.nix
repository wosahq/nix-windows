{ config, lib, ... }:
let
  inherit (lib) mkOption types;
in
{
  options.windows = {
    optionalFeatures = mkOption {
      type = types.attrsOf types.bool;
      default = { };
      example = {
        "Microsoft-Windows-Subsystem-Linux" = false;
        "Containers-DisposableClientVM" = true; # Windows Sandbox
      };
      description = ''
        Windows optional features (`Get-WindowsOptionalFeature -Online`) to
        enable or disable. Needs elevation, and some changes need a restart,
        which nix-windows reports but never does itself.
      '';
    };

    capabilities = mkOption {
      type = types.attrsOf types.bool;
      default = { };
      example = { "OpenSSH.Server~~~~0.0.1.0" = true; };
      description = "Windows capabilities (`Get-WindowsCapability -Online`) to add or remove. Needs elevation.";
    };
  };

  config.system.plan.features =
    lib.mapAttrsToList (name: enable: { kind = "feature"; inherit name enable; }) config.windows.optionalFeatures
    ++ lib.mapAttrsToList (name: enable: { kind = "capability"; inherit name enable; }) config.windows.capabilities;
}
