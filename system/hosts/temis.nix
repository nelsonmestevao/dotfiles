{
  config,
  pkgs,
  ...
}:
{
  # ── System ───────────────────────────────────────────────────────────
  dotfiles.modules.locale.enable = true;
  # Keeps the user's services running after logout, for the Rex server.
  users.users.nelson.linger = true;

  # ── Boot ─────────────────────────────────────────────────────────────
  boot.loader.grub.enable = true;
  boot.loader.grub.device = "/dev/sda";
  boot.loader.grub.configurationLimit = 10;

  # ── Networking ───────────────────────────────────────────────────────
  dotfiles.modules.networking.enable = true;
  services.tailscale.enable = true;
  services.openssh.enable = true;
  # Keys only. The keys in ~/.ssh/authorized_keys on temis still work.
  services.openssh.settings = {
    PasswordAuthentication = false;
    KbdInteractiveAuthentication = false;
  };
  # That file is made by hand, and without it nobody gets in from another
  # machine. bin/doctor says so when it is missing.
  dotfiles.madeByHand.files = [
    {
      path = "${config.users.users.nelson.home}/.ssh/authorized_keys";
      what = "The keys that may log in over SSH. temis takes no passwords.";
      how = "Write in it the public key of each machine that may log in, one per line.";
    }
  ];

  networking.firewall.enable = false;

  # ── Packages & Virtualisation ────────────────────────────────────────
  dotfiles.modules.docker.enable = true;

  environment.systemPackages = with pkgs; [
    vim
    wget
  ];

  # `system.stateVersion` comes from this host's entry in config/hosts.nix.
}
