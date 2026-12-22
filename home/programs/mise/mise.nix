{
  mkSymlink,
  ...
}:
{
  programs.mise.enable = true;

  home.shellAliases.mr = "mise run";

  # mise writes its own config.toml, so leave globalConfig unset and put the
  # settings in conf.d, which mise also reads.
  xdg.configFile."mise/conf.d/dotfiles.toml" = mkSymlink ./settings.toml;
}
