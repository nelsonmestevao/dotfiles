{
  pkgs,
  ...
}:
{
  platforms = [ "linux" ];

  home.packages = with pkgs; [
    obs-cli
    obs-cmd
    obs-studio
  ];
}
