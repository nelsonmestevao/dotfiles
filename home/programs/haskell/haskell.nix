{
  cfg,
  lib,
  pkgs,
  mkSymlink,
  ...
}:
{
  # GHC runs on a Mac, but libGL and libGLU below don't exist there.
  platforms = [ "linux" ];

  options.openGL = lib.mkEnableOption "the OpenGL libraries in every session's LD_LIBRARY_PATH, for programs built with freeglut";

  home.packages = with pkgs; [
    ghc
    # haskell.compiler.ghc912
    haskellPackages.haskell-language-server

    # haskellPackages.lhs2tex
    haskellPackages.cabal-install
    # HLS formats .cabal files with it (nvim's plugins.lua picks it). Not
    # cabal-fmt: that turns `license: NONE` into an empty field.
    haskellPackages.cabal-gild
    # haskellPackages.hindent
    haskellPackages.hlint

    # haskellPackages.HUnit
    # haskellPackages.gloss

    # haskellPackages.pandoc
    # haskellPackages.pandoc-citeproc
    # haskellPackages.pandoc-include-code
    # haskellPackages.patat

    # OpenGL
    freeglut
    libGL
    libGLU
    libGLU.dev
    mesa
    mesa_glu
    libx11
  ];

  # The OpenGL libraries, for programs built with freeglut. Set once per
  # session, not by every shell, so it doesn't grow in nested shells. It has no empty entry when it was
  # unset, since that would make programs look for libraries in the current
  # folder.
  # Only where it's on: on another distro, it would make the distro's own GL
  # programs load Nix's libGL.
  home.sessionVariables.LD_LIBRARY_PATH = lib.mkIf cfg.openGL "${pkgs.freeglut}/lib:${pkgs.libGL}/lib\${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}";

  # ghcup's paths, when ghcup is installed. In the file every zsh reads, so
  # scripts and editors that build Haskell get them too.
  programs.zsh.envExtra = ''
    [ -f ~/.ghcup/env ] && source ~/.ghcup/env
  '';

  home.shellAliases = {
    cbe = "cabal run --verbose=0";
    cbr = "cabal repl";
    cbt = "cabal test --enable-coverage --verbose=0";
    cbdt = "cabal repl --build-depends=QuickCheck,doctest --with-ghc=doctest --verbose=0";
    cbh = "cabal haddock";
  };

  home.file.".ghci" = mkSymlink ./ghci;
}
