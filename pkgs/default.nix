pkgs-unstable: llm-agents: final: prev:
let
  # llm-agents' agent-browser forces AGENT_BROWSER_EXECUTABLE_PATH to chromium via
  # `wrapProgram --set`, which breaks `--engine lightpanda`. Re-wrap the unwrapped
  # binary so the chromium path is only applied for non-lightpanda engines.
  # No rebuild: the original package is reused as-is.
  # Lightpanda must be selected via `--engine lightpanda` or AGENT_BROWSER_ENGINE on
  # every call; config-file `engine` is not seen here and chromium would win.
  upstreamAgentBrowser = llm-agents.agent-browser;
  chromiumPath = let
    m = builtins.match ".*--set AGENT_BROWSER_EXECUTABLE_PATH ([^[:space:]]+).*"
      upstreamAgentBrowser.postInstall;
  in if m == null then
    throw
    "agent-browser: cannot extract chromium path from llm-agents postInstall; upstream changed, update pkgs/default.nix"
  else
    builtins.appendContext (builtins.head m)
    (builtins.getContext upstreamAgentBrowser.postInstall);
  agentBrowserWrapper = final.writeShellScript "agent-browser" ''
    engine="''${AGENT_BROWSER_ENGINE:-chrome}"
    prev=
    for a in "$@"; do
      [ "$prev" = --engine ] && engine="$a"
      prev="$a"
    done
    if [ "$engine" != lightpanda ]; then
      export AGENT_BROWSER_EXECUTABLE_PATH="''${AGENT_BROWSER_EXECUTABLE_PATH:-${chromiumPath}}"
    fi
    exec -a agent-browser ${upstreamAgentBrowser}/bin/.agent-browser-wrapped "$@"
  '';
in {
  wlr-chooser = final.callPackage ./wlr-chooser { };

  xdg-desktop-portal-wlr = prev.xdg-desktop-portal-wlr.overrideAttrs (old: {
    patches = (old.patches or [ ]) ++ [ ./xdg-desktop-portal-wlr/window-restore.patch ];
  });

  # Upstream's static musl binary: no Rust build, and nixpkgs-unstable lags behind releases.
  mise = final.callPackage ./mise { };

  gh = pkgs-unstable.gh;

  # claude-code: add gh to PATH, set env vars (single wrapProgram, no double-wrapping)
  claude-code = llm-agents.claude-code.overrideAttrs (oldAttrs: {
    postFixup = builtins.replaceStrings [ "--argv0 claude" ] [
      "--prefix PATH : ${final.gh}/bin --set CLAUDE_CODE_NO_FLICKER 1 --argv0 claude"
    ] oldAttrs.postFixup;
  });

  agent-browser = final.symlinkJoin {
    inherit (upstreamAgentBrowser) pname version meta;
    paths = [ upstreamAgentBrowser ];
    postBuild = ''
      test -x ${upstreamAgentBrowser}/bin/.agent-browser-wrapped
      rm $out/bin/agent-browser
      ln -s ${agentBrowserWrapper} $out/bin/agent-browser
    '';
  };

  lightpanda = final.callPackage ./lightpanda { };
  osewa = final.callPackage ./osewa { };
  rustxng = final.callPackage ./rustxng { };

  libcskk = final.callPackage ./libcskk { };
  fcitx5-cskk = final.callPackage ./fcitx5-cskk {
    inherit (final) libcskk fcitx5;
    inherit (final.qt6) qtbase wrapQtAppsHook;
    inherit (final.kdePackages) fcitx5-qt;
    extra-cmake-modules = final.kdePackages.extra-cmake-modules;
  };
  # octorus: override nixpkgs-unstable version (0.3.5 -> 0.5.4)
  octorus = final.rustPlatform.buildRustPackage {
    pname = "octorus";
    version = "0.5.4";
    src = final.fetchFromGitHub {
      owner = "ushironoko";
      repo = "octorus";
      tag = "v0.5.4";
      hash = "sha256-dsuDn9gNcoI8tKimlxiRdqLGwdQQHZxannc1+zRdtcA=";
    };
    cargoHash = "sha256-K/S4twm7V7cNA6Au30M83E+81dlJsr9l0xfE43fzwDk=";
    nativeBuildInputs = [ final.installShellFiles final.git ];
    preCheck = ''
      export HOME=$(mktemp -d)
      git config --global init.defaultBranch main
      git config --global user.email "test@test.com"
      git config --global user.name "Test"
    '';
    meta = {
      description = "TUI PR review tool for GitHub";
      homepage = "https://github.com/ushironoko/octorus";
      license = final.lib.licenses.mit;
      mainProgram = "octorus";
    };
  };

  keeper-desktop = final.callPackage ./keeper-desktop { };
  display-switch = final.callPackage ./display-switch { };
  git-wt = final.callPackage ./git-wt { go = final.go-bin.versions."1.25.13"; };
  go-readability = final.callPackage ./go-readability { };
  n = final.callPackage ./n { };
  ntn = final.callPackage ./ntn { };
  mo = final.callPackage ./mo { };
  inputactions-standalone = final.callPackage ./inputactions-standalone {
    extra-cmake-modules = final.kdePackages.extra-cmake-modules;
  };
  inputactions-ctl = final.callPackage ./inputactions-ctl { };
  jai = final.callPackage ./jai { };
  nexus-cli = final.callPackage ./nexus-cli { };
}
