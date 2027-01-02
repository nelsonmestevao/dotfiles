{ ... }:
{
  homebrew = {
    enable = true;
    enableZshIntegration = true;

    onActivation = {
      autoUpdate = true;
      upgrade = true;
      cleanup = "uninstall";
    };

    taps = [
    ];

    brews = [
    ];

    casks = [
      "openlogi"
      "bitwarden"
      "raycast"
      "spotify"
      "tailscale-app"
      "zen"
    ];

    masApps = { };
  };
}
