{ config, lib, nwLib, ... }:
let
  inherit (lib) mkOption types;

  fileType = types.submodule (
    { name, config, ... }:
    {
      options = {
        enable = mkOption {
          type = types.bool;
          default = true;
          description = "Whether to manage this file.";
        };
        target = mkOption {
          type = types.str;
          default = name;
          description = ''
            Where the file goes. `~` is the user's profile directory and
            %VARIABLES% are expanded, so `~/.gitconfig` and
            `%APPDATA%\Code\User\settings.json` both work.
          '';
        };
        text = mkOption {
          type = types.nullOr types.lines;
          default = null;
          description = "The file's contents. Written as UTF-8 without a byte-order mark.";
        };
        source = mkOption {
          type = types.nullOr nwLib.types.path;
          default = null;
          description = "A file or directory to copy to the target, instead of `text`.";
        };
        force = mkOption {
          type = types.bool;
          default = false;
          description = ''
            Replace a file that is already there and that nix-windows did not
            write. Without it, such a file is moved aside to
            `<target>.nixwin-backup` first, and put back when the file stops
            being managed.
          '';
        };
      };
    }
  );

  enabled = lib.filterAttrs (_: f: f.enable) config.windows.files;
in
{
  options.windows.files = mkOption {
    type = types.attrsOf fileType;
    default = { };
    example = lib.literalExpression ''
      {
        "~/.gitconfig".text = '''
          [user]
            name = Me
        ''';
        "%APPDATA%/alacritty/alacritty.toml".source = ./dotfiles/alacritty.toml;
      }
    '';
    description = ''
      Files managed by nix-windows. A file that leaves this set is deleted, as
      long as nobody changed it since it was written, and a file it replaced is
      put back.
    '';
  };

  config = {
    assertions = lib.mapAttrsToList (name: f: {
      assertion = (f.text == null) != (f.source == null);
      message = "windows.files.\"${name}\": set exactly one of `text` and `source`.";
    }) enabled;

    system.plan.files = lib.mapAttrsToList (_: f: {
      target = nwLib.winPath f.target;
      inherit (f) text force;
      source = if f.source == null then null else toString f.source;
    }) enabled;
  };
}
