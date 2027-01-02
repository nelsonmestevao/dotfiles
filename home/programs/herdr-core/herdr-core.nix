{
  pkgs,
  mkSymlink,
  ...
}:
{
  # Unstable, like the app (herdr-app), so the two stay in step. It brings `hc`.
  home.packages = with pkgs; [
    unstable.herdr-core
  ];

  # The hc skill, for agentic development.
  home.file.".agents/skills/hc" = mkSymlink ./skills/hc;
}
