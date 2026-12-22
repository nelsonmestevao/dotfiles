{
  pkgs,
  mkSymlink,
  ...
}:
{
  home.packages = [ pkgs.codex ];

  home.file.".codex/config.toml" = mkSymlink ./config.toml;
  home.file.".codex/AGENTS.md" = mkSymlink ./AGENTS.md;
}
