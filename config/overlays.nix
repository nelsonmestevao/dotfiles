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

  # Leaves out Whisper, ffmpeg's speech-to-text filter. It brings in
  # whisper-cpp and llama-cpp, which I don't use, and llama-cpp's tests fail on
  # the Mac. This is a choice, not a fix to wait for, so it has no expiry.
  ffmpegWithoutWhisper = _final: prev: {
    ffmpeg-full = prev.ffmpeg-full.override { withWhisper = false; };
  };
in
[
  # `pkgs.expiry`: the helpers that make an override say when it can go.
  (_final: prev: { expiry = import ../lib/expiry.nix prev.lib; })
  ffmpegWithoutWhisper
  inputs.claude-code.overlays.default
  inputs.codex-cli-nix.overlays.default
  # The orca flake's overlay names its app `orca`, which would replace GNOME's
  # screen reader of the same name (NixOS installs it with GNOME). Take the
  # app from that overlay but expose it as `orca-app` instead.
  (final: prev: { orca-app = (inputs.orca.overlays.default final prev).orca; })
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
      # git-sim uses unstable's ffmpeg-full.
      overlays = [ ffmpegWithoutWhisper ];
    };
  })
]
