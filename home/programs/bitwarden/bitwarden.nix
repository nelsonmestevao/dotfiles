{
  cfg,
  config,
  lib,
  pkgs,
  ...
}:
let
  nonBlankStr = import ../../../lib/nonBlankStr.nix { inherit lib; };

  # Where the desktop app listens on Linux and on the Mac. The App Store,
  # Snap and Flatpak versions use other places.
  socket = "${config.home.homeDirectory}/.bitwarden-ssh-agent.sock";

  # True when this machine's Bitwarden should answer: it runs, and nobody
  # came in over SSH with an agent of their own.
  useBitwarden = pkgs.writeShellScript "use-bitwarden-ssh-agent" ''
    [ -S ${lib.escapeShellArg socket} ] || exit 1
    [ -z "$SSH_CONNECTION" ] || [ -z "$SSH_AUTH_SOCK" ] || [ "$SSH_AUTH_SOCK" = ${lib.escapeShellArg socket} ]
  '';

  # ssh-keygen doesn't read IdentityAgent from the SSH config, and an app
  # opened from the Dock doesn't get the shell's SSH_AUTH_SOCK.
  # bin/doctor knows this program by its name.
  sign = pkgs.writeShellScript "bitwarden-ssh-sign" ''
    if ${useBitwarden}; then
      export SSH_AUTH_SOCK=${lib.escapeShellArg socket}
    fi
    exec ${lib.getExe' pkgs.openssh "ssh-keygen"} "$@"
  '';
in
{
  options.sshAgent = lib.mkEnableOption ''
    Bitwarden's SSH agent for ssh and for signing commits. Turn on "Enable SSH
    agent" in the desktop app too'';

  options.sshKey = lib.mkOption {
    type = lib.types.nullOr nonBlankStr;
    default = null;
    example = "ssh-ed25519 AAAA…";
    description = ''
      The public key of this machine. ssh offers it before the other keys in
      the vault, because a server hangs up after a few wrong ones.
    '';
  };

  home.packages = with pkgs; [
    bws
    bitwarden-cli
  ];

  # For the tools that only look at SSH_AUTH_SOCK, like ssh-add. Home Manager
  # keeps a forwarded agent.
  sshAuthSock = lib.mkIf cfg.sshAgent {
    enable = true;
    initialization = {
      bash = "export SSH_AUTH_SOCK=${lib.escapeShellArg socket}";
      fish = "set -x SSH_AUTH_SOCK ${lib.escapeShellArg socket}";
      nushell = "$env.SSH_AUTH_SOCK = ${builtins.toJSON socket}";
    };
    # The app makes the socket, not a unit. It starts with the desktop.
    systemd.socketProviderUnit = "graphical-session.target";
  };

  # Only the public key: the private one stays in the vault. The SSH config
  # names it without .pub. ssh adds that itself, and would try to read a name
  # that ends in .pub as a private key.
  home.file.".ssh/bitwarden.pub" = lib.mkIf (cfg.sshAgent && cfg.sshKey != null) {
    text = "${cfg.sshKey}\n";
  };

  programs.ssh.settings.bitwarden = lib.mkIf cfg.sshAgent {
    header = ''Match exec "${useBitwarden}"'';
    IdentityAgent = ''"${socket}"'';
    # Naming one key turns off ssh's default ones, so the usual file is named
    # too.
    IdentityFile = lib.mkIf (cfg.sshKey != null) [
      "~/.ssh/bitwarden"
      "~/.ssh/id_ed25519"
    ];
  };

  dotfiles.programs.git.signingProgram = lib.mkIf cfg.sshAgent (lib.mkDefault "${sign}");
}
