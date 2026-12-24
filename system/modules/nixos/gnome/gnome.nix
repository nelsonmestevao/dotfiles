{
  pkgs,
  ...
}:
{
  # NixOS turns these two on by itself only with the X server, which GNOME on
  # Wayland doesn't need. Without the cache, icons load slower. Without the
  # password window, ssh can't ask for one when it has no terminal.
  gtk.iconCache.enable = true;
  programs.ssh.enableAskPassword = true;

  services.displayManager.gdm.enable = true;
  services.desktopManager.gnome.enable = true;
  services.gnome.gnome-keyring.enable = true;

  security.pam.services = {
    login.enableGnomeKeyring = true;
    gdm.enableGnomeKeyring = true;
  };

  environment.gnome.excludePackages = with pkgs; [
    epiphany
    geary
    gedit
    gnome-characters
    gnome-console
    gnome-tour
    yelp
  ];
}
