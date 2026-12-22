# Packages xonsh scripts that import spellbook.xsh, like mode and herd.
{ pkgs }:
let
  inherit (pkgs) lib;

  root = ../.;

  xonsh = pkgs.xonsh.override {
    extraPackages =
      ps: with ps; [
        docopt
      ];
  };

  # The installPhase lines for bin/<name>. It runs the script with a xonsh
  # that has docopt and with gum on PATH, and puts spellbook.xsh next to it.
  install = name: script: ''
    install -Dm755 ${lib.path.removePrefix root script} "$out/libexec/${name}/${name}"
    install -Dm644 scripts/spellbook.xsh "$out/libexec/${name}/spellbook.xsh"
    makeWrapper ${xonsh}/bin/xonsh "$out/bin/${name}" \
      --add-flags "--no-rc $out/libexec/${name}/${name}" \
      --prefix PATH : ${lib.makeBinPath [ pkgs.gum ]}
  '';
in
{
  # A package with one command for each script:
  #
  #   mkXonshPackage {
  #     pname = "herd";
  #     version = "0.3.0";
  #     scripts.herd = ./herd.xsh;
  #     meta.description = "...";
  #   }
  #
  # Anything else goes to mkDerivation as it is, like postInstall to wrap a
  # command once every script is in place.
  mkXonshPackage =
    { scripts, ... }@args:
    pkgs.stdenvNoCC.mkDerivation (
      removeAttrs args [ "scripts" ]
      // {
        src = lib.fileset.toSource {
          inherit root;
          fileset = lib.fileset.unions (lib.attrValues scripts ++ [ ./spellbook.xsh ]);
        };

        nativeBuildInputs = [ pkgs.makeWrapper ] ++ args.nativeBuildInputs or [ ];

        installPhase = ''
          runHook preInstall
          ${lib.concatStrings (lib.mapAttrsToList install scripts)}
          runHook postInstall
        '';
      }
    );
}
