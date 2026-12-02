{
  pkgs,
  mkSymlink,
  ...
}:
{
  platforms = [ "darwin" ];

  home.packages = with pkgs; [
    unstable.cmux
  ];

  # Terminal settings come from ghostty's config; cmux.json holds cmux-owned
  # settings such as keyboard shortcuts.
  xdg.configFile."cmux/cmux.json" = mkSymlink ./cmux.json;
}
