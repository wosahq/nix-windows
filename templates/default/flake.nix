{
  description = "My Windows configuration";

  inputs = {
    nix-windows.url = "github:wosahq/nix-windows";
  };

  outputs =
    { self, nix-windows, ... }@inputs:
    {
      # `nix-windows switch` picks the entry named after this computer
      # (lowercase), or the only one there is; or say it: --flake .#my-pc
      windowsConfigurations.my-pc = nix-windows.lib.windowsSystem {
        modules = [ ./configuration.nix ];
        specialArgs = { inherit inputs; };
      };
    };
}
