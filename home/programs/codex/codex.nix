{
  config,
  lib,
  pkgs,
  mkSymlink,
  checkoutPath,
  ...
}:
{
  options.skills = lib.mkEnableOption "the repo's shared skills under ~/.agents/skills";
  options.personalGuidance = lib.mkEnableOption "the repo's personal guidance at ~/.codex/AGENTS.md";

  home.packages = [ pkgs.codex ];

  # Link only the shared skills so the user can still install others here.
  home.file = lib.mkMerge [
    (lib.mkIf config.dotfiles.programs.codex.skills {
      ".agents/skills/hc" = mkSymlink ../claude/skills/hc;
      ".agents/skills/plain-language-writing" = mkSymlink ../claude/skills/plain-language-writing;
      ".agents/skills/scripting-conventions" = mkSymlink ../claude/skills/scripting-conventions;
    })
    (lib.mkIf config.dotfiles.programs.codex.personalGuidance {
      ".codex/AGENTS.md" = mkSymlink ./AGENTS.md;
    })
  ];

  # Codex saves its own choices in config.toml, so link straight to the repo,
  # as for Claude's settings.json. A config the machine already had is kept
  # next to it.
  home.activation.codexConfig = lib.hm.dag.entryAfter [ "linkGeneration" ] ''
    run mkdir -p "$HOME/.codex"
    if [[ -f $HOME/.codex/config.toml && ! -L $HOME/.codex/config.toml ]]; then
      run mv --backup=numbered "$HOME/.codex/config.toml" "$HOME/.codex/config.toml.before-dotfiles"
    fi
    run ln -sfn ${lib.escapeShellArg (checkoutPath ./config.toml)} "$HOME/.codex/config.toml"
  '';
}
