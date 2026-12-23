{
  pkgs,
  # Where mode finds the checkout when $DOTFILES isn't set. A home sets it.
  dotfilesDirectory ? null,
}:
let
  inherit (import ../../../scripts/spellbook.nix { inherit pkgs; }) mkXonshPackage;

  setDotfiles = pkgs.lib.optionalString (
    dotfilesDirectory != null
  ) "--set-default DOTFILES ${pkgs.lib.escapeShellArg dotfilesDirectory}";

  # For the keyboard light. It builds only on Linux, where the Framework
  # keyboard is. On a Mac, mode -k says it cannot reach the light.
  qmkHid = pkgs.lib.optionalString pkgs.stdenv.hostPlatform.isLinux "--prefix PATH : ${
    pkgs.lib.makeBinPath [ pkgs.qmk_hid ]
  }";
in
mkXonshPackage {
  pname = "mode";
  version = "0.8.0";

  scripts = {
    theme = ./theme.xsh;
    caffeine = ./caffeine.xsh;
    notifications = ./notifications.xsh;
    mode = ./mode.xsh;
  };

  # mode imports the other three scripts, so they go next to it.
  postInstall = ''
    for script in theme caffeine notifications; do
      ln -s "$out/libexec/$script/$script" "$out/libexec/mode/$script.xsh"
    done
    wrapProgram "$out/bin/mode" ${qmkHid} ${setDotfiles}
  '';

  meta = {
    description = "Switch the screen set-up between working alone and showing your screen";
    mainProgram = "mode";
    platforms = pkgs.lib.platforms.linux ++ pkgs.lib.platforms.darwin;
  };
}
