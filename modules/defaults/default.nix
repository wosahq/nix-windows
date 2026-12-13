# windows.defaults: friendly options for Windows settings, in the spirit of
# nix-darwin's `system.defaults`. Every option is `null` by default, which
# leaves that setting alone; setting it makes nix-windows manage it, and
# un-setting it puts the old value back.
{
  imports = [
    ./explorer.nix
    ./taskbar.nix
    ./start.nix
    ./theme.nix
    ./windowing.nix
    ./privacy.nix
    ./input.nix
    ./system.nix
  ];
}
