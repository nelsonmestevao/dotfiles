{
  mkSymlink,
  ...
}:
{
  programs.direnv.enable = true;

  # Leave programs.direnv.stdlib unset: it would replace this link.
  xdg.configFile."direnv/direnvrc" = mkSymlink ./direnvrc;
}
