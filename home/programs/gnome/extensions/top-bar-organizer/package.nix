# Top Bar Organizer, marked as working on GNOME 51. Version 16 does, but its
# metadata stops at 50, so GNOME Shell doesn't load it.
{ pkgs }:
let
  upstream = pkgs.gnomeExtensions.top-bar-organizer;
  # The version this was checked for. Any other one warns, so someone looks at
  # whether it lists GNOME 51 itself.
  patchedFor = "16";
in
pkgs.expiry.expiresWhen (upstream.version != patchedFor)
  "top-bar-organizer is now ${upstream.version}. If its metadata.json lists GNOME 51, delete home/programs/gnome/extensions/top-bar-organizer/package.nix and the `package` line next to it. If not, set patchedFor there."
  (
    upstream.overrideAttrs (old: {
      nativeBuildInputs = (old.nativeBuildInputs or [ ]) ++ [ pkgs.jq ];
      postPatch = (old.postPatch or "") + ''
        jq '."shell-version" += ["51"]' metadata.json > metadata.new
        mv metadata.new metadata.json
      '';
    })
  )
