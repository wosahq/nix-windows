{ config, lib, ... }:
let
  inherit (lib) mkOption types;

  scriptType = types.submodule {
    options = {
      text = mkOption {
        type = types.lines;
        description = "PowerShell code to run.";
      };
      phase = mkOption {
        type = types.enum [ "pre" "post" ];
        default = "post";
        description = "Run before (`pre`) or after (`post`) everything else is applied.";
      };
      elevated = mkOption {
        type = types.bool;
        default = false;
        description = "Run in the elevated (Administrator) part of activation.";
      };
    };
  };

  scripts = lib.mapAttrsToList (name: s: s // { inherit name; }) config.system.activationScripts;
  byPhase = phase: lib.filter (s: s.phase == phase) scripts;
in
{
  options.system.activationScripts = mkOption {
    type = types.attrsOf (types.coercedTo types.lines (text: { inherit text; }) scriptType);
    default = { };
    example = lib.literalExpression ''
      {
        hello.text = '''Write-Host "activated as $env:USERNAME"''';
        wsl-off = { elevated = true; text = "wsl --shutdown"; };
      }
    '';
    description = ''
      Extra PowerShell snippets run on every `nix-windows switch`, in
      alphabetical order of their names within a phase. They should be
      idempotent. `$DryRun` is `$true` during `switch --dry-run`, when the
      scripts are skipped; their text is only printed.
    '';
  };

  config.system.plan.activation = {
    pre = byPhase "pre";
    post = byPhase "post";
  };
}
