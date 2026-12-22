{ pkgs }:
let
  inherit (import ../../../scripts/spellbook.nix { inherit pkgs; }) mkXonshPackage;
in
mkXonshPackage {
  pname = "herd";
  version = "0.3.0";

  scripts.herd = ./herd.xsh;

  meta = {
    description = "Open a Herdr space on a git worktree for a branch";
    mainProgram = "herd";
    platforms = pkgs.lib.platforms.linux ++ pkgs.lib.platforms.darwin;
  };
}
