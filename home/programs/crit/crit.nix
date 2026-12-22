{
  pkgs,
  mkSymlink,
  ...
}:
{
  home.packages = with pkgs; [
    crit
  ];

  home.file.".agents/skills/crit" = mkSymlink ./skills/crit;
  home.file.".agents/skills/crit-cli" = mkSymlink ./skills/crit-cli;
  home.file.".agents/skills/crit-story" = mkSymlink ./skills/crit-story;
}
