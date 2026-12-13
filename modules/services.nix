{ config, lib, ... }:
let
  inherit (lib) mkOption types;

  serviceType = types.submodule {
    options = {
      startup = mkOption {
        type = types.nullOr (types.enum [ "Automatic" "AutomaticDelayedStart" "Manual" "Disabled" ]);
        default = null;
        description = "Startup type; null leaves it alone.";
      };
      state = mkOption {
        type = types.nullOr (types.enum [ "Running" "Stopped" ]);
        default = null;
        description = "Start or stop the service on switch; null leaves it alone.";
      };
    };
  };
in
{
  options.windows.services = mkOption {
    type = types.attrsOf serviceType;
    default = { };
    example = lib.literalExpression ''
      {
        DiagTrack = { startup = "Disabled"; state = "Stopped"; };
        sshd = { startup = "Automatic"; state = "Running"; };
      }
    '';
    description = ''
      Startup type and state of existing Windows services, by service name
      (`Get-Service` shows them). Needs elevation. A service that stops
      being managed gets back the startup type it had before.
    '';
  };

  config.system.plan.services = lib.mapAttrsToList (name: s: {
    inherit name;
    inherit (s) startup state;
  }) config.windows.services;
}
