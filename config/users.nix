# Overlays are shared by every host and user; see ./overlays.nix.
#
# Git uses the name here and the email in home/users/<username>.nix.
{
  "nelson.estevao" = {
    name = "Nelson Estevão";
    extraGroups = [
      "docker"
    ];
  };
  nelson = {
    name = "Nelson Estevão";
    extraGroups = [
      "docker"
      "libvirtd"
      "lpadmin"
      "networkmanager"
      "wheel"
    ];
  };
}
