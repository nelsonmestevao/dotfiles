{
  lib,
  isDarwin,
  isLinux,
  mkSymlink,
  ...
}:
{
  # The Rex server, as a systemd user service, and the `rex` command. Linux
  # only: on the Mac, Rex.app brings its own. The Mac reaches the others over
  # SSH, so nothing new listens on the network. A server stops when I log out
  # unless lingering is on: the NixOS host files turn that on, and another
  # distro needs `loginctl enable-linger` once.
  services.rex.enable = isLinux;

  # Rex can add a guard to the SSH config, for servers that don't know its
  # terminal. It is off: without the guard, Rex's terminals keep using xterm-256color, which every server knows.
  programs.rex.sshGuard = false;

  # The keys, for the app. Mac only for now: they use cmd. Rex reads the file
  # again with `rex config reload`.
  xdg.configFile."rex/init.lua" = lib.mkIf isDarwin (mkSymlink ./init.lua);
}
