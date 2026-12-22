{
  lib,
  pkgs,
  isDarwin,
  mkSymlink,
  ...
}:
{
  # On macOS, Herdr.app installs herdr-core itself.
  home.packages = lib.optionals (!isDarwin) (
    with pkgs;
    [
      herdr-core
    ]
  );

  # The hc skill, for agentic development.
  home.file.".agents/skills/hc" = mkSymlink ./skills/hc;
}
