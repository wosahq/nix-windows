---
title: Dotfiles, shell and environment
group: Software
summary: Managed files, the PowerShell profile, environment variables and PATH.
---

# Dotfiles, shell and environment

## Files

```nix
windows.files = {
  "~/.gitconfig".text = ''
    [user]
      name = Me
      email = me@example.com
  '';

  "%APPDATA%/Code/User/settings.json".source = ./dotfiles/vscode-settings.json;

  "~/.config/starship.toml".source = ./dotfiles/starship.toml;
};
```

- `~` is your profile folder. `%VARIABLES%` are expanded, and `%DOCUMENTS%`
  follows OneDrive folder redirection.
- `text` is written as UTF-8 without a BOM. `source` copies a file or a whole
  folder.
- A file already there is moved to `<target>.nixwin-backup` first, and put
  back when the file stops being managed. `force = true` overwrites it
  instead.
- If you edit a managed file by hand, nix-windows keeps your copy as a backup
  before writing it again, and never deletes it silently.

## PowerShell profile

```nix
programs.powershell = {
  enable = true;
  aliases = {
    g = "git";
    ll = "Get-ChildItem -Force";    # has arguments, so it becomes a function
  };
  sessionVariables.STARSHIP_CONFIG = "$HOME\\.config\\starship.toml";
  profileExtra = ''
    Invoke-Expression (&starship init powershell)
  '';
};
```

This manages a block in both the Windows PowerShell 5.1 and the PowerShell 7
profiles, between `# >>> nix-windows >>>` markers. The rest of your profile is
left as you wrote it.

## Environment variables and PATH

```nix
environment.variables = {
  EDITOR = "code --wait";
  DOTNET_CLI_TELEMETRY_OPTOUT = "1";
  OLD_THING = null;                    # make sure it's unset
};

environment.path = [ "~/bin" "%LOCALAPPDATA%\\Programs\\tools" ];

# machine-wide (elevated)
environment.systemVariables.JAVA_HOME = "C:\\Program Files\\Java\\jdk-21";
environment.systemPath = [ "C:\\tools\\bin" ];
```

PATH is changed in the registry directly, so `%VARIABLES%` and
`REG_EXPAND_SZ` survive. Only entries nix-windows added are moved or removed.
