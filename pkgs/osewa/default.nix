{
  lib,
  stdenvNoCC,
  fetchurl,
}:

let
  version = "0.1.8";
  sources = {
    x86_64-linux = {
      asset = "osewa-linux-amd64.gz";
      hash = "sha256-ItwUIDrTOrifU9w3waqsQwa2pbQLh7uEkZhxCiR4KrA=";
    };
    aarch64-linux = {
      asset = "osewa-linux-arm64.gz";
      hash = "sha256-rvn91h/joGdn9dH0L7QNhXE46361eFZt6ASJt52XVxk=";
    };
  };
  source =
    sources.${stdenvNoCC.hostPlatform.system}
      or (throw "osewa: unsupported system ${stdenvNoCC.hostPlatform.system}");
in
stdenvNoCC.mkDerivation {
  pname = "osewa";
  inherit version;

  # Prebuilt: libghostty-vt needs a Zig build.
  src = fetchurl {
    url = "https://github.com/rjyo/osewa/releases/download/v${version}/${source.asset}";
    inherit (source) hash;
  };

  dontUnpack = true;

  installPhase = ''
    runHook preInstall
    mkdir -p $out/bin
    gunzip -c $src > $out/bin/osewa
    chmod 755 $out/bin/osewa
    runHook postInstall
  '';

  meta = with lib; {
    description = "Persistent remote terminals over QUIC and TLS WebSocket, built on libghostty-vt";
    homepage = "https://github.com/rjyo/osewa";
    license = licenses.asl20;
    platforms = [
      "x86_64-linux"
      "aarch64-linux"
    ];
    mainProgram = "osewa";
    sourceProvenance = [ sourceTypes.binaryNativeCode ];
  };
}
