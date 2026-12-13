# nix-windows entry point.
#
# Evaluates a configuration with the NixOS module system (nixpkgs `lib`,
# vendored under ./lib/nixpkgs-lib) and returns the result. The `plan` it
# exposes is plain data: the `nix-windows` CLI turns it into JSON and the
# PowerShell activator applies it to the machine.
#
#   configuration  a path to a configuration.nix, or a module (attrset/function).
#                  Defaults to $NIXWIN_CONFIG, a drive-less path such as
#                  /Users/me/AppData/Roaming/nix-windows/configuration.nix
#                  (nova-nix resolves drive-less paths on the store's drive).
{
  configuration ?
    let
      env = builtins.getEnv "NIXWIN_CONFIG";
    in
    if env == "" then
      throw "nix-windows: no configuration given; set NIXWIN_CONFIG or pass `configuration`"
    else
      /. + env,
  extraModules ? [ ],
}:
let
  lib = import ./lib/nixpkgs-lib/lib;
  nwLib = import ./lib/nix-windows.nix { inherit lib; };

  eval = lib.evalModules {
    modules = import ./modules/module-list.nix ++ [ configuration ] ++ extraModules;
    specialArgs = {
      inherit nwLib;
      modulesPath = ./modules;
    };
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
  plan = checked;
  planJSON = builtins.toJSON checked;
}
