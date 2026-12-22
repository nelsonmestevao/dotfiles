# Small shell commands of my own, by name. plain.nix, next to this file, adds
# them to its list, so each one is a program that a user file turns on.
{ pkgs }:
let
  # Home Manager and NixOS use different profile folders and link names.
  mkGenerationDiff =
    name: dir: prefix:
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = with pkgs; [
        coreutils # GNU stat takes the same flags on Linux and macOS.
        fzf
        nix # nvd calls nix, nix-build and nix-store.
        nvd
      ];
      text = ''
        PROFILE_DIR="${dir}"
        GENERATION_PREFIX="${prefix}"
      ''
      + builtins.readFile ./generation-diff.sh;
    };
in
{
  pkgversion = pkgs.writeShellApplication {
    name = "pkgversion";
    runtimeInputs = [ pkgs.nix ];
    runtimeEnv.NIXPKGS_REV = (pkgs.lib.importJSON ../../flake.lock).nodes.nixpkgs.locked.rev;
    text = ''
      if [[ -z "''${1:-}" ]]; then
        echo "Package name is required" >&2
        exit 1
      fi
      revision="''${2:-$NIXPKGS_REV}"
      version=$(nix eval --raw "github:NixOS/nixpkgs/$revision#$1.version")
      printf '%s\n' "$version"
    '';
  };

  wake-hades = pkgs.writeShellApplication {
    name = "wake-hades";
    runtimeInputs = [ pkgs.wakeonlan ];
    text = ''
      wakeonlan 2c:f0:5d:59:3c:0d
    '';
  };

  # Resolve the state directory when hm-diff runs, just as Home Manager does.
  hm-diff =
    mkGenerationDiff "hm-diff" "\${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles"
      "home-manager-";
  nixos-diff = mkGenerationDiff "nixos-diff" "/nix/var/nix/profiles" "system-";
}
