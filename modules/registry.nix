{ config, lib, nwLib, ... }:
let
  inherit (lib) mkOption types;

  typedValue = types.submodule {
    options = {
      type = mkOption {
        # Delete: remove the value. DeleteKey: remove the whole key (the name is ignored).
        type = types.enum [ "String" "ExpandString" "MultiString" "DWord" "QWord" "Binary" "Delete" "DeleteKey" "BinaryPatch" ];
      };
      value = mkOption { type = types.raw; };
    };
  };

  valueType = types.oneOf [ types.bool types.int types.str (types.listOf types.str) typedValue ];

  entryType = types.submodule {
    options = {
      key = mkOption { type = types.str; };
      name = mkOption { type = types.str; };
      type = mkOption { type = types.str; };
      value = mkOption { type = types.raw; };
      restartExplorer = mkOption { type = types.bool; default = false; };
      # what else a change needs to take effect
      notify = mkOption { type = types.nullOr (types.enum [ "signOut" "wallpaper" "cursor" ]); default = null; };
    };
  };

  fromAttrs = lib.concatLists (
    lib.mapAttrsToList (
      key: values:
      lib.mapAttrsToList (
        name: v:
        nwLib.toRegValue v
        // {
          key = nwLib.normaliseKey key;
          name = if name == "(Default)" then "" else name;
        }
      ) values
    ) config.windows.registry
  );

  entries = map (
    e:
    {
      restartExplorer = false;
      notify = null;
    }
    // e
    // {
      key = nwLib.normaliseKey e.key;
      admin = nwLib.isMachineKey e.key;
    }
  ) (fromAttrs ++ config.windows.registryEntries);

  ids = map (e: "${lib.toLower e.key}|${lib.toLower e.name}") entries;
  dupes = lib.unique (lib.filter (i: lib.count (x: x == i) ids > 1) ids);
in
{
  options.windows = {
    registry = mkOption {
      type = types.attrsOf (types.attrsOf valueType);
      default = { };
      example = lib.literalExpression ''
        {
          "HKCU\\Software\\Microsoft\\Windows\\CurrentVersion\\Explorer\\Advanced" = {
            HideFileExt = 0;          # DWord
            Start_TrackDocs = false;  # DWord 0
          };
          "HKCU\\Software\\MyApp" = {
            "(Default)" = "hello";                 # the key's default value
            Paths = [ "C:\\a" "C:\\b" ];            # MultiString
            Big = nwLib.reg.qword 4294967296;
            Legacy = nwLib.reg.delete;             # make sure it is absent
          };
        }
      '';
      description = ''
        Registry values, by key then value name. Ints and bools are DWORDs,
        strings are REG_SZ and lists of strings are REG_MULTI_SZ; use
        `nwLib.reg.*` for other types. Keys under anything but HKCU need
        elevation. A value that stops being managed is restored to what it
        was before nix-windows first wrote it (or deleted if it did not exist).
      '';
    };

    registryEntries = mkOption {
      type = types.listOf entryType;
      default = [ ];
      internal = true;
      description = "Registry values set by other modules (defaults.nix).";
    };
  };

  config = {
    assertions = [
      {
        assertion = dupes == [ ];
        message = "Registry values defined twice (by windows.registry and windows.defaults?): ${lib.concatStringsSep ", " dupes}";
      }
    ];
    system.plan.registry = entries;
  };
}
