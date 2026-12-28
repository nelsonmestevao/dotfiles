{
  cfg,
  config,
  lib,
  pkgs,
  mkSymlink,
  checkoutPath,
  ...
}:
{
  # ── Settings ──────────────────────────────────────────────────────────
  # Off by default: a user may keep their skills somewhere else.
  options.skills = lib.mkEnableOption "the shared skills in ~/.agents/skills, and ~/.claude/skills linked to it";

  # ── Packages ──────────────────────────────────────────────────────────
  home.packages = with pkgs; [
    claude-code
    # Voice mode requires SoX for audio recording
    sox
  ];

  # ── Symlinked Config Files ───────────────────────────────────────────
  home.file = lib.mkIf cfg.skills {
    ".agents/skills/plain-language-writing" = mkSymlink ./skills/plain-language-writing;
    ".agents/skills/project-upgrade-dependencies" = mkSymlink ./skills/project-upgrade-dependencies;
    ".agents/skills/scripting-conventions" = mkSymlink ./skills/scripting-conventions;
    # Other agents read ~/.agents/skills. Claude reads only its own folder.
    ".claude/skills".source =
      config.lib.file.mkOutOfStoreSymlink "${config.home.homeDirectory}/.agents/skills";
  };

  # Claude Code saves settings.json atomically, writing a tmp file next to the
  # symlink target after resolving only one level. A home.file symlink resolves
  # into the read-only home-manager-files store dir, so link straight to the repo.
  home.activation.claudeSettings = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run mkdir -p "$HOME/.claude"
    run ln -sfn ${lib.escapeShellArg (checkoutPath ./settings.json)} "$HOME/.claude/settings.json"
  '';
}
