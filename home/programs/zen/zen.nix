{
  pkgs,
  ...
}:
{
  # The flake it comes from has no Mac package.
  platforms = [ "linux" ];

  # In about:config, zen.view.experimental-no-window-controls hides the window
  # buttons.
  home.packages = with pkgs; [
    zen-browser
  ];
}
