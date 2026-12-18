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
        dir="${dir}"
        rows=()
        for link in "$dir"/${prefix}*-link; do
          [[ -e "$link" ]] || continue
          gen=''${link##*/${prefix}}
          gen=''${gen%-link}
          mtime=$(stat -c %Y -- "$link" 2>&1) || {
            status=$?
            # A generation can be removed between the existence check and stat.
            [[ -e "$link" ]] || continue
            printf '%s\n' "$mtime" >&2
            exit "$status"
          }
          printf -v row '%s\t%s\t%(%Y-%m-%d %H:%M)T  gen %s\t%s' \
            "$mtime" "$gen" "$mtime" "$gen" "$link"
          rows+=("$row")
        done
        if (( ''${#rows[@]} < 2 )); then
          echo "need at least 2 generations in $dir" >&2
          exit 1
        fi

        # Show newest first and diff oldest first. Break ties by generation number.
        selection=$(
          printf '%s\n' "''${rows[@]}" | sort -t $'\t' -k1,1nr -k2,2nr \
            | fzf --multi --delimiter=$'\t' --with-nth=3 \
                --header 'TAB to mark exactly 2, then Enter' \
            | sort -t $'\t' -k1,1n -k2,2n | cut -sf4-
        ) || {
          case $? in
            1|130) selection= ;; # No match or cancelled.
            *) exit "$?" ;;
          esac
        }
        mapfile -t picks <<< "$selection"
        if (( ''${#picks[@]} != 2 )) || [[ "''${picks[0]}" == "''${picks[1]}" ]]; then
          echo "pick exactly 2 generations"
          exit 1
        fi
        # A generation can be removed while fzf is open.
        for link in "''${picks[@]}"; do
          if [[ ! -e "$link" ]]; then
            echo "generation no longer exists: $link" >&2
            exit 1
          fi
        done
        nvd diff "''${picks[@]}"
      '';
    };
in
{
  pkgversion = pkgs.writeShellApplication {
    name = "pkgversion";
    runtimeInputs = [ pkgs.nix ];
    text = ''
      if [[ -z "''${1:-}" ]]; then
        echo "Package name is required"
        exit 1
      fi
      revision="''${2:-${(pkgs.lib.importJSON ../../flake.lock).nodes.nixpkgs.locked.rev}}"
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

  # Nix leaves $HOME alone (only ${ interpolates), so the shell expands it.
  hm-diff = mkGenerationDiff "hm-diff" "$HOME/.local/state/nix/profiles" "home-manager-";
  nixos-diff = mkGenerationDiff "nixos-diff" "/nix/var/nix/profiles" "system-";
}
