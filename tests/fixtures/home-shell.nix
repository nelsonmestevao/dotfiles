# writeShellApplication puts runtimeInputs first on PATH, so supply the
# stand-ins at build time. Let fzf filter the rows without a terminal.
let
  flake = builtins.getFlake (toString ../..);
  pkgs = flake.inputs.nixpkgs.legacyPackages.${builtins.currentSystem};
  stat = pkgs.writeShellScriptBin "stat" ''
    link="''${!#}"
    if [[ $link == "''${EXPIRE_DURING_SCAN:-}" ]]; then
      ${pkgs.coreutils}/bin/unlink "$link" || exit "$?"
    fi
    if [[ $link == "''${FAIL_STAT:-}" ]]; then
      printf 'stat failed for %s\n' "$link" >&2
      exit 42
    fi
    exec ${pkgs.coreutils}/bin/stat "$@"
  '';
  scripts = import ../../home/programs/scripts.nix {
    pkgs = pkgs // {
      coreutils = pkgs.buildEnv {
        name = "home-test-coreutils";
        paths = [
          (pkgs.lib.hiPrio stat)
          pkgs.coreutils
        ];
      };
      nix = pkgs.writeShellScriptBin "nix" ''
        printf '%s\n' "$@" > "$HOME/nix-args"
        printf '1.0  beta'
        exit "$NIX_STATUS"
      '';
      fzf = pkgs.writeShellScriptBin "fzf" ''
        if [[ $FILTER == cancel ]]; then exit 130; fi
        if [[ -n $EXPIRE ]]; then unlink "$EXPIRE"; fi
        exec ${pkgs.fzf}/bin/fzf --exact --no-extended --filter="$FILTER" "$@"
      '';
      nvd = pkgs.writeShellScriptBin "nvd" ''printf '%s\n' "$@"'';
      wakeonlan = pkgs.writeShellScriptBin "wakeonlan" ''printf '%s\n' "$@"'';
    };
  };
in
pkgs.symlinkJoin {
  name = "home-scripts";
  paths = builtins.attrValues scripts;
}
