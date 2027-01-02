{
  pkgs,
  ...
}:
{
  platforms = [ "linux" ];

  home.packages = with pkgs; [
    gimp
  ];
}
