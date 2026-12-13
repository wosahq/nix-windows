# Nix itself on Windows, through nova-nix: its nix.conf, and packages built
# into C:\nix\store and put on PATH.
{ config, lib, nwLib, ... }:
let
  inherit (lib) mkOption types;
  cfg = config.nix;

  render =
    v:
    if builtins.isBool v then
      (if v then "true" else "false")
    else if builtins.isList v then
      lib.concatMapStringsSep " " render v
    else
      toString v;

  confText = lib.concatStringsSep "\n" (
    [ "# Written by nix-windows; change nix.settings in your configuration instead." ]
    ++ lib.mapAttrsToList (k: v: "${k} = ${render v}") cfg.settings
  ) + "\n";

  pkgType = types.submodule {
    options = {
      attr = mkOption {
        type = types.str;
        description = "Attribute path to build, as for `nova-nix build -A`.";
      };
      file = mkOption {
        type = types.either types.str nwLib.types.path;
        default = "<nova-pkgs>";
        description = "The expression to take it from: a search path entry like `<nova-pkgs>`, or a file.";
      };
    };
  };

  packages = map (p: if builtins.isString p then { attr = p; file = "<nova-pkgs>"; } else p) cfg.packages;
in
{
  options.nix = {
    enable = mkOption {
      type = types.bool;
      default = true;
      description = "Manage nova-nix's configuration and the packages it builds.";
    };

    executable = mkOption {
      type = types.nullOr types.str;
      default = null;
      example = "%LOCALAPPDATA%\\Programs\\nova-nix-windows-x64\\bin\\nova-nix.exe";
      description = "nova-nix.exe to use for package builds. Default: whatever the nix-windows CLI uses.";
    };

    settings = mkOption {
      type = types.attrsOf (types.oneOf [ types.str types.int types.bool (types.listOf types.str) ]);
      default = { };
      example = {
        substituters = [ "https://cache.novavero.ai" ];
        max-jobs = 4;
      };
      description = ''
        Settings for nova-nix's user nix.conf (`%APPDATA%\nix\nix.conf`),
        written as UTF-8 without a byte-order mark, as nova-nix requires.
        Left alone when empty.
      '';
    };

    packages = mkOption {
      type = types.listOf (types.either types.str pkgType);
      default = [ ];
      example = lib.literalExpression ''[ "hello" { attr = "mytool"; file = ./pkgs/default.nix; } ]'';
      description = ''
        Packages nova-nix builds (or downloads from its binary cache) into
        `C:\nix\store`. Each one's `bin` directory goes on the user PATH, and
        a garbage-collector root under nix-windows' state directory keeps it.
        Strings are attributes of `<nova-pkgs>`, the native Windows package set.
      '';
    };
  };

  config = lib.mkIf cfg.enable {
    windows.files = lib.mkIf (cfg.settings != { }) {
      "%APPDATA%\\nix\\nix.conf".text = confText;
    };

    system.plan.nix = {
      inherit (cfg) executable;
      packages = map (p: {
        inherit (p) attr;
        file = toString p.file;
      }) packages;
    };
  };
}
