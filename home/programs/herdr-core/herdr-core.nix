{
  lib,
  pkgs,
  isDarwin,
  ...
}:
{
  # On macOS, Herdr.app installs herdr-core itself.
  home.packages = lib.optionals (!isDarwin) (
    with pkgs;
    [
      herdr-core
    ]
  );
}
