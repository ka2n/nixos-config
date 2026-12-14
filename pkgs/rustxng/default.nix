{ lib, rustPlatform, fetchFromGitHub }:

rustPlatform.buildRustPackage {
  pname = "rustxng";
  version = "0.40.1-unstable-2026-12-13";

  src = fetchFromGitHub {
    owner = "sahenjp";
    repo = "RustXNG";
    rev = "ebf1ed6e7e29730568210976c69d3fcc1c81e551";
    hash = "sha256-BvFbX1RphAahaA6DlGpvak6bDxnB+YAjw/PkeiLUySg=";
  };

  cargoHash = "sha256-PiWXJ9XcFqoE/OfGmt2an1hJmqFmP6IYP7aRki39gsQ=";
  cargoBuildFlags = [ "--bin" "rustxng" ];
  cargoTestFlags = [ "--lib" "results::" ];

  env.CARGO_PROFILE_RELEASE_LTO = "off";
  env.CARGO_PROFILE_RELEASE_CODEGEN_UNITS = "16";

  meta = with lib; {
    description = "Self-hosted metasearch and grounding engine for AI agents";
    homepage = "https://github.com/sahenjp/RustXNG";
    license = licenses.agpl3Plus;
    platforms = [ "x86_64-linux" ];
    mainProgram = "rustxng";
  };
}
