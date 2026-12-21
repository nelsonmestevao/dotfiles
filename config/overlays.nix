# ── Overlays ───────────────────────────────────────────────────────────────
#
# Shared by every NixOS, nix-darwin and home-manager configuration, so a
# package fixed here is the same package everywhere. Takes all the flake
# inputs, so using a new flake only needs it in flake.nix `inputs` and its
# overlay here.
#
# A package patched here is wrapped in `final.expiry.expiresWhen` (see
# lib/expiry.nix), so it warns once the fix is out and the patch can go. It is
# also listed in lib/packages.nix, so it can be built on its own.
inputs:
let
  # A flake's own package for this system, for a flake that has no overlay.
  fromFlake = prev: name: inputs.${name}.packages.${prev.stdenv.hostPlatform.system}.default;
in
[
  # `pkgs.expiry`: the helpers that make an override say when it can go.
  (_final: prev: { expiry = import ../lib/expiry.nix prev.lib; })
  inputs.claude-code.overlays.default
  inputs.codex-cli-nix.overlays.default
  inputs.herdr-app-nix.overlays.default
  # The orca flake's overlay names its app `orca`, which would replace GNOME's
  # screen reader of the same name (NixOS installs it with GNOME). Take the
  # app from that overlay but expose it as `orca-app` instead.
  (final: prev: { orca-app = (inputs.orca.overlays.default final prev).orca; })
  (final: prev: {
    # Herdr rings the tab's focused pane even while a side panel mod (notes,
    # files, graph) or a dialog has the keyboard. The patch drops the ring then.
    # Fixed in herdr-app's commit 558cf56 (herdrdev/herdr-app#362), after
    # 0.1.12. A build between releases may already have it, so this warns on
    # any new version: that is when someone has to look.
    herdr-app =
      final.expiry.expiresWhen (prev.herdr-app.version != "0.1.11")
        "herdr-app is now ${prev.herdr-app.version}. If it has upstream commit 558cf56, drop its patch in config/overlays.nix."
        (
          prev.herdr-app.overrideAttrs (old: {
            patches = (old.patches or [ ]) ++ [ ../home/programs/herdr-app/focus-ring-follows-keyboard.patch ];
          })
        );
  })
  # Packages taken straight from a flake that has no overlay of its own.
  (_final: prev: {
    zen-browser = fromFlake prev "zen-browser";
    # Not in nixpkgs.
    crit = fromFlake prev "crit";
    # vicinae from its own flake, which is newer than nixpkgs' copy. The
    # NixOS and home-manager modules use `pkgs.vicinae`, so there's one name
    # for it.
    vicinae = fromFlake prev "vicinae";
  })
  (_final: prev: {
    unstable = import inputs.nixpkgs-unstable {
      system = prev.stdenv.hostPlatform.system;
      config.allowUnfree = true;
    };
  })
]
