{ config, lib, ... }:
{
  options.dotfiles.profiles.desktop = lib.mkEnableOption "the shared desktop profile";

  config = lib.mkIf config.dotfiles.profiles.desktop {
    dotfiles.programs = {
      fonts.enable = lib.mkDefault true;
      ghostty.enable = lib.mkDefault true;
      herdr-app.enable = lib.mkDefault true;
      mode.enable = lib.mkDefault true;
      vscode.enable = lib.mkDefault true;
      zed.enable = lib.mkDefault true;
    };
  };
}
