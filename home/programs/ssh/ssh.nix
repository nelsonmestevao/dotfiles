{
  lib,
  pkgs,
  ...
}:
let
  # A tunnel's server is only reachable through Cloudflare. The full path, so
  # it also works in apps that don't get the shell's PATH.
  cloudflareTunnel.ProxyCommand = "${lib.getExe pkgs.cloudflared} access ssh --hostname %h";
in
{
  # Other programs add their own part: bitwarden its agent, colima its VM.
  programs.ssh = {
    enable = true;
    package = pkgs.openssh;
    # Home Manager is dropping its own defaults. The ones to keep are in "*".
    enableDefaultConfig = false;

    settings = {
      # ── Every host ─────────────────────────────────────────────────────
      "*" = {
        AddKeysToAgent = true;

        # Connections to the same host share one login, so git fetches are
        # quick and the agent asks once. %C is a short hash: a socket's path
        # can't be longer than about 100 characters on a Mac.
        ControlMaster = "auto";
        ControlPath = "~/.ssh/cm-%C";
        ControlPersist = "10m";

        # Notice a dead connection after three minutes instead of hanging.
        ServerAliveInterval = 60;
        ServerAliveCountMax = 3;
      };

      # ── Code ───────────────────────────────────────────────────────────
      "aur.archlinux.org".User = "aur";
      "github.com".User = "git";

      # ── Servers ────────────────────────────────────────────────────────
      "dpworx.prod" = {
        HostName = "dpworx.de";
        User = "dpworx";
      };
      "dpworx.stg" = {
        HostName = "staging.dpworx.de";
        User = "dpworx";
      };
      ha = {
        HostName = "ha.local";
        Port = 2222;
        User = "root";
      };
      plutus.HostName = "plu.tus";
      "plutus.estevao.org" = cloudflareTunnel;
      hades.HostName = "ha.des";
      "hades.estevao.org" = cloudflareTunnel;
      "hades.marmela.org" = cloudflareTunnel;
      pichu = {
        HostName = "pichu.marmela.org";
        User = "root";
      };
      zubat = {
        HostName = "zubat.marmela.org";
        User = "root";
      };
    };
  };
}
