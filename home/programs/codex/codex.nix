{
  config,
  lib,
  pkgs,
  mkSymlink,
  ...
}:
{
  options.skills = lib.mkEnableOption "the repo's shared skills under ~/.agents/skills";
  options.personalGuidance = lib.mkEnableOption "the repo's personal guidance at ~/.codex/AGENTS.md";

  home.packages = [ pkgs.codex ];

  # Link only the shared skills so the user can still install others here.
  home.file = lib.mkMerge [
    { ".codex/config.toml" = mkSymlink ./config.toml; }
    (lib.mkIf config.dotfiles.programs.codex.skills {
      ".agents/skills/hc" = mkSymlink ../claude/skills/hc;
      ".agents/skills/plain-language-writing" = mkSymlink ../claude/skills/plain-language-writing;
      ".agents/skills/scripting-conventions" = mkSymlink ../claude/skills/scripting-conventions;
    })
    (lib.mkIf config.dotfiles.programs.codex.personalGuidance {
      ".codex/AGENTS.md" = mkSymlink ./AGENTS.md;
    })
  ];
}
