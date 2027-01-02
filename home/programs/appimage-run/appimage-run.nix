{
  pkgs,
  ...
}:
{
  platforms = [ "linux" ];

  home.packages = with pkgs; [
    appimage-run
  ];
}
