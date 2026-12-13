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
#
# Flakes use lib.windowsSystem from ./flake.nix instead; see docs/guide.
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
  specialArgs ? { },
}:
(import ./lib/eval-config.nix).windowsSystem {
  modules = [ configuration ] ++ extraModules;
  inherit specialArgs;
}
