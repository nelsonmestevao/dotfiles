{ config, lib, ... }:
{
  options.dotfiles.profiles.development = lib.mkEnableOption "the shared development profile";

  config = lib.mkIf config.dotfiles.profiles.development {
    # Shells
    dotfiles.programs.zsh.enable = lib.mkDefault true;

    # Editors & IDEs
    dotfiles.programs.nvim.enable = lib.mkDefault true;

    # Programming Languages
    dotfiles.programs.elixir.enable = lib.mkDefault true;
    dotfiles.programs.erlang.enable = lib.mkDefault true;

    # Dev Tools
    dotfiles.programs.bat.enable = lib.mkDefault true;
    dotfiles.programs.bc.enable = lib.mkDefault true;
    dotfiles.programs.btop.enable = lib.mkDefault true;
    dotfiles.programs.claude.enable = lib.mkDefault true;
    dotfiles.programs.codex.enable = lib.mkDefault true;
    dotfiles.programs.cpufetch.enable = lib.mkDefault true;
    dotfiles.programs.crit.enable = lib.mkDefault true;
    dotfiles.programs.ctop.enable = lib.mkDefault true;
    dotfiles.programs.curl.enable = lib.mkDefault true;
    dotfiles.programs.dig.enable = lib.mkDefault true;
    dotfiles.programs.direnv.enable = lib.mkDefault true;
    dotfiles.programs.docker.enable = lib.mkDefault true;
    dotfiles.programs.dust.enable = lib.mkDefault true;
    dotfiles.programs.eva.enable = lib.mkDefault true;
    dotfiles.programs.eza.enable = lib.mkDefault true;
    dotfiles.programs.fastfetch.enable = lib.mkDefault true;
    dotfiles.programs.fd.enable = lib.mkDefault true;
    dotfiles.programs.figlet.enable = lib.mkDefault true;
    dotfiles.programs.fzf.enable = lib.mkDefault true;
    dotfiles.programs.git.enable = lib.mkDefault true;
    dotfiles.programs.glab.enable = lib.mkDefault true;
    dotfiles.programs.glow.enable = lib.mkDefault true;
    dotfiles.programs.gping.enable = lib.mkDefault true;
    dotfiles.programs.grex.enable = lib.mkDefault true;
    dotfiles.programs.httpie.enable = lib.mkDefault true;
    dotfiles.programs.hyperfine.enable = lib.mkDefault true;
    dotfiles.programs.jj.enable = lib.mkDefault true;
    dotfiles.programs.jq.enable = lib.mkDefault true;
    dotfiles.programs.mise.enable = lib.mkDefault true;
    dotfiles.programs.nix-index.enable = lib.mkDefault true;
    dotfiles.programs.onefetch.enable = lib.mkDefault true;
    dotfiles.programs.ouch.enable = lib.mkDefault true;
    dotfiles.programs.projectionist.enable = lib.mkDefault true;
    dotfiles.programs.ripgrep.enable = lib.mkDefault true;
    dotfiles.programs.scc.enable = lib.mkDefault true;
    dotfiles.programs.shellcheck.enable = lib.mkDefault true;
    dotfiles.programs.shfmt.enable = lib.mkDefault true;
    dotfiles.programs.speedtest.enable = lib.mkDefault true;
    dotfiles.programs.tldr.enable = lib.mkDefault true;
    dotfiles.programs.tokei.enable = lib.mkDefault true;
    dotfiles.programs.unzip.enable = lib.mkDefault true;
    dotfiles.programs.wget.enable = lib.mkDefault true;
    dotfiles.programs.yazi.enable = lib.mkDefault true;
    dotfiles.programs.yq.enable = lib.mkDefault true;
    dotfiles.programs.zoxide.enable = lib.mkDefault true;
  };
}
