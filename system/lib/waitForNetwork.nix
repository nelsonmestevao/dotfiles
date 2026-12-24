# A command that waits for the network, for up to five minutes, and fails if
# it never comes:
#
#   preStart = waitForNetwork;
#
# A timer that fires as the laptop wakes runs before Wi-Fi is back. systemd's
# `network-online.target` can't hold it: that target is reached once, at boot,
# and stays reached through every sleep.
#
# "The network" is a default route. NetworkManager's own answer (`nm-online`)
# won't do: it says "connected" as soon as the Docker and Tailscale links are
# back, long before Wi-Fi.
{ pkgs }:
pkgs.lib.getExe (
  pkgs.writeShellApplication {
    name = "wait-for-network";
    runtimeInputs = with pkgs; [
      coreutils
      iproute2
    ];
    text = ''
      for _ in {1..150}; do
        if [[ -n "$(ip route show default)$(ip -6 route show default)" ]]; then
          exit 0
        fi
        sleep 2
      done

      echo "No network after five minutes." >&2
      exit 1
    '';
  }
)
