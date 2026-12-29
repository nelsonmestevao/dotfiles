{ pkgs }:
let
  inherit (import ../../../scripts/spellbook.nix { inherit pkgs; }) mkXonshPackage;
in
mkXonshPackage {
  pname = "herd";
  version = "0.5.0";

  scripts.herd = ./herd.xsh;

  meta = {
    description = "Open Herdr spaces on git worktrees, and see what every agent is doing";
    mainProgram = "herd";
    platforms = pkgs.lib.platforms.linux ++ pkgs.lib.platforms.darwin;
  };
}
