{ config, lib, ... }:
let
  inherit (lib) mkOption types;
  cfg = config.windows.winget;

  packageType = types.submodule {
    options = {
      id = mkOption {
        type = types.str;
        description = "The winget package identifier, as `winget search` shows it.";
      };
      version = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Pin a version. Without one, the latest is installed (and kept, unless `upgrade` is on).";
      };
      source = mkOption {
        type = types.str;
        default = "winget";
        description = "The winget source: `winget` or `msstore`.";
      };
      scope = mkOption {
        type = types.nullOr (types.enum [ "user" "machine" ]);
        default = null;
        description = "Install for the user or the machine; null lets the installer decide.";
      };
      override = mkOption {
        type = types.nullOr types.str;
        default = null;
        description = "Arguments passed to the installer in place of winget's defaults.";
      };
      extraArgs = mkOption {
        type = types.listOf types.str;
        default = [ ];
        description = "Extra arguments for `winget install`.";
      };
    };
  };

  packages = map (p: if builtins.isString p then { id = p; } else p) cfg.packages;
  normalised = map (
    p:
    {
      version = null;
      source = "winget";
      scope = null;
      override = null;
      extraArgs = [ ];
    }
    // p
  ) packages;
  ids = map (p: lib.toLower p.id) normalised;
in
{
  options.windows.winget = {
    enable = mkOption {
      type = types.bool;
      default = true;
      description = "Manage packages with winget.";
    };
    packages = mkOption {
      type = types.listOf (types.either types.str packageType);
      default = [ ];
      example = lib.literalExpression ''
        [
          "Git.Git"
          "Microsoft.PowerShell"
          { id = "Python.Python.3.13"; scope = "user"; }
          { id = "9NBLGGH4NNS1"; source = "msstore"; }
        ]
      '';
      description = "Packages winget installs.";
    };
    cleanup = mkOption {
      type = types.enum [ "none" "uninstall" ];
      default = "none";
      description = ''
        What happens to a package nix-windows installed once it leaves
        `packages`: `none` leaves it installed, `uninstall` removes it.
        Packages nix-windows did not install are never touched.
      '';
    };
    upgrade = mkOption {
      type = types.bool;
      default = false;
      description = "Upgrade unpinned packages on every switch.";
    };
  };

  config = {
    assertions = [
      {
        assertion = lib.length ids == lib.length (lib.unique ids);
        message = "windows.winget.packages lists a package more than once.";
      }
    ];

    system.plan.winget = {
      inherit (cfg) enable cleanup upgrade;
      packages = normalised;
    };
  };
}
