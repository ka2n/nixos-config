# Protect GUI and WebRTC (PipeWire / Wayland / browsers) responsiveness
# from heavy background workloads (Nix builds, Docker, compilers, swap, writeback).
{ config, pkgs, lib, ... }:

{
  # 1. Allow PipeWire and browser WebRTC audio threads to acquire RT priority
  security.rtkit.enable = true;

  # 2. Isolate heavy system daemons to background CPU/IO priority
  nix.daemonCPUSchedPolicy = "idle";
  nix.daemonIOSchedClass = "idle";

  systemd.services.nix-daemon.serviceConfig = {
    CPUWeight = 10;
    IOWeight = 10;
  };

  systemd.services.docker = lib.mkIf config.virtualisation.docker.enable {
    serviceConfig = {
      Nice = 10;
      CPUWeight = 20;
      IOWeight = 20;
      IOSchedulingClass = "idle";
    };
  };

  # 3. Compressed RAM swap (similar to macOS Compressed Memory) and bounded dirty writeback.
  # Use zram (priority 100) ahead of disk swap (priority -1) to avoid disk swap stalls.
  zramSwap = {
    enable = true;
    algorithm = "zstd";
    memoryPercent = 50;
    priority = 100;
  };

  boot.kernel.sysctl = {
    # With zramSwap (priority 100) active, use default swappiness (60) so cold
    # anonymous pages compress into zram instead of evicting hot file cache.
    "vm.swappiness" = 60;
    # Fixed byte limits prevent gigabytes of dirty pages from accumulating on
    # high-RAM hosts and causing multi-second synchronous writeback stalls.
    "vm.dirty_background_bytes" = 67108864; # 64 MiB
    "vm.dirty_bytes" = 268435456; # 256 MiB
  };

  # 4. Automatic user-space process QoS via ananicy-cpp
  # Deprioritize compilers/compressors/indexers while keeping compositors,
  # audio, and browsers responsive.
  services.ananicy = {
    enable = true;
    package = pkgs.ananicy-cpp;
    rulesProvider = pkgs.ananicy-rules-cachyos;
    # Supplement rules missing from ananicy-rules-cachyos (input pipeline & NixOS wrappers).
    # river / rivertile (-12) and foot / footclient (-4) are already covered by cachyos rules.
    extraRules = [
      {
        name = "xremap";
        type = "LowLatency_RT";
      }
      {
        name = "fcitx5";
        type = "LowLatency_RT";
      }
      {
        name = "herdr";
        type = "Doc-View";
      }
      {
        name = ".waybar-wrapped";
        type = "Doc-View";
      }
      {
        name = ".zen-wrapped";
        type = "Doc-View";
      }
    ];
  };
}
