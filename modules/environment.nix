{ config, lib, nwLib, ... }:
let
  inherit (lib) mkOption types;
  cfg = config.environment;

  varType = types.nullOr (types.oneOf [ types.str types.int nwLib.types.path ]);

  toEnv =
    scope: vars:
    lib.mapAttrsToList (name: value: {
      inherit scope name;
      value = if value == null then null else toString value;
    }) vars;
in
{
  options.environment = {
    variables = mkOption {
      type = types.attrsOf varType;
      default = { };
      example = {
        EDITOR = "code --wait";
        DOTNET_CLI_TELEMETRY_OPTOUT = "1";
        OLD_THING = null;
      };
      description = ''
        User environment variables (HKCU\Environment). `null` removes the
        variable. A variable that stops being managed goes back to the value
        it had before nix-windows first set it.
      '';
    };

    systemVariables = mkOption {
      type = types.attrsOf varType;
      default = { };
      description = "Machine-wide environment variables. Needs elevation.";
    };

    path = mkOption {
      type = types.listOf types.str;
      default = [ ];
      example = [ "~/bin" "%LOCALAPPDATA%\\Programs\\tool" ];
      description = ''
        Directories added to the front of the user PATH. Entries nix-windows
        added are removed again when they leave this list; entries it did not
        add are never touched.
      '';
    };

    systemPath = mkOption {
      type = types.listOf types.str;
      default = [ ];
      description = "Directories added to the front of the machine PATH. Needs elevation.";
    };
  };

  config = {
    assertions = [
      {
        assertion = !(cfg.variables ? PATH || cfg.variables ? Path || cfg.systemVariables ? PATH || cfg.systemVariables ? Path);
        message = "Set PATH with environment.path / environment.systemPath, not environment.variables.";
      }
    ];

    system.plan.env = toEnv "User" cfg.variables ++ toEnv "Machine" cfg.systemVariables;
    system.plan.path = {
      user = map nwLib.winPath cfg.path;
      machine = map nwLib.winPath cfg.systemPath;
    };
  };
}
