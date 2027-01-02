{
  config,
  mkSymlink,
  ...
}:
{
  platforms = [ "darwin" ];

  # Starts the Linux VM that runs the Docker daemon at login, as a launchd
  # agent, and points the docker CLI at it. The docker program brings the CLI.
  services.colima.enable = true;

  # `ssh colima` opens a shell in the VM. Colima can add this line itself, but
  # not to a file in the store, so `sshConfig` is off in colima.yaml.
  programs.ssh.includes = [ "~/.colima/ssh_config" ];

  # The VM's settings, like its CPUs and memory. Colima writes through this
  # link on every start, so `colima start --edit` changes the repo's file. A
  # change takes effect when the VM restarts.
  #
  # Don't set `services.colima.profiles.<name>.settings`: Home Manager would
  # then write this file itself, and Colima couldn't.
  home.file."${config.services.colima.colimaHomeDir}/default/colima.yaml" = mkSymlink ./colima.yaml;
}
