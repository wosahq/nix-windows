{
  description = "nix-windows: declarative Windows configuration with Nix modules";

  # No inputs: the nixpkgs module library is vendored under lib/nixpkgs-lib,
  # so this flake evaluates with nova-nix (which has no flakes of its own)
  # as well as with upstream Nix.
  outputs =
    { self }:
    let
      ev = import ./lib/eval-config.nix;
    in
    {
      lib = {
        inherit (ev) windowsSystem;
        nixLib = ev.lib;
        inherit (ev) nwLib;
      };

      templates = {
        default = {
          path = ./templates/default;
          description = "A nix-windows configuration as a flake";
        };
      };

      # `nix-windows switch --flake .#example` in this repo
      windowsConfigurations.example = self.lib.windowsSystem {
        modules = [ ./examples/configuration.nix ];
      };
    };
}
