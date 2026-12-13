# windowsSystem: evaluate a nix-windows configuration.
#
#   windowsSystem {
#     modules = [ ./configuration.nix ];
#     specialArgs = { inherit inputs; };   # optional, passed to every module
#   }
#
# returns { config, options, lib, plan, planJSON, extendModules }. `plan` is
# the data the PowerShell activator applies; it is checked here, so a failed
# assertion stops the evaluation with every message listed.
let
  lib = import ./nixpkgs-lib/lib;
  nwLib = import ./nix-windows.nix { inherit lib; };

  windowsSystem =
    {
      modules ? [ ],
      specialArgs ? { },
    }:
    let
      eval = lib.evalModules {
        modules = import ../modules/module-list.nix ++ modules;
        specialArgs = {
          inherit nwLib;
          modulesPath = ../modules;
        } // specialArgs;
      };

      cfg = eval.config;

      failedAssertions = map (x: x.message) (lib.filter (x: !x.assertion) cfg.assertions);

      checked =
        if failedAssertions != [ ] then
          throw "\nFailed assertions:\n${lib.concatMapStringsSep "\n" (m: "- ${m}") failedAssertions}"
        else
          lib.foldr (w: x: builtins.trace "warning: ${w}" x) cfg.system.build.plan cfg.warnings;
    in
    {
      inherit (eval) config options;
      inherit lib;
      _type = "windows-system";
      plan = checked;
      planJSON = builtins.toJSON checked;
      extendModules = args: windowsSystem {
        modules = modules ++ (args.modules or [ ]);
        specialArgs = specialArgs // (args.specialArgs or { });
      };
    };
in
{
  inherit lib nwLib windowsSystem;
}
