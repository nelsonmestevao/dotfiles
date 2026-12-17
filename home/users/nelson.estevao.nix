{
  enableFor,
  valueFor,
  ...
}:
{
  imports = [ ../profiles/development.nix ];

  # Window Managers
  dotfiles.programs.aerospace.enable = true;

  # Terminals
  dotfiles.programs.cmux.enable = enableFor [ "Remote-Nelson-Estevao" ];
  dotfiles.programs.ghostty.enable = enableFor [ "desktop" ];
  dotfiles.programs.wezterm.enable = false;

  # Editors & IDEs
  dotfiles.programs.fonts.enable = enableFor [ "desktop" ];
  dotfiles.programs.vscode.enable = enableFor [ "desktop" ];
  dotfiles.programs.zed.enable = enableFor [ "desktop" ];

  # Dev Tools
  dotfiles.programs.colima.enable = true;
  dotfiles.programs.cursor.enable = true;
  # Readable diffs of pictures, documents and spreadsheets, and the tools for
  # them.
  dotfiles.programs.git.diffTools = true;
  # 1Password on this Mac holds the key that signs commits, and signs with
  # it. A host that isn't named here signs nothing.
  dotfiles.programs.git.signingKey = valueFor {
    "Remote-Nelson-Estevao" =
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDLaSmNmQBu2OUMctje364/orYOTUwpIq/7V+az8b+dw";
  };
  dotfiles.programs.git.signingProgram = valueFor {
    "Remote-Nelson-Estevao" = "/Applications/1Password.app/Contents/MacOS/op-ssh-sign";
  };
  dotfiles.programs.herd.enable = true;
  dotfiles.programs.herdr-app.enable = enableFor [ "desktop" ];
  dotfiles.programs.mode.enable = enableFor [ "desktop" ];
}
