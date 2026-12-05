{
  config,
  lib,
  pkgs,
  mkSymlink,
  ...
}:
{
  home.packages = with pkgs; [
    fzf
  ];

  home.sessionVariables = {
    FZF_DEFAULT_COMMAND = "fd -t f .";
    FZF_CTRL_T_COMMAND = "fd .";
    FZF_ALT_C_COMMAND = "fd -t d . $HOME";

    # The options themselves are in fzfrc, next to this file.
    FZF_DEFAULT_OPTS_FILE = "${config.xdg.configHome}/fzf/fzfrc";
  };

  xdg.configFile."fzf/fzfrc" = mkSymlink ./fzfrc;

  # fzf's two zsh files, each loaded at the one point where it works. They are
  # what `fzf --zsh` prints, read straight from the package, so opening a
  # shell doesn't have to run fzf to get them.
  programs.zsh.initContent = lib.mkMerge [
    # Tab: before oh-my-zsh, so fzf-tab loads after it and takes over Tab.
    (lib.mkBefore ''
      source ${pkgs.fzf}/share/fzf/completion.zsh
    '')
    # Ctrl-T, Ctrl-R, Alt-C: after oh-my-zsh, which binds Ctrl-R itself.
    (lib.mkAfter ''
      source ${pkgs.fzf}/share/fzf/key-bindings.zsh
    '')
  ];
}
