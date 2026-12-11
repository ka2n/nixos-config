{ lib, stdenvNoCC, fetchurl, installShellFiles }:

stdenvNoCC.mkDerivation rec {
  pname = "mise";
  version = "2026.12.6";

  src = fetchurl {
    url =
      "https://github.com/jdx/mise/releases/download/v${version}/mise-v${version}-linux-x64-musl.tar.gz";
    hash = "sha256-Y/EbOXNBFh2jV4kN90Rgbq5HNPit+pJT/+/GwQZZBCQ=";
  };

  nativeBuildInputs = [ installShellFiles ];

  dontConfigure = true;
  dontBuild = true;

  installPhase = ''
    runHook preInstall

    install -Dm755 bin/mise $out/bin/mise
    installManPage man/man1/mise.1

    installShellCompletion --cmd mise \
      --bash <(HOME=$TMPDIR $out/bin/mise completion bash) \
      --zsh <(HOME=$TMPDIR $out/bin/mise completion zsh) \
      --fish <(HOME=$TMPDIR $out/bin/mise completion fish)

    # The store path is read-only, so self-update cannot work.
    mkdir -p $out/lib/mise
    touch $out/lib/mise/.disable-self-update

    runHook postInstall
  '';

  meta = {
    description = "Front-end to your dev env (prebuilt upstream binary)";
    homepage = "https://mise.jdx.dev";
    license = lib.licenses.mit;
    mainProgram = "mise";
    platforms = [ "x86_64-linux" ];
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
}
