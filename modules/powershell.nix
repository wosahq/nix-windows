{ config, lib, ... }:
let
  inherit (lib) mkOption types;
  cfg = config.programs.powershell;

  quote = s: "'" + lib.replaceStrings [ "'" ] [ "''" ] s + "'";

  # Aliases with arguments can't be Set-Alias'd; generate a function then.
  aliasLine =
    name: cmd:
    if lib.hasInfix " " cmd then
      "function ${name} { ${cmd} @args }"
    else
      "Set-Alias -Name ${name} -Value ${quote cmd} -Option AllScope -Force";

  text = lib.concatStringsSep "\n" (
    lib.mapAttrsToList (n: v: "$env:${n} = ${quote (toString v)}") cfg.sessionVariables
    ++ lib.mapAttrsToList aliasLine cfg.aliases
    ++ lib.optional (cfg.profileExtra != "") cfg.profileExtra
  );

  # %DOCUMENTS% is resolved by the activator with GetFolderPath, so it follows
  # OneDrive folder redirection.
  targets =
    lib.optional cfg.windowsPowerShell "%DOCUMENTS%\\WindowsPowerShell\\Microsoft.PowerShell_profile.ps1"
    ++ lib.optional cfg.pwsh "%DOCUMENTS%\\PowerShell\\Microsoft.PowerShell_profile.ps1";
in
{
  options.programs.powershell = {
    enable = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Manage a block in the PowerShell profile. Only the text between the
        `# >>> nix-windows >>>` markers is managed; the rest of the profile is
        left as you wrote it.
      '';
    };
    windowsPowerShell = mkOption {
      type = types.bool;
      default = true;
      description = "Write the block into the Windows PowerShell 5.1 profile.";
    };
    pwsh = mkOption {
      type = types.bool;
      default = true;
      description = "Write the block into the PowerShell 7 (pwsh) profile.";
    };
    aliases = mkOption {
      type = types.attrsOf types.str;
      default = { };
      example = { g = "git"; ll = "Get-ChildItem -Force"; };
      description = "Aliases; one with arguments becomes a function.";
    };
    sessionVariables = mkOption {
      type = types.attrsOf (types.either types.str types.int);
      default = { };
      description = "Variables set in each PowerShell session (not system-wide; see environment.variables).";
    };
    profileExtra = mkOption {
      type = types.lines;
      default = "";
      description = "Extra lines for the managed block.";
    };
  };

  config.system.plan.blocks = lib.optionals cfg.enable (
    map (target: {
      inherit target text;
      marker = "nix-windows";
    }) targets
  );
}
