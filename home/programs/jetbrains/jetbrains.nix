{
  pkgs,
  mkSymlink,
  ...
}:
{
  home.packages = with pkgs; [
    datagrip
  ];

  home.file.".ideavimrc" = mkSymlink ./ideavimrc;
}
