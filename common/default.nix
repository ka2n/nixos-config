# Common configuration shared across all hosts
{ config, pkgs, lib, inputs, pkgs-unstable, configRevision, llm-agents, ... }:

let
  roots = pkgs.buildGoModule {
    pname = "roots";
    version = "0.4.1";
    src = pkgs.fetchFromGitHub {
      owner = "k1LoW";
      repo = "roots";
      rev = "v0.4.1";
      hash = "sha256-ACMRfWY/lhc3C/KVhuUyS1rgkSHGWPxZrmYt+pXupJI=";
    };
    vendorHash = "sha256-uxcT5VzlTCxxnx09p13mot0wVbbas/otoHdg7QSDt4E=";
  };

  cica = pkgs.stdenvNoCC.mkDerivation rec {
    pname = "cica";
    version = "5.0.3";
    src = pkgs.fetchzip {
      url =
        "https://github.com/miiton/Cica/releases/download/v${version}/Cica_v${version}.zip";
      hash = "sha256-BtDnfWCfD9NE8tcWSmk8ciiInsspNPTPmAdGzpg62SM=";
      stripRoot = false;
    };
    installPhase = ''
      runHook preInstall
      install -Dm644 *.ttf -t $out/share/fonts/truetype
      runHook postInstall
    '';
  };
in {
  imports = [
    ../modules/network-tuning.nix
    ../modules/desktop-responsiveness.nix
    ../modules/zen-browser
    ../modules/mise
    ../modules/wayland-scripts
    ../modules/river
    ../modules/xremap.nix
    ../modules/webcam-flicker.nix
    ../modules/local-ca
    ../modules/display/dell-s2722qc-edid.nix
    ../modules/display/wlroots-broadcast-rgb.nix
    ../modules/jai
  ];
  # System revision tracking
  system.configurationRevision = configRevision;

  # Nix settings
  nix.settings.http-connections = 50;
  nix.settings.auto-optimise-store = true;
  nix.settings.experimental-features = [ "nix-command" "flakes" ];
  nix.settings.trusted-users = [ "root" "@wheel" ];
  nix.settings.accept-flake-config = true;

  # Binary caches
  # cache.numtide.com omits Priority in its nix-cache-info, so Nix treats it
  # as priority 0 and prefers it over cache.nixos.org (priority 40) for every
  # path it mirrors — including full nixpkgs closures like chromium. Pin it
  # below cache.nixos.org so only llm-agents-specific paths come from it.
  nix.settings.substituters = [
    "https://nix-community.cachix.org"
    "https://cache.nixos.org"
    "https://cache.numtide.com?priority=60"
    "https://himmelblau.cachix.org"
  ];
  nix.settings.trusted-public-keys = [
    "cache.nixos.org-1:6NCHdD59X431o0gWypbMrAURkbJ16ZPMQFGspcDShjY="
    "nix-community.cachix.org-1:mB9FSh9qf2dCimDSUo8Zy7bkq5CX+/rkCWyvRCYg3Fs="
    "himmelblau.cachix.org-1:yu8mq/NIBYsZHWzo4SOge97gpf02qugdZFT/JdRkswc="
    "niks3.numtide.com-1:DTx8wZduET09hRmMtKdQDxNNthLQETkc/yaX7M4qK0g="
  ];
  # This network intermittently kills long-lived HTTPS connections to
  # Cloudflare (cache.numtide.com) mid-transfer; the 300 s default means each
  # dead connection hangs the build for 5 minutes per retry. Fail fast and
  # retry more often — retries resume from the last received offset.
  nix.settings.stalled-download-timeout = 20;
  nix.settings.download-attempts = 10;
  nixpkgs.config.allowUnfree = true;

  # nh - Nix helper
  programs.nh = {
    enable = true;
    clean = {
      enable = true;
      dates = "weekly";
      extraArgs = "--keep-since 30d --keep-one";
    };
    flake = "/home/shared/nixos-config";
  };

  # Show diff of updates with nvd
  system.activationScripts.diff = {
    supportsDryActivation = true;
    text = ''
      ${pkgs.nvd}/bin/nvd --nix-bin-dir=${pkgs.nix}/bin diff /run/current-system "$systemConfig"
    '';
  };

  # Bootloader
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;

  # Firmware updates (EC firmware is managed by hardware, fwupd for BIOS/UEFI updates)
  services.fwupd.enable = true;

  # Use Zen kernel for desktop-optimized performance (low latency, interactive)
  boot.kernelPackages = lib.mkDefault pkgs.linuxPackages_zen;
  boot.kernelParams = [ "mitigations=off" ];

  # Networking
  networking.networkmanager.enable = true;
  networking.networkmanager.wifi.powersave = false;
  # Workaround for iptables 1.8.11 bug breaking Docker bridge networks
  # https://github.com/NixOS/nixpkgs/issues/417641
  networking.firewall.trustedInterfaces = [ "br+" ];
  services.avahi.enable = true;
  services.avahi.nssmdns4 = true;
  services.avahi.ipv6 = false;

  # Timezone and locale
  time.timeZone = "Asia/Tokyo";
  i18n.defaultLocale = "en_US.UTF-8";
  i18n.extraLocaleSettings = { LC_CTYPE = "ja_JP.UTF-8"; };
  i18n.supportedLocales =
    [ "en_US.UTF-8/UTF-8" "ja_JP.UTF-8/UTF-8" "C.UTF-8/UTF-8" ];
  i18n.inputMethod.enable = true;
  i18n.inputMethod.type = "fcitx5";
  i18n.inputMethod.fcitx5.waylandFrontend = true;
  i18n.inputMethod.fcitx5.addons = with pkgs; [ fcitx5-gtk fcitx5-cskk ];

  # fcitx5入力メソッド設定
  i18n.inputMethod.fcitx5.settings = {
    inputMethod = {
      "Groups/0" = {
        Name = "Default";
        "Default Layout" = "us";
        DefaultIM = "cskk";
      };
      "Groups/0/Items/0".Name = "cskk";
      "Groups/0/Items/1".Name = "keyboard-us";
      GroupOrder."0" = "Default";
    };
    # Disable the Unicode addon's GTK-compatible Ctrl+Shift+U hex-input
    # mode so it doesn't shadow foot's show-urls-launch binding.
    # DirectUnicodeMode is a top-level option; under [Unicode] it is ignored.
    addons.unicode.globalSection.DirectUnicodeMode = "";
  };

  # River session target (for River compositor)
  systemd.user.targets.river-session = {
    unitConfig = {
      Description = "River compositor session";
      Documentation = [ "man:systemd.special(7)" ];
      BindsTo = [ "graphical-session.target" ];
      Wants = [ "graphical-session-pre.target" ];
      After = [ "graphical-session-pre.target" ];
    };
  };

  # Kanshi - auto display configuration for River
  systemd.user.services.kanshi = {
    unitConfig = {
      Description = "Dynamic display configuration";
      Documentation = [ "man:kanshi(1)" ];
      PartOf = [ "graphical-session.target" ];
    };
    serviceConfig = {
      Type = "simple";
      ExecStart = "${pkgs.kanshi}/bin/kanshi";
      Restart = "on-failure";
      RestartSec = 2;
    };
    wantedBy = [ "river-session.target" ];
  };

  # Keyboard
  services.xserver.xkb = {
    layout = "us";
    variant = "";
  };

  services.eternal-terminal.enable = true;
  networking.firewall.allowedTCPPorts = [ 2022 ];

  # xremap
  programs.xremap.enable = true;

  # User
  users.users.k2 = {
    isNormalUser = true;
    description = "k2";
    extraGroups = [ "networkmanager" "wheel" "docker" "uinput" "libvirtd" ];
  };

  # Disable speech-dispatcher (pulls in espeak-ng + mbrola voice data ~1.3GB).
  # Not used; re-enable if accessibility/TTS becomes needed.
  services.speechd.enable = false;

  # Common packages
  environment.systemPackages = (with pkgs; [
    # Editors
    neovim
    tree-sitter # required by nvim-treesitter (main) to build parsers

    # CLI tools
    coreutils
    gawk
    file
    bubblewrap # Sandboxing tool
    gh
    gh-markdown-preview
    wget
    curl
    chezmoi
    tree
    tig
    ldns # drill
    dig
    ripgrep
    jq
    fzf
    fd
    roots
    bat
    colordiff
    peco
    yazi
    pulsemixer
    wiremix # PipeWire TUI mixer
    alsa-utils # arecord, aplay
    sox # rec, play, sox
    gtklock # Screen locker (ext-session-lock-v1)
    libsecret
    gcr
    playerctl
    bluetui

    # From aqua migration (system-level tools)
    yq-go
    cloudflared
    pkgs-unstable.trzsz-ssh # tssh

    # Terminal
    alacritty-graphics
    (tmux.override { withSixel = true; })

    # Shell enhancements
    # Keep the executable path stable across Home Manager profile layouts.
    fish
    starship
    pkgs-unstable.atuin

    # Keyboard/Input
    warpd
    inputactions-ctl
    inputactions-standalone # Mouse/touchpad gestures standalone (for River)

    # Development
    go
    python3
    nodejs

    # NOTE: herdr should install via official script, I need live session migration.
    # NOTE: osewa too (https://osewa.dev/install.sh); it self-updates via `osewa update`.
    pkgs.claude-code
    llm-agents.codex
    llm-agents.antigravity-cli
    llm-agents.ccusage
    agent-browser
    lightpanda
    llm-agents.rtk
    llm-agents.pi
    nexus-cli

    delta
    inputs.hunk.packages.${pkgs.stdenv.hostPlatform.system}.hunk

    # Build tools
    gcc
    gnumake
    cmake
    pkg-config
    binutils
    zlib
    readline
    libyaml
    libffi
    ncurses
    gdbm
    openssl
    cacert
    rustup
    groff
    autoconf
    automake
    bison
    libtool
    jemalloc
    patchelf
    unzip
    p7zip

    # Browsers
    google-chrome
    firefox

    # Communication
    # Force native Wayland with fractional scaling on River; upstream's
    # --ozone-platform-hint=auto still falls back to XWayland (blurry at 1.5x).
    (pkgs.symlinkJoin {
      name = "slack-${pkgs.slack.version}";
      paths = [ pkgs.slack ];
      postBuild = ''
        rm $out/bin/slack $out/share/applications/slack.desktop
        cp ${pkgs.slack}/bin/slack $out/bin/slack
        chmod +w $out/bin/slack
        substituteInPlace $out/bin/slack \
          --replace-fail "--ozone-platform-hint=auto --enable-features=WaylandWindowDecorations,WebRTCPipeWireCapturer" \
                         "--ozone-platform=wayland --enable-features=WaylandFractionalScaleV1,WaylandWindowDecorations,WebRTCPipeWireCapturer"
        cp ${pkgs.slack}/share/applications/slack.desktop $out/share/applications/slack.desktop
        chmod +w $out/share/applications/slack.desktop
        substituteInPlace $out/share/applications/slack.desktop \
          --replace-fail "${pkgs.slack}/bin/slack" "$out/bin/slack"
      '';
    })

    # Note-taking
    # GUI wrapper is renamed to obsidian-gui so the bundled official CLI can
    # own the `obsidian` name, as upstream docs/skills assume `obsidian <cmd>`
    (pkgs-unstable.obsidian.overrideAttrs (old: {
      postInstall = (old.postInstall or "") + ''
        mv $out/bin/obsidian $out/bin/obsidian-gui
        ln -s obsidian-cli $out/bin/obsidian
        substituteInPlace $out/share/applications/md.obsidian.Obsidian.desktop \
          --replace-fail "Exec=obsidian %u" "Exec=$out/bin/obsidian-gui %u"
      '';
    }))

    # Office
    libreoffice

    # Design
    figma-linux

    # File manager
    thunar

    # Media
    vlc
    feh
    wl-screenrec
    mplayer # lolcommits (webcam capture)
    imagemagick # lolcommits (image overlay)

    # System utilities
    blueman
    pavucontrol
    dex # XDG autostart runner
    # tailscale-systray removed - using official `tailscale systray` command
    darkman # Dark/light mode daemon
    sound-theme-freedesktop
    pulseaudio

    # GUI Settings tools
    networkmanagerapplet # nm-applet + nm-connection-editor
    nwg-look # GTK theme settings (lxappearance alternative)
    cameractrls # Webcam settings (Camset)
    cameractrls-gtk3

    # Music
    spotify

    # Password Manager
    keeper-desktop

    # Wayland / River
    wl-clipboard
    clipse # Clipboard manager TUI
    waybar
    rofi
    grim
    slurp
    satty # Screenshot annotation tool
    mako # notification daemon (omarchy style)
    libnotify
    darkman
    wlsunset
    glib
    gtk3 # gtk-launch
    wlopm # DPMS control for wlroots compositors
    # hypridle is managed by home-manager services.hypridle (avoid systemd unit conflict)
    wlr-randr # Monitor configuration for wlroots compositors (River)
    kanshi # Auto display configuration for wlroots compositors

    # Theming (omarchy style)
    gnome-themes-extra # Adwaita GTK theme
    yaru-theme # Yaru icon theme
    nordic

    # SKK
    skkDictionaries.l
  ]);

  # Link SKK dictionaries to /run/current-system/sw/share/skk/
  environment.pathsToLink = [ "/share/skk" ];

  # Provide /bin/bash, /usr/bin/env, etc. for compatibility with FHS scripts
  services.envfs.enable = true;

  # Add $HOME/.local/bin to PATH
  environment.sessionVariables.PATH = [ "$HOME/.local/bin" ];

  # GTK Emacs keybindings (Ctrl-W for word delete, etc.)
  environment.sessionVariables.GTK_KEY_THEME = "Emacs";
  # Enable native Wayland for Electron/Chromium apps (Slack, Obsidian, Chrome, 1Password, Claude Desktop)
  environment.sessionVariables.NIXOS_OZONE_WL = "1";
  environment.sessionVariables.ELECTRON_OZONE_PLATFORM_HINT = "wayland";

  documentation.man.cache.enable = false;
  documentation.info.enable = false;
  documentation.nixos.enable = false;

  # nix-ld is configured by programs.mise module
  # Fish is configured in home-manager (for plugin support)
  programs.git.enable = true;
  programs.neovim.enable = true;
  programs.neovim.defaultEditor = true;
  programs.neovim.viAlias = true;
  programs.neovim.vimAlias = true;

  # File manager
  programs.thunar.enable = true;
  programs.xfconf.enable = true;
  programs.thunar.plugins = with pkgs; [ thunar-archive-plugin thunar-volman ];
  services.gvfs.enable = true;
  services.tumbler.enable = true;

  # Zen Browser
  programs.zen-browser.enable = true;

  # River (with fallback init for users without ~/.config/river/init)
  programs.river-with-fallback.enable = true;

  # Screen locker (PAM authentication)
  security.pam.services.gtklock = { };

  # Polkit
  security.polkit.enable = true;

  programs.seahorse.enable = true;
  services.gnome.gnome-keyring.enable = true;
  # security.pam.services.<dm>.enableGnomeKeyring is configured per-host

  # 1Password
  programs._1password.enable = true;
  programs._1password-gui = {
    enable = true;
    polkitPolicyOwners = [ "k2" ];
  };

  # Allow Zen Browser to connect to 1Password
  environment.etc."1password/custom_allowed_browsers" = {
    text = ''
      zen
    '';
    mode = "0755";
  };

  # Codex reads /etc/codex/config.toml as the system layer beneath ~/.codex/config.toml
  # (which Codex itself rewrites, so it can't be nix-managed). It has no include directive.
  environment.etc."codex/config.toml".source =
    (pkgs.formats.toml { }).generate "codex-config.toml" {
      tui.keymap.global.open_external_editor = [ "ctrl-g" "alt-e" ];
    };

  # mise - polyglot runtime manager
  programs.mise.enable = true;

  # Wayland utility scripts (terminal wrappers, rofi scripts)
  programs.wayland-scripts.enable = true;

  # NoiseTorch - microphone noise suppression
  programs.noisetorch.enable = true;

  # Display manager is configured per-host
  services.xserver.desktopManager.runXdgAutostartIfNone = true;
  xdg.portal.enable = true;
  xdg.portal.wlr = {
    enable = true;
    settings.screencast = {
      chooser_type = "simple";
      chooser_cmd = lib.getExe pkgs.wlr-chooser;
    };
  };
  systemd.user.services.xdg-desktop-portal-wlr.environment.XDPW_PERSIST_MODE = "transient";
  # System-level portal configuration
  # Note: User-level config (home-manager) overrides this via NIX_XDG_DESKTOP_PORTAL_DIR
  xdg.portal.config = {
    common = { default = [ "wlr" "gtk" ]; };
    river = { default = [ "wlr" "gtk" ]; };
  };

  # Services
  services.openssh.enable = true;
  services.tailscale.enable = true;
  programs.mosh.enable = true;
  programs.jai.enable = true;

  # Bluetooth
  hardware.bluetooth.enable = true;
  hardware.bluetooth.powerOnBoot = true;
  services.blueman.enable = true;

  # uinput for InputActions Standalone (user must be in 'uinput' group)
  # Also configured by modules/xremap.nix
  hardware.uinput.enable = true;

  # InputActions Daemon (requires root for libinput/uinput access)
  systemd.services.inputactionsd = {
    description = "InputActions Daemon (standalone)";
    wantedBy = [ "graphical.target" ];
    after = [ "graphical.target" ];
    serviceConfig = {
      ExecStart = "${pkgs.inputactions-standalone}/bin/inputactionsd";
      Restart = "on-failure";
      RestartSec = "5s";
    };
  };

  # Ollama (Vulkan)
  services.ollama = {
    enable = true;
    package = pkgs-unstable.ollama-vulkan;
  };

  # Audio (PipeWire)
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  # Docker
  virtualisation.docker = {
    enable = true;
    daemon.settings = { registry-mirrors = [ "https://mirror.gcr.io" ]; };
  };

  # KVM/QEMU virtualization
  virtualisation.libvirtd = {
    enable = true;
    qemu = {
      package = pkgs.qemu_kvm;
      swtpm.enable = true; # TPM emulation (Windows 11)
    };
  };
  programs.virt-manager.enable = true;

  fonts.packages = (with pkgs; [
    noto-fonts
    # 静的 per-weight の CJK を使う。可変フォント(VF)は Wine の dwrite が
    # named instance を独立ファミリ(例 "Noto Sans JP Thin")として誤登録し、
    # Wine 上の Chromium(Gather 等)が日本語を極細で描画してしまうため。
    noto-fonts-cjk-sans-static
    # google-fonts の "Noto Sans JP" は VF で上記問題の主因なので外す
    # (Noto Sans JP 相当は noto-fonts-cjk-sans-static の "Noto Sans CJK JP" で代替)
    (google-fonts.override { fonts = [ "Noto Serif JP" ]; })
    noto-fonts-color-emoji
    nerd-fonts.jetbrains-mono # omarchy waybar font
  ]) ++ [ cica ];

  fonts.fontconfig = {
    enable = true;
    defaultFonts = {
      serif = [ "Noto Serif" "Noto Serif JP" "Noto Serif CJK JP" ];
      sansSerif = [ "Noto Sans" "Noto Sans CJK JP" ];
      monospace = [ "Cica" "Noto Sans Mono CJK JP" ];
      emoji = [ "Noto Color Emoji" ];
    };
    localConf = ''
      <?xml version="1.0"?>
      <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
      <fontconfig>
        <!-- lang=ja の場合、JP フォントを CJK JP より優先 -->
        <match target="pattern">
          <test name="lang" compare="contains">
            <string>ja</string>
          </test>
          <test name="family" qual="any">
            <string>sans-serif</string>
          </test>
          <edit name="family" mode="prepend" binding="strong">
            <string>Noto Sans CJK JP</string>
          </edit>
        </match>
        <match target="pattern">
          <test name="lang" compare="contains">
            <string>ja</string>
          </test>
          <test name="family" qual="any">
            <string>serif</string>
          </test>
          <edit name="family" mode="prepend" binding="strong">
            <string>Noto Serif JP</string>
            <string>Noto Serif CJK JP</string>
          </edit>
        </match>
      </fontconfig>
    '';
  };

  security.pki.caCertificateBlacklist = [ "Comodo AAA Services root" ];

  # Local CA for HTTPS development (Caddy)
  security.localCA = {
    enable = true;
    certificateFile = ../certs/local-ca.crt;
    sopsSecretFile = ../secrets/local-ca.yaml;
    extraDomainsSecretFile = ../secrets/local-ca-extra-domains.enc;
  };
}
