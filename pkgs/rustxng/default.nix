{ lib, stdenvNoCC, fetchurl }:

stdenvNoCC.mkDerivation rec {
  pname = "rustxng";
  version = "0.32.0";

  asset = "rustxng-v${version}-x86_64-unknown-linux-musl";

  src = fetchurl {
    url = "https://gitlab.com/sahenjp/rustxng-mirror/-/releases/v${version}/downloads/${asset}";
    hash = "sha256-zwXVrMGCy3AsxEeteOZeEEAUwF+9wRoAxh2XXU+2MO8=";
  };

  dontUnpack = true;
  dontStrip = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 $src $out/bin/rustxng
    runHook postInstall
  '';

  meta = with lib; {
    description = "Self-hosted metasearch and grounding engine for AI agents";
    homepage = "https://gitlab.com/sahenjp/rustxng-mirror";
    license = licenses.agpl3Plus;
    platforms = [ "x86_64-linux" ];
    mainProgram = "rustxng";
    sourceProvenance = [ sourceTypes.binaryNativeCode ];
  };
}
