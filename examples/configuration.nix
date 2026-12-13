# nix-windows configuration. Apply with:  nix-windows switch
# Preview first with:                     nix-windows switch -DryRun
#
# Everything here is declarative: remove a line and switch again, and
# nix-windows puts that setting back the way it found it.
{ config, lib, nwLib, ... }:

{
  # --- Windows settings ----------------------------------------------------
  windows.defaults = {
    explorer.showFileExtensions = true;
    explorer.showHiddenFiles = true;
    explorer.openTo = "thisPC";
    # explorer.classicContextMenu = true;

    taskbar.alignment = "left";
    taskbar.search = "icon";
    taskbar.taskView = false;

    theme.mode = "dark";

    privacy.advertisingId = false;
    privacy.webSearchInStart = false;

    # Needs Administrator (nix-windows asks for elevation). Developer Mode
    # lets nova-nix create symlinks in C:\nix\store.
    # system.developerMode = true;
    # system.longPaths = true;
  };

  # --- Taskbar (the dock) and Start ----------------------------------------
  # windows.defaults.taskbar = {
  #   autoHide = true;
  #   clockSeconds = true;
  #   endTask = true;
  #   combineButtons = "never";
  #   pins = [                                   # needs elevation once
  #     "Microsoft.Windows.Explorer"
  #     "Microsoft.WindowsTerminal_8wekyb3d8bbwe!App"
  #     "MSEdge"
  #   ];
  # };
  # windows.defaults.start.layout = "morePins";
  # windows.defaults.windowManagement.altTabTabs = "none";

  # --- Screens ---------------------------------------------------------------
  # Run `nix-windows displays` to see your monitors and their modes.
  # display.monitors.primary = { resolution = "1920x1080"; refreshRate = 144; };
  # display.wallpaper = { image = ./wallpaper.jpg; style = "fill"; };
  # windows.defaults.theme.accentColor = "#0078D4";
  # display.scaling = 125;

  # --- Power -----------------------------------------------------------------
  # power = {
  #   screenOff = { ac = 15; dc = 5; };
  #   sleep = { ac = 0; dc = 20; };
  #   lidAction = { ac = "nothing"; dc = "sleep"; };
  # };

  # Any registry value, for what windows.defaults doesn't cover.
  # windows.registry."HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced" = {
  #   Start_TrackDocs = false;
  # };

  # --- Apps (winget) ---------------------------------------------------------
  windows.winget.packages = [
    "Git.Git"
    "Microsoft.PowerShell"
    # "Microsoft.VisualStudioCode"
    # { id = "Python.Python.3.13"; scope = "user"; }
  ];
  # windows.winget.cleanup = "uninstall";   # remove apps you take off the list

  # --- Nix packages (built by nova-nix into C:\nix\store) --------------------
  # Attributes of <nova-pkgs>, the native Windows package set.
  nix.packages = [
    # "hello"
  ];
  # nix.settings.max-jobs = 4;

  # --- Environment -----------------------------------------------------------
  environment.variables = {
    # EDITOR = "code --wait";
    DOTNET_CLI_TELEMETRY_OPTOUT = "1";
  };
  environment.path = [
    # "~/bin"
  ];

  # --- Dotfiles --------------------------------------------------------------
  # An existing file is moved to <file>.nixwin-backup first, and put back
  # when you remove it from here.
  # windows.files."~/.gitconfig".text = ''
  #   [init]
  #     defaultBranch = main
  # '';

  # --- PowerShell profile ----------------------------------------------------
  programs.powershell = {
    enable = true;
    aliases = {
      g = "git";
      ll = "Get-ChildItem -Force";
    };
  };

  # --- Services and optional features (need Administrator) -------------------
  # windows.services.DiagTrack = { startup = "Disabled"; state = "Stopped"; };
  # windows.optionalFeatures."Containers-DisposableClientVM" = true;  # Windows Sandbox

  # --- Anything else ---------------------------------------------------------
  # system.activationScripts.hello.text = ''
  #   Write-Host "Hello from nix-windows"
  # '';
}
