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

  # mode runs the other three commands.
  postInstall = ''
    wrapProgram "$out/bin/mode" \
      --prefix PATH : "$out/bin:${
        pkgs.lib.makeBinPath (
          with pkgs;
          # Builds only on Linux, where the Framework keyboard is. On a Mac,
          # mode -k says it cannot reach the keyboard light.
          lib.optional stdenv.hostPlatform.isLinux qmk_hid
        )
      }" ${setDotfiles}
  '';

  meta = {
    description = "Switch the screen set-up between working alone and showing your screen";
    mainProgram = "mode";
    platforms = pkgs.lib.platforms.linux ++ pkgs.lib.platforms.darwin;
  };
}
