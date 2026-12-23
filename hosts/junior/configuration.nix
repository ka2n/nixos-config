# Desktop-specific configuration
{ config, pkgs, pkgs-unstable, lib, inputs, llm-agents, ... }:

{
  imports = [
    ./disko.nix
    ./hardware-configuration.nix
    ../../common
    ../../modules/display-switch.nix
    ../../modules/display/dell-s2722qc-edid.nix
    ../../modules/hardware/amdgpu-polaris.nix
    ../../modules/hardware/crash-capture.nix
    inputs.home-manager.nixosModules.home-manager
  ];

  networking.hostName = "junior";

  # Prefer Wi-Fi over Ethernet so wired LAN (via Media Bridge) stays connected as a fallback.
  # NetworkManager defaults are Ethernet=100, Wi-Fi=600; inverting them routes traffic
  # through Wi-Fi whenever it is up without hardcoding any SSID in this public repo.
  networking.networkmanager.settings = {
    "connection-wifi-preferred" = {
      "match-device" = "type:wifi";
      "ipv4.route-metric" = 100;
      "ipv6.route-metric" = 100;
    };
    "connection-ethernet-fallback" = {
      "match-device" = "type:ethernet";
      "ipv4.route-metric" = 600;
      "ipv6.route-metric" = 600;
    };
  };

  # Both NICs share one subnet and Wi-Fi owns the preferred route, so the strict
  # check drops every IP packet that arrives on the wired NIC.
  networking.firewall.checkReversePath = "loose";

  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "backup";
    extraSpecialArgs = {
      inherit inputs pkgs-unstable llm-agents;
      variant = "desktop";
      riverBackgroundColor = "#c79081";
    };
    users.k2 = import ../../home/default.nix;
  };

  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.supportedFilesystems = ["ntfs"];

  environment.systemPackages = with pkgs; [
    foot
    ntfs3g
    darktable
    shotwell
    calibre
  ];

  # Display manager (greetd+tuigreet - Wayland native, lightweight TUI)
  services.greetd = {
    enable = true;
    settings.default_session.command = "${pkgs.tuigreet}/bin/tuigreet --time --remember --remember-user-session --sessions ${config.services.displayManager.sessionData.desktops}/share/wayland-sessions";
  };
  security.pam.services.greetd.enableGnomeKeyring = true;

  # AMD Polaris GPU fixes
  hardware.amdgpu.polaris.enable = true;

  # Capture kernel panics across the unclean resets this box takes every 1-3 days.
  # efi_pstore has recorded nothing, so use ramoops (reserved DRAM) instead.
  hardware.crashCapture.enable = true;

  # Fix for Zen 2 (Ryzen 9 3900X) idle hard resets: keep the CPU out of deep ACPI C2
  # state (confirmed stable: 28+ days continuous uptime without watchdog resets).
  # Same intent as BIOS "Power Supply Idle Control = Typical Current Idle", which the
  # BIOS UI doesn't expose on 1.S3. See docs/crash/junior-20260925-hw-watchdog-reset.md
  boot.kernelParams = [ "processor.max_cstate=1" ];

  # Enable display-switch service
  services.display-switch = {
    enable = true;
    config = ''
      ## USB device to watch for to trigger screen change
      usb_device = "05e3:0610"

      ## Specify which input to switch for _all_ DDC monitors.
      on_usb_connect = "Hdmi1"
      on_usb_disconnect = "Hdmi2"
    '';
  };

  fileSystems =
    let
      ntfs-drives = [
        "/data"
      ];
    in
    lib.genAttrs ntfs-drives (path: {
      options = [
        "uid=1000"
	"nofail"
      ];
    });

  # Force RGB Full Range on HDMI (DELL S2722QC)
  hardware.display.dellS2722qcRgb.enable = true;
  hardware.display.outputs."HDMI-A-1".edid = config.hardware.display.dellS2722qcRgb.edidFilename;
  hardware.display.wlrootsBroadcastRgbFull.enable = true;

  # Webcam flicker prevention (50Hz for East Japan)
  hardware.webcam.flickerPrevention = {
    enable = true;
    frequency = 50;
  };

  # Power button behavior
  services.logind.settings.Login.HandlePowerKey = "suspend";

  system.stateVersion = "25.11";
}
