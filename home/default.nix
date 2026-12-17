{ config, pkgs, pkgs-unstable, inputs, lib, llm-agents, osConfig ? null
, variant ? "desktop", riverBackgroundColor ? null, ... }:
let
  hasHimmelblau = osConfig.services.himmelblau.enable or false;
  himmelblauSsoPackage =
    if hasHimmelblau then osConfig.services.himmelblau.ssoPackage else null;
  concatInstructionFragments = names:
    lib.concatMapStrings
    (name: builtins.readFile (./dotfiles/agents/instructions + "/${name}.md"))
    names;
  web-search = pkgs.writeShellScriptBin "web-search"
    (builtins.readFile
      (pkgs.replaceVars ./dotfiles/local/bin/web-search.sh {
        curl = lib.getExe pkgs.curl;
        jq = lib.getExe pkgs.jq;
      }));
  x-open-url = pkgs.writeScriptBin "x-open-url" ''
    #!${lib.getExe' pkgs.nodejs "node"}
    ${builtins.readFile ./dotfiles/local/bin/x-open-url.js}
  '';
  # Expand foot regex matches into a GitHub-ish URL and hand off to x-open-url.
  # Handles: host/org/repo[#num], org/repo#num, repo#num, repo #num, and #num.
  # For the last three the host/org/repo is inferred from the git origin.
  foot-open-github-ref = pkgs.writeShellScript "foot-open-github-ref"
    (builtins.readFile
      (pkgs.replaceVars ./dotfiles/local/bin/foot-open-github-ref.sh {
        x_open_url = lib.getExe x-open-url;
        git = lib.getExe pkgs.git;
        jq = lib.getExe pkgs.jq;
        gh = lib.getExe pkgs.gh;
      }));
  # Single POSIX-ERE regex used by foot for Ctrl+Shift+o. Capture group 1
  # carries the match (foot uses `matches[1]`); it includes at most one
  # leading boundary character which the script strips.
  footGhContent =
    "[a-z0-9][a-z0-9.-]*\\.[a-z]{2,}/[A-Za-z0-9][A-Za-z0-9._-]*/[A-Za-z0-9._-]+(#[0-9]+)?"
    + "|[A-Za-z0-9][A-Za-z0-9-]*/[A-Za-z0-9._-]+#[0-9]+"
    + "|[A-Za-z0-9][A-Za-z0-9._-]* ?#[0-9]+" + "|#[0-9]+";
  footGhRegex =
    "([^A-Za-z0-9_./#-](${footGhContent})|^(${footGhContent}))([^A-Za-z0-9_-]|$)";
  url-unwrap = pkgs.writeShellScript "url-unwrap" (builtins.readFile
    (pkgs.replaceVars ./dotfiles/local/bin/url-unwrap.sh {
      wl_copy = lib.getExe' pkgs.wl-clipboard "wl-copy";
      sed = lib.getExe pkgs.gnused;
      head = lib.getExe' pkgs.coreutils "head";
      wc = lib.getExe' pkgs.coreutils "wc";
      cat = lib.getExe' pkgs.coreutils "cat";
    }));
  mkUrlUnwrapService = description: pasteArgs: handlerArgs: {
    Unit = {
      Description = description;
      PartOf = [ "river-session.target" ];
      After = [ "river-session.target" ];
    };
    Service = {
      ExecStart = lib.concatStringsSep " " ([ (lib.getExe' pkgs.wl-clipboard "wl-paste") ]
        ++ pasteArgs ++ [ "--watch" "${url-unwrap}" ] ++ handlerArgs);
      Restart = "on-failure";
      RestartSec = 2;
    };
    Install.WantedBy = [ "river-session.target" ];
  };
  # git-wt lifecycle hooks (wt.hook / wt.deletehook in ~/.gitconfig)
  git-wt-hook = pkgs.writeShellScriptBin "git-wt-hook"
    (builtins.replaceStrings [ "@direnv@" ] [
      (lib.getExe pkgs.direnv)
    ] (builtins.readFile ./dotfiles/local/bin/git-wt-hook.sh));
  docker-compose-gc = pkgs.writeShellScriptBin "docker-compose-gc"
    (builtins.replaceStrings [ "@docker@" "@jq@" ] [
      (lib.getExe' pkgs.docker "docker")
      (lib.getExe pkgs.jq)
    ] (builtins.readFile ./dotfiles/local/bin/docker-compose-gc.sh));
  git-wt-deletehook = pkgs.writeShellScriptBin "git-wt-deletehook"
    (builtins.replaceStrings [ "@docker_compose_gc@" ] [
      (lib.getExe docker-compose-gc)
    ] (builtins.readFile ./dotfiles/local/bin/git-wt-deletehook.sh));
  claude-notify-waiting = pkgs.writeShellScriptBin "claude-notify-waiting"
    (builtins.readFile ./dotfiles/local/bin/claude-notify-waiting.sh);
  claude-notify-complete = pkgs.writeShellScriptBin "claude-notify-complete"
    (builtins.readFile ./dotfiles/local/bin/claude-notify-complete.sh);
  # Claude Code WorktreeCreate/WorktreeRemove hooks -> git-wt
  claude-worktree-hook = pkgs.writeShellScriptBin "claude-worktree-hook"
    (builtins.replaceStrings [
      "@cat@"
      "@jq@"
      "@git@"
      "@git_wt@"
      "@head@"
      "@tail@"
      "@hook_path@"
    ] [
      (lib.getExe' pkgs.coreutils "cat")
      (lib.getExe pkgs.jq)
      (lib.getExe pkgs.git)
      (lib.getExe pkgs.git-wt)
      (lib.getExe' pkgs.coreutils "head")
      (lib.getExe' pkgs.coreutils "tail")
      # git-wt resolves git and its wt.hook / wt.deletehook commands via PATH
      "${git-wt-hook}/bin:${git-wt-deletehook}/bin:${pkgs.git}/bin:${pkgs.coreutils}/bin"
    ] (builtins.readFile ./dotfiles/local/bin/claude-worktree-hook.sh));
  # ntn wrappers pinned to a Notion workspace. IDs come from
  # ~/.config/notion/workspaces.json (both workspaces are already logged in).
  # Resolves `ntn` via PATH on purpose: ~/.local/bin/ntn (self-updating install)
  # wins over pkgs.ntn, and that is the one we want to run.
  ntnWorkspaces = {
    ntn-mo = "26362da9-b5d4-4b76-84f2-aec290b3a933"; # Monicle
    ntn-mr = "1ef75278-f025-8107-ba77-0003c5068ae4"; # Monicle Research
  };
  ntnWorkspaceBins = lib.mapAttrsToList (name: id:
    pkgs.writeShellScriptBin name ''
      export NOTION_WORKSPACE_ID=${id}
      exec ntn "$@"
    '') ntnWorkspaces;
  zenBrowser = pkgs.wrapFirefox
    inputs.zen-browser.packages.${pkgs.stdenv.hostPlatform.system}.zen-browser-unwrapped {
      pname = "zen-browser";
      extraPolicies = lib.optionalAttrs hasHimmelblau {
        ExtensionSettings = {
          "linux-entra-sso@example.com" = {
            install_url =
              "https://github.com/siemens/linux-entra-sso/releases/download/v1.7.1/linux_entra_sso-1.7.1.xpi";
            installation_mode = "normal_installed";
          };
        };
      };
    };
in {
  home.stateVersion = "25.11";

  imports = [ inputs.nix-index-database.homeModules.nix-index ];

  home.packages = [
    pkgs.delta
    pkgs.lf
    pkgs.ffmpegthumbnailer
    pkgs.chafa
    pkgs.imagemagick # for convert and identify
  ] ++ lib.optional (riverBackgroundColor != null) pkgs.swaybg ++ [

    # Phase 3: Additional packages
    # tailscale-systray removed - using official `tailscale systray` command

    # From aqua migration (user-level tools)
    pkgs.ghq
    pkgs.git-who
    pkgs.kubectx
    pkgs.stern
    pkgs.just
    pkgs.jnv
    pkgs.lsd
    pkgs.curlie
    pkgs.git-wt
    pkgs.go-readability
    pkgs.rustxng
    web-search
    inputs.miru.packages.${pkgs.stdenv.hostPlatform.system}.default
    pkgs.mo
    pkgs.n
    pkgs.ntn
    pkgs.octorus
    (pkgs.writeShellScriptBin "octorus" ''
      exec ${pkgs.octorus}/bin/or "$@"
    '')

    # GitHub
    llm-agents.copilot-cli

    # Docker
    pkgs.docker-credential-helpers

    git-wt-hook
    git-wt-deletehook
    docker-compose-gc

    # Local bin scripts
    (pkgs.writeShellScriptBin "find-parent-package-dir"
      (builtins.replaceStrings [ "@git@" ] [ "${lib.getExe pkgs.git}" ]
        (builtins.readFile ./dotfiles/local/bin/find-parent-package-dir.sh)))

    (pkgs.writeShellScriptBin "mem" ''
      exec -a mem ${lib.getExe pkgs.n} "$@"
    '')

    (pkgs.writeShellScriptBin "task" ''
      exec -a task ${lib.getExe pkgs.n} "$@"
    '')

    (pkgs.writeShellScriptBin "ntn-todo-add"
      (builtins.replaceStrings [ "@ntn@" "@jq@" ] [
        (lib.getExe pkgs.ntn)
        (lib.getExe pkgs.jq)
      ] (builtins.readFile ./dotfiles/local/bin/ntn-todo-add.sh)))

    (pkgs.writeShellScriptBin "ntn-scratchpad-prepend"
      (builtins.replaceStrings [ "@ntn@" "@jq@" ] [
        (lib.getExe pkgs.ntn)
        (lib.getExe pkgs.jq)
      ] (builtins.readFile ./dotfiles/local/bin/ntn-scratchpad-prepend.sh)))

    x-open-url

    claude-notify-waiting
    claude-notify-complete
    claude-worktree-hook

    (pkgs.writeShellScriptBin "claude-statusline"
      (builtins.readFile ./dotfiles/local/bin/claude-statusline.sh))

    (pkgs.writeShellScriptBin "chrome-debug" (builtins.readFile
      (pkgs.replaceVars ./dotfiles/local/bin/chrome-debug.sh {
        google_chrome = lib.getExe pkgs.google-chrome;
        wl_copy = "${pkgs.wl-clipboard}/bin/wl-copy";
      })))

    (pkgs.writeShellScriptBin "chrome-debug-select-profile" (builtins.readFile
      (pkgs.replaceVars ./dotfiles/local/bin/chrome-debug-select-profile.sh {
        jq = lib.getExe pkgs.jq;
        fzf = lib.getExe pkgs.fzf;
        google_chrome = lib.getExe pkgs.google-chrome;
        wl_copy = "${pkgs.wl-clipboard}/bin/wl-copy";
      })))

    (pkgs.writeShellScriptBin "ndev" ''
      exec nix develop "$HOME/nixos-config" --command "$SHELL"
    '')

    (pkgs.writeShellScriptBin "new-project"
      (builtins.readFile ./dotfiles/local/bin/new-project.sh))

    (pkgs.writeShellScriptBin "save-url-to-doc" (builtins.replaceStrings [
      "@readability@"
      "@git@"
      "@wl_paste@"
      "@sed@"
      "@mkdir@"
      "@mv@"
    ] [
      (lib.getExe pkgs.go-readability)
      (lib.getExe pkgs.git)
      (lib.getExe' pkgs.wl-clipboard "wl-paste")
      (lib.getExe' pkgs.gnused "sed")
      (lib.getExe' pkgs.coreutils "mkdir")
      (lib.getExe' pkgs.coreutils "mv")
    ] (builtins.readFile ./dotfiles/local/bin/save-url-to-doc.sh)))

    (pkgs.writeShellScriptBin "caffeine-toggle"
      (builtins.readFile ./dotfiles/local/bin/caffeine-toggle.sh))

    (pkgs.writeShellScriptBin "toggle-internal-keyboard"
      (builtins.readFile ./dotfiles/local/bin/toggle-internal-keyboard.sh))

    (pkgs.writeShellScriptBin "wifi-best-bssid" (builtins.readFile
      (pkgs.replaceVars ./dotfiles/local/bin/wifi-best-bssid.sh {
        nmcli = lib.getExe' pkgs.networkmanager "nmcli";
      })))

    (pkgs.writeShellScriptBin "caffeine-status"
      (builtins.readFile ./dotfiles/local/bin/caffeine-status.sh))

    (pkgs.writeShellScriptBin "screenrec-toggle" (builtins.readFile
      (pkgs.replaceVars ./dotfiles/local/bin/screenrec-toggle.sh {
        notify_send = lib.getExe' pkgs.libnotify "notify-send";
        slurp = lib.getExe pkgs.slurp;
        wl_screenrec = lib.getExe pkgs.wl-screenrec;
        gdbus = lib.getExe' pkgs.glib "gdbus";
      })))

    (pkgs.writeShellScriptBin "screenrec-status"
      (builtins.readFile ./dotfiles/local/bin/screenrec-status.sh))

    (pkgs.writeShellScriptBin "satty-clipboard" (builtins.readFile
      (pkgs.replaceVars ./dotfiles/local/bin/satty-clipboard.sh {
        jq = lib.getExe pkgs.jq;
        satty = lib.getExe pkgs.satty;
        notify_send = lib.getExe' pkgs.libnotify "notify-send";
      })))

    (pkgs.writeShellScriptBin "ralph"
      (builtins.readFile ./dotfiles/local/bin/ralph.sh))

    (pkgs.writeShellScriptBin "git-delete-merged"
      (builtins.replaceStrings [ "@git@" "@git_wt@" ] [
        (lib.getExe pkgs.git)
        (lib.getExe pkgs.git-wt)
      ] (builtins.readFile ./dotfiles/local/bin/git-delete-merged.sh)))

    (pkgs.writeShellScriptBin "tf-pr"
      (builtins.replaceStrings [ "@gh@" "@git@" "@jq@" ] [
        (lib.getExe pkgs.gh)
        (lib.getExe pkgs.git)
        (lib.getExe pkgs.jq)
      ] (builtins.readFile ./dotfiles/local/bin/tf-pr.sh)))

    pkgs.claude-desktop
  ] ++ ntnWorkspaceBins ++ lib.optional hasHimmelblau
    (pkgs.writeShellScriptBin "himmelblau-status" (builtins.readFile
      (pkgs.replaceVars ./dotfiles/local/bin/himmelblau-status.sh {
        himmelblaud = lib.getExe' osConfig.services.himmelblau.daemonPackage "himmelblaud";
        aad_tool = lib.getExe' inputs.himmelblau.packages.${pkgs.stdenv.hostPlatform.system}.aad-tool "aad-tool";
        sso_helper = lib.getExe' himmelblauSsoPackage "linux-entra-sso";
      })));

  home.sessionPath = [
    "$HOME/go/bin"
    "$HOME/.local/bin"
  ];

  home.sessionVariables = {
    SSH_AUTH_SOCK = "$XDG_RUNTIME_DIR/ssh-agent.socket";
    GITHUB_USER = "ka2n";
    EDITOR = "nvim";

    # GTK_IM_MODULE is intentionally NOT set: with fcitx5 waylandFrontend=true,
    # GTK4 + Wayland uses text-input-v3 directly. Forcing GTK_IM_MODULE=fcitx
    # routes through the GTK IM module path instead, which breaks key events
    # for Ghostty and other GTK4 apps. See ghostty-org/ghostty#3628.

    # Nix CA bundle for Node/workerd (Miniflare) TLS
    NODE_EXTRA_CA_CERTS = "/etc/ssl/certs/ca-bundle.crt";
    SSL_CERT_FILE = "/etc/ssl/certs/ca-bundle.crt";
    NODE_OPTIONS = "--use-openssl-ca";
  };

  xdg.configFile."git/config".source = pkgs.replaceVars ./dotfiles/git/config {
    op_ssh_sign = lib.getExe'
      (osConfig.programs._1password-gui.package or pkgs._1password-gui)
      "op-ssh-sign";
  };
  xdg.configFile."git/ignore".source = ./dotfiles/git/ignore;

  xdg.configFile."tmux/tmux.conf".source =
    pkgs.replaceVars ./dotfiles/tmux/tmux.conf {
      # fish is installed at system level so this path is independent of
      # Home Manager's useUserPackages setting.
      fish_path = "/run/current-system/sw/bin/fish";
    };

  # Desktop entries (rofi drun)
  xdg.desktopEntries.satty-clipboard = {
    name = "Satty (clipboard image)";
    comment =
      "Annotate a screenshot or captured image from clipboard history";
    exec = "satty-clipboard";
    terminal = false;
    categories = [ "Graphics" "Utility" ];
    settings.Keywords = "screenshot;annotate;annotation;capture;markup;image;";
  };

  # Config files
  xdg.configFile."inputactions/config.yaml".source =
    ./dotfiles/inputactions/config.yaml;
  xdg.configFile."clipse/config.json".source = ./dotfiles/clipse/config.json;
  xdg.configFile."darkman/config.yaml".source = ./dotfiles/darkman/config.yaml;
  xdg.configFile."bluetui/config.toml".source = ./dotfiles/bluetui/config.toml;
  xdg.configFile."tig/config".source = ./dotfiles/tig/config;
  xdg.configFile."atuin/config.toml".source = ./dotfiles/atuin/config.toml;
  xdg.configFile."gh/config.yml".source = ./dotfiles/gh/config.yml;
  xdg.configFile."n/config.json".source = ./dotfiles/n/config.json;
  xdg.configFile."mako/config".source = ./dotfiles/mako/config;
  xdg.configFile."wlogout/layout".source = ./dotfiles/wlogout/layout;
  xdg.configFile."x-open-url/config.json".source =
    pkgs.replaceVars ./dotfiles/x-open-url/config.json {
      zen_browser = lib.getExe zenBrowser;
      google_chrome = lib.getExe pkgs.google-chrome;
      rofi = lib.getExe pkgs.rofi;
    };

  # herdr plugins are execute-only for herdr, so a read-only store symlink
  # is fine; `herdr plugin link <dir>` is a one-time manual step per
  # machine (registry lives in herdr-owned plugins.json).
  xdg.configFile."herdr/plugins/pane-petname/herdr-plugin.toml".source =
    ./dotfiles/herdr/plugins/pane-petname/herdr-plugin.toml;
  xdg.configFile."herdr/plugins/pane-petname/rename-pane.sh" = {
    source = pkgs.replaceVars ./dotfiles/herdr/plugins/pane-petname/rename-pane.sh {
      jq = lib.getExe pkgs.jq;
      grep = "${pkgs.gnugrep}/bin/grep";
    };
    executable = true;
  };

  # herdr's config.toml is written by its Settings TUI, so it stays
  # unmanaged. The Nix-managed default sits alongside for diffing
  # (diff ~/.config/herdr/config{,.default}.toml) and seeds config.toml
  # on first activation only.
  xdg.configFile."herdr/config.default.toml".source =
    ./dotfiles/herdr/config.default.toml;
  home.activation.herdrConfigSeed = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    herdr_config="$HOME/.config/herdr/config.toml"
    if [ ! -e "$herdr_config" ]; then
      rm -f "$herdr_config" # clear a dangling symlink if present
      mkdir -p "$HOME/.config/herdr"
      cp ${./dotfiles/herdr/config.default.toml} "$herdr_config"
      chmod u+w "$herdr_config"
    elif ${pkgs.gnugrep}/bin/grep -qF 'default_shell = "/home/katsuma/.nix-profile/bin/fish"' "$herdr_config"; then
      # Migrate the old Home Manager profile path without touching any other
      # user-managed herdr settings.
      ${pkgs.gnused}/bin/sed -i \
        's#^default_shell = "/home/katsuma/\\.nix-profile/bin/fish"$#default_shell = "/run/current-system/sw/bin/fish"#' \
        "$herdr_config"
    fi
  '';

  systemd.user.services.rustxng = {
    Unit = {
      Description = "RustXNG local search engine";
      After = [ "network-online.target" ];
    };
    Service = {
      ExecStart = "${lib.getExe pkgs.rustxng} --bind 127.0.0.1 --port 8888";
      Environment = [ "RUSTXNG_IDLE_TIMEOUT=0" ];
      Restart = "on-failure";
      RestartSec = 5;
      NoNewPrivileges = true;
      PrivateTmp = true;
    };
    Install.WantedBy = [ "default.target" ];
  };

  # Restoring panes can launch agents that request keyring credentials. Start
  # after river imports its display environment so unlock prompts can open.
  # WantedBy does not stop the server when river exits; keep it independent
  # of foot.service so compositor restarts preserve panes.
  # The binary stays outside Nix to support live self-update handoff.
  systemd.user.services.herdr = {
    Unit = {
      Description = "herdr headless server";
      ConditionFileIsExecutable = "%h/.local/bin/herdr";
    };
    Service = {
      Type = "simple";
      ExecStart = "%h/.local/bin/herdr server";
      Restart = "no";
    };
    Install.WantedBy = [ "river-session.target" ];
  };

  # Re-join URLs that a TUI hard-wrapped when they land in the clipboard or
  # primary selection. The handler only rewrites when the joined result differs.
  systemd.user.services.url-unwrap-clipboard =
    mkUrlUnwrapService "Re-join wrapped URLs in the clipboard" [ "--type" "text" ] [ ];
  systemd.user.services.url-unwrap-primary =
    mkUrlUnwrapService "Re-join wrapped URLs in the primary selection" [ "--primary" "--type" "text" ] [ "--primary" ];

  # environment.d is read by the systemd user manager, so this reaches
  # herdr.service (started at boot, long before any shell) as well as every
  # login shell. environment.sessionVariables alone only lands in /etc/profile,
  # which no user unit sources -- hence NH_FLAKE was set under foot but not in
  # herdr panes. Value comes from the system option so the path stays in one
  # place.
  xdg.configFile."environment.d/20-nh.conf".text =
    "NH_FLAKE=${osConfig.programs.nh.flake}\n";
  xdg.configFile."environment.d/20-wayland-ozone.conf".text = ''
    NIXOS_OZONE_WL=1
    ELECTRON_OZONE_PLATFORM_HINT=wayland
  '';

  # Docker credential helpers configuration
  xdg.configFile."docker/config.json".text = builtins.toJSON {
    credsStore = "secretservice";
    credHelpers = {
      "asia-northeast1-docker.pkg.dev" = "gcloud";
      "asia.gcr.io" = "gcloud";
      "eu.gcr.io" = "gcloud";
      "gcr.io" = "gcloud";
      "marketplace.gcr.io" = "gcloud";
      "staging-k8s.gcr.io" = "gcloud";
      "us-central1-docker.pkg.dev" = "gcloud";
      "us-east1-docker.pkg.dev" = "gcloud";
      "us.gcr.io" = "gcloud";
    };
  };

  # direnv with nix-direnv integration (Home Manager recommended way)
  programs.direnv = {
    enable = true;
    nix-direnv.enable = true;
    config = { global.hide_env_diff = true; };
  };

  # Fish shell configuration and plugins (migrated from fisher)
  # Let home-manager generate config.fish with plugin loaders,
  # and add our custom config via conf.d
  programs.fish = {
    enable = true;
    plugins = [
      {
        name = "fish-bd";
        src = pkgs.fishPlugins.fish-bd.src;
      }
      {
        name = "bass";
        src = pkgs.fishPlugins.bass.src;
      }
      {
        name = "done";
        src = pkgs.fishPlugins.done.src;
      }
      {
        name = "z";
        src = pkgs.fishPlugins.z.src;
      }
      {
        name = "github-copilot-cli-fish";
        src = pkgs.fishPlugins.github-copilot-cli-fish.src;
      }
    ];
  };

  # Add custom config via conf.d (loaded after plugins)
  xdg.configFile."fish/conf.d/zzz-custom.fish".source =
    pkgs.replaceVars ./dotfiles/fish/conf.d-custom.fish {
      fzf = lib.getExe pkgs.fzf;
    };

  # GTK 2.0 - use .gtkrc-2.0.mine for customization (nwg-look compatible)
  home.file.".gtkrc-2.0.mine".source = ./dotfiles/gtkrc-2.0.mine;

  # Phase 1: Starship
  xdg.configFile."starship.toml".source = ./dotfiles/starship.toml;

  # Phase 3: fcitx5-cskk辞書設定 (XDG_DATA_HOME, key=value format)
  home.file.".local/share/fcitx5/cskk/dictionary_list".text =
    let inherit (pkgs) skkDictionaries;
    in ''
      type=file,file=$FCITX_CONFIG_DIR/cskk/user.dict,mode=readwrite,encoding=utf-8,complete=true
      type=file,file=${skkDictionaries.l}/share/skk/SKK-JISYO.L,mode=readonly,encoding=euc-jp,complete=false
      type=file,file=${skkDictionaries.emoji}/share/skk/SKK-JISYO.emoji,mode=readonly,encoding=utf-8,complete=true
      type=file,file=${skkDictionaries.zipcode}/share/skk/SKK-JISYO.zipcode,mode=readonly,encoding=euc-jp,complete=false
    '';

  # Multi-file configs
  xdg.configFile."rofi" = {
    source = ./dotfiles/rofi;
    recursive = true;
  };
  xdg.configFile."lf/lfrc".source = let
    lf-previewer = pkgs.replaceVarsWith {
      src = ./dotfiles/lf/previewer.sh;
      isExecutable = true;
      replacements = {
        stat = lib.getExe' pkgs.coreutils "stat";
        readlink = lib.getExe' pkgs.coreutils "readlink";
        sha256sum = lib.getExe' pkgs.coreutils "sha256sum";
        awk = lib.getExe' pkgs.gawk "awk";
        chafa = lib.getExe pkgs.chafa;
        file = lib.getExe pkgs.file;
        identify = lib.getExe' pkgs.imagemagick "identify";
        convert = lib.getExe' pkgs.imagemagick "convert";
        ffmpegthumbnailer = lib.getExe pkgs.ffmpegthumbnailer;
        fold = lib.getExe' pkgs.coreutils "fold";
      };
    };
    lf-previewer-sandboxed = pkgs.replaceVarsWith {
      src = ./dotfiles/lf/previewer-wrapper.sh;
      isExecutable = true;
      replacements = {
        bwrap = lib.getExe pkgs.bubblewrap;
        previewer_script = "${lf-previewer}";
      };
    };
  in pkgs.replaceVars ./dotfiles/lf/lfrc {
    previewer = "${lf-previewer-sandboxed}";
  };
  xdg.configFile."waybar/config.jsonc".source = ./dotfiles/waybar/config.jsonc;
  xdg.configFile."waybar/style.css".source = ./dotfiles/waybar/style.css;
  xdg.configFile."gtklock/config.ini".text = ''
    [main]
    time-format=%H:%M
  '';
  xdg.configFile."gtklock/style.css".text = let
    lockColor = if riverBackgroundColor != null then
      riverBackgroundColor
    else
      "#232136";
  in ''
    window { background-color: ${lockColor}; color: #ffffff; }
    #clock-label { font-size: 72px; font-family: monospace; }
    #date-label { font-size: 0; }
    #warning-label, #error-label, #input-label { color: #ffffff; }
  '';
  # hypridle - idle management (works with both Hyprland and River)
  services.hypridle = {
    enable = true;
    systemdTarget = "river-session.target";
    settings = let
      lockTimeout = if variant == "laptop" then 300 else 900;
      screenOffTimeout = if variant == "laptop" then 420 else 1800;
      suspendTimeout = if variant == "laptop" then 1800 else 48 * 60 * 60;
    in {
      general = {
        # Own scope: stopping hypridle.service must not kill gtklock, or the
        # compositor stays locked with no lock surface (black screen).
        lock_cmd =
          "${pkgs.procps}/bin/pidof gtklock || ${pkgs.systemd}/bin/systemd-run --user --scope ${pkgs.gtklock}/bin/gtklock -d";
        before_sleep_cmd = "loginctl lock-session";
        after_sleep_cmd = "${pkgs.wlopm}/bin/wlopm --on '*'";
      };
      # Invalid ScreenSaver UnInhibit calls can corrupt hypridle's inhibitor counter.
      listener = [
        {
          timeout = lockTimeout;
          on-timeout = "if ! ${pkgs.systemd}/bin/systemctl --user is-active --quiet caffeine.service; then loginctl lock-session; fi";
        }
        {
          timeout = screenOffTimeout;
          on-timeout = "if ! ${pkgs.systemd}/bin/systemctl --user is-active --quiet caffeine.service; then ${pkgs.wlopm}/bin/wlopm --off '*'; fi";
          on-resume = "${pkgs.wlopm}/bin/wlopm --on '*'";
        }
        {
          timeout = suspendTimeout;
          on-timeout = "if ! ${pkgs.systemd}/bin/systemctl --user is-active --quiet caffeine.service; then systemctl suspend; fi";
        }
      ];
    };
  };
  # hypridle stops (e.g. during a home-manager switch) can land while the
  # screen-off listener has already run `wlopm --off '*'`, in which case its
  # on-resume never fires and every output stays powered down. Always restore
  # the outputs when the unit goes away.
  systemd.user.services.hypridle.Service.ExecStopPost =
    "${pkgs.wlopm}/bin/wlopm --on '*'";

  xdg.configFile."alacritty" = {
    source = ./dotfiles/alacritty;
    recursive = true;
  };
  # foot.service (home-manager's foot --server unit) inherits a minimal PATH
  # that lacks the user profile, so `footclient <cmd>` fails to exec for
  # commands installed via home.packages (e.g. clipse). Pipe PATH through.
  systemd.user.services.foot.Service.PassEnvironment = "PATH";

  programs.foot = {
    enable = true;
    server.enable = true;
    settings = {
      main = {
        font = "Cica:size=12";
        pad = "3x3";
      };
      cursor = {
        style = "block";
        blink = "yes";
      };
      mouse.hide-when-typing = "yes";
      scrollback = {
        lines = 10000;
        multiplier = "3.0";
      };
      bell = {
        urgent = "no";
        notify = "no";
        command =
          "paplay /run/current-system/sw/share/sounds/freedesktop/stereo/bell.oga";
        command-focused = "yes";
      };
      url = {
        launch = "${lib.getExe x-open-url} \${url}";
        label-letters = "sadfjklewcmpgh";
        osc8-underline = "url-mode";
      };
      "regex:github-ref" = {
        regex = footGhRegex;
        launch = "${foot-open-github-ref} \${match}";
      };
      key-bindings = {
        # Disable foot's default Ctrl+Shift+u (unicode-input) so it doesn't
        # conflict with show-urls-launch below; foot refuses to start on conflict.
        unicode-input = "none";
        show-urls-launch = "Control+Shift+u";
        show-urls-copy = "Control+Shift+y";
        regex-launch = "[github-ref] Control+Shift+o";
      };
      colors-dark = {
        alpha = "0.98";
        foreground = "d8dee9";
        background = "2e3440";
        selection-foreground = "d8dee9";
        selection-background = "4c566a";
        regular0 = "3b4252";
        regular1 = "bf616a";
        regular2 = "a3be8c";
        regular3 = "ebcb8b";
        regular4 = "81a1c1";
        regular5 = "b48ead";
        regular6 = "88c0d0";
        regular7 = "e5e9f0";
        bright0 = "4c566a";
        bright1 = "bf616a";
        bright2 = "a3be8c";
        bright3 = "ebcb8b";
        bright4 = "81a1c1";
        bright5 = "b48ead";
        bright6 = "8fbcbb";
        bright7 = "eceff4";
      };
    };
  };
  xdg.configFile."xdg-terminals.list".text = ''
    Alacritty.desktop
  '';
  home.file.".local/share/applications/Alacritty.desktop".text = ''
    [Desktop Entry]
    Type=Application
    TryExec=alacritty
    Exec=alacritty
    Icon=Alacritty
    Terminal=false
    Categories=System;TerminalEmulator;
    Name=Alacritty
    GenericName=Terminal
    Comment=A fast, cross-platform, OpenGL terminal emulator
    StartupNotify=true
    StartupWMClass=Alacritty
    X-TerminalArgExec=-e
    X-TerminalArgAppId=--class
    X-TerminalArgTitle=-T
    X-TerminalArgDir=--working-directory
    X-TerminalArgHold=--hold
  '';
  xdg.configFile."nvim" = {
    source = ./dotfiles/nvim;
    recursive = true;
  };

  # xdg-desktop-portal configuration
  # Note: User-level config completely overrides system-level (NixOS) config
  # So we must include all settings here, not just darkman
  # extraPortals also required - sets NIX_XDG_DESKTOP_PORTAL_DIR to user profile
  xdg.portal = {
    enable = true;
    xdgOpenUsePortal = true;
    extraPortals = [
      pkgs.xdg-desktop-portal-gtk
      pkgs.xdg-desktop-portal-wlr
      pkgs.darkman
      pkgs.gnome-keyring
    ];
    config = {
      common = {
        default = [ "wlr" "gtk" ];
        "org.freedesktop.impl.portal.Settings" = [ "darkman" ];
      };
      river = {
        default = [ "wlr" "gtk" ];
        "org.freedesktop.impl.portal.Secret" = [ "gnome-keyring" ];
        "org.freedesktop.impl.portal.Settings" = [ "darkman" ];
      };
    };
  };

  # xdg-open URL handler
  xdg.mimeApps = {
    enable = true;
    defaultApplications = {
      # x-open-url for HTTP/HTTPS
      "x-scheme-handler/http" = "x-open-url.desktop";
      "x-scheme-handler/https" = "x-open-url.desktop";

      # Migrated from existing mimeapps.list (NixOS-managed only)
      "x-scheme-handler/figma" = "figma-linux.desktop";
      "inode/directory" = "thunar.desktop";
      "inode/mount-point" = "thunar.desktop";
      "image/png" = "feh.desktop";
      "text/html" = "zen.desktop";
      "x-scheme-handler/chrome" = "zen.desktop";
      "application/x-extension-htm" = "zen.desktop";
      "application/x-extension-html" = "zen.desktop";
      "application/x-extension-shtml" = "zen.desktop";
      "application/xhtml+xml" = "zen.desktop";
      "application/x-extension-xhtml" = "zen.desktop";
      "application/x-extension-xht" = "zen.desktop";
      "text/plain" = "nvim.desktop";
      "x-scheme-handler/about" = "google-chrome.desktop";
      "x-scheme-handler/unknown" = "google-chrome.desktop";
      "x-scheme-handler/obsidian" = "md.obsidian.Obsidian.desktop";
    };
  };

  # Desktop files
  xdg.desktopEntries.screenrec-toggle = {
    name = "Toggle Screen Recording";
    comment = "Start or stop screen recording with wl-screenrec";
    exec = "screenrec-toggle";
    terminal = false;
    categories = [ "AudioVideo" "Utility" ];
  };

  # Override figma-linux desktop file to declare the figma:// URI scheme
  # (upstream package omits MimeType, so xdg-desktop-portal cannot resolve callbacks)
  xdg.desktopEntries.figma-linux = {
    name = "Figma Linux";
    comment = "Unofficial Figma desktop application for Linux";
    exec = "figma-linux %U";
    icon = "figma-linux";
    mimeType = [ "x-scheme-handler/figma" ];
    terminal = false;
  };

  xdg.desktopEntries.x-open-url = {
    name = "Web Browser Chooser";
    comment = "Browse the web";
    exec = "${lib.getExe x-open-url} %u";
    mimeType = [ "x-scheme-handler/http" "x-scheme-handler/https" ];
    categories = [ "Network" "WebBrowser" ];
    terminal = false;
    startupNotify = false;
  };

  # Override Zen Browser desktop file with full path (for xdg-desktop-portal)
  xdg.desktopEntries.zen = {
    name = "Zen Browser";
    genericName = "Web Browser";
    exec = "${lib.getExe zenBrowser} --name zen %U";
    icon = "zen";
    mimeType = [
      "text/html"
      "text/xml"
      "application/xhtml+xml"
      "application/vnd.mozilla.xul+xml"
      "x-scheme-handler/http"
      "x-scheme-handler/https"
    ];
    categories = [ "Network" "WebBrowser" ];
    terminal = false;
    startupNotify = true;
    settings.StartupWMClass = "zen";
    actions = {
      new-private-window = {
        name = "New Private Window";
        exec = "${lib.getExe zenBrowser} --private-window %U";
      };
      new-window = {
        name = "New Window";
        exec = "${lib.getExe zenBrowser} --new-window %U";
      };
      profile-manager-window = {
        name = "Profile Manager";
        exec = "${lib.getExe zenBrowser} --ProfileManager";
      };
    };
  };

  # Disable tray applets autostart (using TUI wrappers via waybar instead)
  xdg.configFile."autostart/nm-applet.desktop".text = ''
    [Desktop Entry]
    Hidden=true
  '';
  xdg.configFile."autostart/blueman.desktop".text = ''
    [Desktop Entry]
    Hidden=true
  '';
  xdg.configFile."autostart/1password.desktop".text = ''
    [Desktop Entry]
    Name=1Password
    Exec=1password --silent
    Terminal=false
    Type=Application
  '';

  # Darkman hooks
  home.file.".local/share/dark-mode.d/notify.sh" = {
    source = pkgs.replaceVars ./dotfiles/local/share/dark-mode.d/notify.sh {
      notify_send = lib.getExe pkgs.libnotify;
    };
    executable = true;
  };
  home.file.".local/share/dark-mode.d/theme.sh" = {
    source = pkgs.replaceVars ./dotfiles/local/share/dark-mode.d/theme.sh {
      dconf = lib.getExe' pkgs.dconf "dconf";
    };
    executable = true;
  };
  home.file.".local/share/light-mode.d/notify.sh" = {
    source = pkgs.replaceVars ./dotfiles/local/share/light-mode.d/notify.sh {
      notify_send = lib.getExe pkgs.libnotify;
    };
    executable = true;
  };
  home.file.".local/share/light-mode.d/theme.sh" = {
    source = pkgs.replaceVars ./dotfiles/local/share/light-mode.d/theme.sh {
      dconf = lib.getExe' pkgs.dconf "dconf";
    };
    executable = true;
  };

  home.file.".bashrc".source = ./dotfiles/bashrc;
  home.file.".env.1password".source = ./dotfiles/env.1password;
  home.file.".tridactylrc".source = ./dotfiles/tridactylrc;
  home.file.".terraformrc".source = ./dotfiles/terraformrc;
  home.file.".yarnrc".source = ./dotfiles/yarnrc;
  home.file.".claude" = {
    source = ./dotfiles/claude;
    recursive = true;
  };

  # Codex needs an absolute RTK.md path (`rtk init --codex`); pi uses an rtk extension instead.
  home.file.".claude/CLAUDE.md".text = concatInstructionFragments [
    "principal"
    "tools"
    "documents"
    "conventions"
    "wiki"
    "claude-agent-launch"
    "development"
    "code-style"
    "review"
    "git"
    "github"
  ] + "@RTK.md\n";
  home.file.".codex/AGENTS.md".text = concatInstructionFragments [
    "principal"
    "tools"
    "documents"
    "conventions"
    "wiki"
    "development"
    "code-style"
    "review"
    "git"
    "github"
  ] + "@${config.home.homeDirectory}/.codex/RTK.md\n";
  home.file.".pi/agent/AGENTS.md".text = concatInstructionFragments [
    "principal"
    "tools"
    "documents"
    "conventions"
    "wiki"
    "development"
    "code-style"
    "git"
    "github"
  ];

  # Codex custom subagent role. config.toml is written by Codex itself, so the
  # role registration is appended once instead of managing the whole file.
  home.file.".codex/agents/tech-researcher.toml".source =
    ./dotfiles/codex/agents/tech-researcher.toml;
  home.activation.codexAgentRoles = lib.hm.dag.entryAfter [ "writeBoundary" ] (
    let grep = "${pkgs.gnugrep}/bin/grep";
    in ''
      codex_config="$HOME/.codex/config.toml"
      mkdir -p "$HOME/.codex"
      if [ ! -e "$codex_config" ] || ! ${grep} -qxF '[agents.tech-researcher]' "$codex_config"; then
        cat >> "$codex_config" <<'EOF'

      [agents.tech-researcher]
      description = "Find, fetch and organize external documentation and reference repos into external-docs/ (version-aware)."
      config_file = "${config.home.homeDirectory}/.codex/agents/tech-researcher.toml"
      EOF
      fi
    '');

  home.file.".pi/agent/keybindings.json".source = ./dotfiles/pi/keybindings.json;

  # jai (Jail for AI) config files
  home.file.".jai/default.conf".source = ./dotfiles/jai/default.conf;

  # Agents Skills (copy as real files, not symlinks)
  home.activation.agentsSkills = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    skills_dir="$HOME/.agents/skills"
    mkdir -p "$skills_dir"
    rm -rf "$skills_dir/rustxng-search" "$skills_dir/quint-counterexample-test" "$skills_dir/miru" "$skills_dir/ci-auto-fix" "$skills_dir/screenshot-open" "$skills_dir/opsx-run"

    # Managed skills: remove and re-copy each individually to preserve unmanaged skills
    managed_skills="save-url-to-doc code-reviewer simplify frontend-design commit commit-push commit-push-pr pr-comments organize-commits rebase-main take-screenshot session-review-report refine-test web-search formal-verification agent-browser gh-stack stop-ai-slop-jp figure-docs"
    for s in $managed_skills; do
      rm -rf "$skills_dir/$s"
    done

    # Shared skills (agents/skills) — deployed to both Codex and Claude
    cp -rL ${
      ./dotfiles/agents/skills/formal-verification
    } "$skills_dir/formal-verification"
    cp -rL ${./dotfiles/agents/skills/web-search} "$skills_dir/web-search"
    cp -rL ${
      ./dotfiles/agents/skills/save-url-to-doc
    } "$skills_dir/save-url-to-doc"
    cp -rL ${./dotfiles/agents/skills/commit} "$skills_dir/commit"
    cp -rL ${./dotfiles/agents/skills/commit-push} "$skills_dir/commit-push"
    cp -rL ${./dotfiles/agents/skills/rebase-main} "$skills_dir/rebase-main"
    cp -rL ${./dotfiles/agents/skills/pr-comments} "$skills_dir/pr-comments"
    cp -rL ${
      ./dotfiles/agents/skills/commit-push-pr
    } "$skills_dir/commit-push-pr"
    cp -rL ${
      ./dotfiles/agents/skills/organize-commits
    } "$skills_dir/organize-commits"
    cp -rL ${
      ./dotfiles/agents/skills/take-screenshot
    } "$skills_dir/take-screenshot"
    cp -rL ${
      ./dotfiles/agents/skills/session-review-report
    } "$skills_dir/session-review-report"
    cp -rL ${./dotfiles/agents/skills/simplify} "$skills_dir/simplify"
    cp -rL ${./dotfiles/agents/skills/refine-test} "$skills_dir/refine-test"

    # Upstream skills pinned as flake inputs (update: nix flake update <name>-src)
    cp -rL ${inputs.agent-browser-src}/skills/agent-browser "$skills_dir/agent-browser"
    cp -rL ${inputs.gh-stack-src}/skills/gh-stack "$skills_dir/gh-stack"
    cp -rL ${inputs.stop-ai-slop-jp-src} "$skills_dir/stop-ai-slop-jp"
    cp -rL ${
      inputs.agent-plugins-src
    }/plugins/figure-docs/skills/figure-docs "$skills_dir/figure-docs"

    # Codex-only skills (Claude already has official equivalents)
    cp -rL ${
      ./dotfiles/codex/skills/code-reviewer
    } "$skills_dir/code-reviewer"
    cp -rL ${
      ./dotfiles/codex/skills/frontend-design
    } "$skills_dir/frontend-design"

    chmod -R u+w "$skills_dir"

    # Claude Code: symlink ~/.claude/skills/<name> -> ~/.agents/skills/<name>
    claude_skills_dir="$HOME/.claude/skills"
    mkdir -p "$claude_skills_dir"
    rm -rf "$claude_skills_dir/rustxng-search" "$claude_skills_dir/quint-counterexample-test" "$claude_skills_dir/miru" "$claude_skills_dir/screenshot-open" "$claude_skills_dir/ci-auto-fix" "$claude_skills_dir/opsx-run"
    claude_managed_skills="save-url-to-doc commit commit-push commit-push-pr rebase-main organize-commits pr-comments take-screenshot session-review-report simplify refine-test web-search formal-verification agent-browser gh-stack stop-ai-slop-jp figure-docs"
    for s in $claude_managed_skills; do
      rm -rf "$claude_skills_dir/$s"
      ln -s "$skills_dir/$s" "$claude_skills_dir/$s"
    done
  '';

  # Phase 0: Claude settings.local.json (inline management with stop hook)
  home.file.".claude/settings.local.json".text = builtins.toJSON {
    autoUpdaterStatus = "disabled";
    outputStyle = "default";
    env = { "ENABLE_TOOL_SEARCH" = "true"; };
    hooks = {
      Stop = [{
        matcher = "";
        hooks = [
          {
            type = "command";
            command =
              "paplay /run/current-system/sw/share/sounds/freedesktop/stereo/bell.oga";
          }
          {
            type = "command";
            command = lib.getExe claude-notify-complete;
          }
        ];
      }];
      Notification = [{
        matcher = "";
        hooks = [{
          type = "command";
          command = lib.getExe claude-notify-waiting;
        }];
      }];
      # Always create/remove worktrees via git-wt (wt.basedir layout,
      # direnv on create, docker-compose gc on remove).
      WorktreeCreate = [{
        hooks = [{
          type = "command";
          command = lib.getExe claude-worktree-hook;
        }];
      }];
      WorktreeRemove = [{
        hooks = [{
          type = "command";
          command = lib.getExe claude-worktree-hook;
        }];
      }];
    };
  };

  # Phase 1: vim templates
  home.file.".templates" = {
    source = ./dotfiles/templates;
    recursive = true;
  };

  # GTK 3.0/4.0 - Ensure Emacs keybindings persist with nwg-look
  home.activation.gtkKeyTheme = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    # GTK 3.0
    mkdir -p ~/.config/gtk-3.0
    if [ -f ~/.config/gtk-3.0/settings.ini ]; then
      if ! grep -q "gtk-key-theme-name" ~/.config/gtk-3.0/settings.ini; then
        echo "gtk-key-theme-name=Emacs" >> ~/.config/gtk-3.0/settings.ini
      fi
    else
      echo "[Settings]" > ~/.config/gtk-3.0/settings.ini
      echo "gtk-key-theme-name=Emacs" >> ~/.config/gtk-3.0/settings.ini
    fi

    # GTK 4.0
    mkdir -p ~/.config/gtk-4.0
    if [ -f ~/.config/gtk-4.0/settings.ini ]; then
      if ! grep -q "gtk-key-theme-name" ~/.config/gtk-4.0/settings.ini; then
        echo "gtk-key-theme-name=Emacs" >> ~/.config/gtk-4.0/settings.ini
      fi
    else
      echo "[Settings]" > ~/.config/gtk-4.0/settings.ini
      echo "gtk-key-theme-name=Emacs" >> ~/.config/gtk-4.0/settings.ini
    fi
  '';

  programs.nix-index-database.comma.enable = true;

  # Systemd user services
  # Tailscale systray (official command, not third-party package)
  # https://tailscale.com/kb/1597/linux-systray
  systemd.user.services.tailscale-systray = {
    Unit = {
      Description = "Tailscale System Tray";
      Documentation = [ "https://tailscale.com/kb/1597/linux-systray" ];
      Requires = [ "dbus.service" ];
      After = [ "dbus.service" "graphical-session.target" ];
      PartOf = [ "graphical-session.target" ];
    };
    Service = {
      Type = "simple";
      ExecStart = "${pkgs.tailscale}/bin/tailscale systray";
      Restart = "on-failure";
    };
    Install = { WantedBy = [ "graphical-session.target" ]; };
  };

  systemd.user.services.xremap = let
    devices = [
      "HHKB-Hybrid_1 Keyboard"
      "PFU Limited HHKB-Hybrid"
      "Logitech ERGO M575"
      "Keyboardio Atreus"
      "Kensington SlimBlade Pro(2.4GHz Receiver) Kensington SlimBlade Pro Trackball(2.4GHz Receiver)"
    ];
    deviceArgs = map (d: "--device '${d}'") devices;
  in {
    Unit = {
      Description = "xremap keyboard remapper";
      PartOf = [ "graphical-session.target" ];
      After = [ "graphical-session.target" ];
    };
    Service = {
      KillMode = "process";
      ExecStart = lib.concatStringsSep " "
        ([ (lib.getExe pkgs.xremap) "--watch=config,device" ] ++ deviceArgs
          ++ [ (toString ./dotfiles/xremap/config.yml) ]);
      Restart = "on-failure";
      RestartSec = "5s";
      StandardOutput = "null";
      StandardError = "journal";
    };
    Install = { WantedBy = [ "graphical-session.target" ]; };
  };

  # InputActions client (for River - window info provider)
  # Note: inputactionsd runs as system service (requires root)
  systemd.user.services.inputactions-client = {
    Unit = {
      Description = "InputActions Client (standalone)";
      PartOf = [ "river-session.target" ];
      After = [ "river-session.target" ];
    };
    Service = {
      ExecStart = "${pkgs.inputactions-standalone}/bin/inputactions-client";
      Restart = "on-failure";
      RestartSec = "5s";
    };
    Install = { WantedBy = [ "river-session.target" ]; };
  };

  # River window manager
  wayland.windowManager.river = {
    enable = true;
    package = null; # Use system package from programs.river.enable
    systemd.enable = true; # Auto-start river-session.target

    extraSessionVariables = {
      MOZ_ENABLE_WAYLAND = "1";
      XCURSOR_THEME = "Adwaita";
      XCURSOR_SIZE = "24";
    };
  };

  # River init script (managed separately for flexibility)
  # Use mkForce to override home-manager's river module generated init
  xdg.configFile."river/init" = lib.mkForce {
    source = let
      swaybgSpawn = if riverBackgroundColor != null then
        ''riverctl spawn "swaybg -c '${riverBackgroundColor}'"''
      else
        "# No background color configured (using default)";
      initContent = builtins.readFile ./dotfiles/river/init;
    in pkgs.writeShellScript "river-init"
    (builtins.replaceStrings [ "@swaybg_spawn@" ] [ swaybgSpawn ] initContent);
    executable = true;
  };

  # Kanshi - auto display configuration for River
  xdg.configFile."kanshi/config".source = if variant == "laptop" then
    pkgs.replaceVars ./dotfiles/kanshi/config-laptop {
      makoctl = "${pkgs.mako}/bin/makoctl";
    }
  else
    ./dotfiles/kanshi/config-${variant};

  programs.firefox = {
    enable = true;
    nativeMessagingHosts = [ pkgs.tridactyl-native ]
      ++ lib.optional hasHimmelblau himmelblauSsoPackage;
    package = zenBrowser;
    configPath = ".zen";

    profiles.default = {
      isDefault = true;
      settings = {
        # Zen Browser specific
        "zen.welcome-screen.seen" = true;
        "zen.urlbar.replace-newtab" = false;
        "zen.view.compact.enable-at-startup" = false;

        # Browser behavior
        "browser.ctrlTab.sortByRecentlyUsed" = true;
        "browser.startup.homepage" = "chrome://browser/content/blanktab.html";
        "browser.startup.page" = 1;
        "browser.ml.enable" = true;

        # Privacy & Security
        "dom.security.https_only_mode_ever_enabled" = true;

        # Localization
        "browser.translations.neverTranslateLanguages" = "ja";
      };
    };
  };
}
