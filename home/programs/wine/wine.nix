{
  pkgs,
  ...
}:
{
  # nixpkgs' wine needs an x86 machine, and the Macs are ARM.
  platforms = [ "linux" ];

  home.packages = with pkgs; [
    wine
    winetricks
  ];
}
