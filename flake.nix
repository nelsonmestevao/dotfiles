{
  description = "Nelson's Dotfiles";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    nixpkgs-unstable.url = "github:NixOS/nixpkgs/nixpkgs-unstable";

    home-manager = {
      url = "github:nix-community/home-manager/release-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    nix-darwin = {
      url = "github:nix-darwin/nix-darwin/nix-darwin-26.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    zen-browser = {
      url = "github:youwen5/zen-browser-flake";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    claude-code = {
      url = "github:sadjow/claude-code-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    codex-cli-nix = {
      url = "github:sadjow/codex-cli-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    orca = {
      url = "github:stslex/orca-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # No follows: vicinae must use its own nixpkgs, so the build matches the one
    # in vicinae.cachix.org and is downloaded instead of compiled.
    vicinae.url = "github:vicinaehq/vicinae";

    crit = {
      url = "github:tomasz-tomczyk/crit";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # The released binary, not a build from source.
    rex = {
      url = "https://pkgs.superlogical.com/rex/nix/stable.tar.gz";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    # A ready-made index of which package has which command, rebuilt upstream
    # every week, so no machine has to index nixpkgs itself.
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };
  outputs =
    inputs@{
      nixpkgs,
      home-manager,
      ...
    }:
    let
      inherit (nixpkgs) lib;

      # ── Configuration ────────────────────────────────────────────────────
      hosts = import ./config/hosts.nix;
      users = import ./config/users.nix;
      overlays = import ./config/overlays.nix inputs;

      # ── Assembly ─────────────────────────────────────────────────────────
      inherit
        (import ./lib {
          inherit
            inputs
            hosts
            users
            overlays
            ;
        })
        toolSystems
        hostSystems
        pkgsFor
        checkedData
        nixosConfigs
        darwinConfigs
        homeConfigs
        ;
    in
    {
      # `nix fmt`, which bin/format runs: Nix, shell and Lua (see
      # lib/formatter.nix).
      formatter = lib.genAttrs toolSystems (
        system:
        import ./lib/formatter.nix {
          inherit lib;
          pkgs = nixpkgs.legacyPackages.${system};
          root = inputs.self;
        }
      );

      # The packages this repo builds or changes itself, so each one can be
      # built alone, like `nix build .#git-sim`. lib/packages.nix finds them.
      packages = lib.genAttrs hostSystems (import ./lib/packages.nix { inherit lib pkgsFor; });

      # What the bin/ scripts need; the lint check brings its own tools (see
      # lib/checks.nix). The scripts start in this shell on their own, and
      # `nix develop` or direnv (.envrc) opens it.
      devShells = lib.genAttrs toolSystems (
        system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
        in
        {
          default = pkgs.mkShell {
            packages = with pkgs; [
              deadnix
              statix
              nixfmt
              gum
              # For .github/scripts/plan-builds and its tests.
              jq
              nh
              nix-diff
              # bin/doctor asks it for the remotes it has.
              rclone
              python3
              python3Packages.xonsh
              python3Packages.docopt
              nix-update
              # bin/test runs the Herdr mods' tests with it.
              nodejs
              # bin/test runs the prompt's mise segment in it.
              zsh
            ];
          };
        }
      );

      checks = lib.genAttrs hostSystems (
        import ./lib/checks.nix {
          inherit
            inputs
            checkedData
            nixosConfigs
            darwinConfigs
            homeConfigs
            ;
        }
      );

      # The cases in tests/lib.nix and tests/docs.nix, for nix-unit, which the
      # check `lib-tests` runs. They sit under `lib` because `nix flake check`
      # warns about an output it doesn't know, like `tests`.
      lib.tests = import ./tests/lib.nix { inherit nixpkgs home-manager; };

      nixosConfigurations = nixosConfigs;
      darwinConfigurations = darwinConfigs;
      homeConfigurations = homeConfigs;
    };
}
