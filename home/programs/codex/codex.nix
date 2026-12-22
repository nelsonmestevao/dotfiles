{
  cfg,
  lib,
  pkgs,
  mkSymlink,
  ...
}:
{
  options.skills = lib.mkEnableOption "the repo's shared skills under ~/.agents/skills";
  options.personalGuidance = lib.mkEnableOption "the repo's personal guidance at ~/.codex/AGENTS.md";

  home.packages = [ pkgs.codex ];

  home.file.".codex/config.toml" = mkSymlink ./config.toml;

  # Link only the shared skills so the user can still install others here.
  home.file.".agents/skills/hc" = lib.mkIf cfg.skills (mkSymlink ../claude/skills/hc);
  home.file.".agents/skills/plain-language-writing" = lib.mkIf cfg.skills (
    mkSymlink ../claude/skills/plain-language-writing
  );
  home.file.".agents/skills/scripting-conventions" = lib.mkIf cfg.skills (
    mkSymlink ../claude/skills/scripting-conventions
  );

  home.file.".codex/AGENTS.md" = lib.mkIf cfg.personalGuidance (mkSymlink ./AGENTS.md);
}
