{ config, lib, ... }:
let
  inherit (lib) mkOption types;
  envOr = name: default: let v = builtins.getEnv name; in if v == "" then default else v;

  sanitize =
    v:
    if builtins.isAttrs v then
      builtins.mapAttrs (_: sanitize) (builtins.removeAttrs v [ "_module" ])
    else if builtins.isList v then
      map sanitize v
    else
      v;
in
{
  options = {
    assertions = mkOption {
      type = types.listOf types.unspecified;
      internal = true;
      default = [ ];
      description = "List of `{ assertion; message; }` checked before a plan is produced.";
    };

    warnings = mkOption {
      type = types.listOf types.str;
      internal = true;
      default = [ ];
      description = "Messages printed while evaluating the configuration.";
    };

    system.stateVersion = mkOption {
      type = types.int;
      default = 1;
      description = ''
        The nix-windows state version this configuration was written for.
        Changing it opts in to new defaults; leave it alone otherwise.
      '';
    };

    windows.user = {
      name = mkOption {
        type = types.str;
        default = envOr "USERNAME" "user";
        defaultText = lib.literalExpression ''builtins.getEnv "USERNAME"'';
        description = "The Windows account the configuration is applied to.";
      };
      home = mkOption {
        type = types.str;
        default = envOr "USERPROFILE" "C:\\Users\\${config.windows.user.name}";
        defaultText = lib.literalExpression ''builtins.getEnv "USERPROFILE"'';
        description = "The user's profile directory. `~` in managed paths expands to this.";
      };
    };

    system.plan = mkOption {
      type = types.lazyAttrsOf types.raw;
      internal = true;
      default = { };
      description = "Sections of the activation plan, one per module.";
    };

    system.build.plan = mkOption {
      type = types.raw;
      internal = true;
      readOnly = true;
      description = "The complete plan the activator applies, as plain data.";
    };
  };

  # Submodule values carry a `_module` attribute (holding functions); drop it so
  # the plan is plain JSON-able data.
  config.system.build.plan = sanitize (config.system.plan // {
    version = 1;
    inherit (config.system) stateVersion;
    user = config.windows.user;
  });
}
