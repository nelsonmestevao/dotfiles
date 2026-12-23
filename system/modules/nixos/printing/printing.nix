{
  lib,
  pkgs,
  ...
}:
let
  printerHost = "BRWACF23CED0E9B.local";
in
{
  services.printing.enable = true;

  # The Brother HL-L3240CDW speaks IPP Everywhere (AirPrint) and prints PDF as
  # is, so it needs no driver from Brother. cups-browsed stays off: the
  # `implicitclass://` queue it makes on its own gets stuck without a word (the
  # queue turns off and jobs pile up, never converted for the printer), so the
  # queue below is set up by hand.
  services.printing.browsed.enable = false;

  # mDNS, so the printer's .local name resolves without a static DHCP lease.
  services.avahi.enable = true;
  services.avahi.nssmdns4 = true;
  services.avahi.openFirewall = true;

  hardware.printers.ensurePrinters = [
    {
      name = "Brother_HL_L3240CDW";
      description = "Brother HL-L3240CDW (driverless IPP)";
      deviceUri = "ipp://${printerHost}:631/ipp/print";
      model = "everywhere";
      ppdOptions = {
        PageSize = "A4";
        Duplex = "DuplexNoTumble";
      };
    }
  ];
  hardware.printers.ensureDefaultPrinter = "Brother_HL_L3240CDW";

  # `model = "everywhere"` asks the printer for its capabilities, so lpadmin
  # fails whenever the printer is off or on another network. NixOS runs lpadmin
  # at the end of CUPS's own start, so that failure stopped CUPS and systemd
  # started it again, every few seconds. Skip lpadmin until the printer's name
  # resolves. The name can resolve while the printer doesn't answer, so with
  # `set +e` a failed lpadmin only leaves its error in the log. CUPS keeps the
  # queue it already has.
  systemd.services.cups = {
    after = [ "avahi-daemon.service" ];
    postStart = lib.mkBefore ''
      ${pkgs.getent}/bin/getent hosts ${printerHost} >/dev/null || exit 0
      set +e
    '';
  };
}
