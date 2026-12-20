{
  lib,
  buildNpmPackage,
  fetchFromGitHub,
}:

buildNpmPackage (finalAttrs: {
  pname = "nexus-cli";
  version = "0.12.10";

  src = fetchFromGitHub {
    owner = "fw-ai-external";
    repo = "nexus-cli";
    tag = "v${finalAttrs.version}";
    hash = "sha256-zNtDNSZpDnC8Pi3jfELfv734mw8kcj8nS0zm0PFnfqQ=";
  };

  sourceRoot = "${finalAttrs.src.name}/packages/setup-cli";

  postPatch = ''
    cp ${./package-lock.json} package-lock.json
  '';

  npmDepsHash = "sha256-um8zRg0wxWP0YEaNgx7Bie7HYclOn5BlwZCLv8Je4nw=";

  dontNpmBuild = true;
  npmFlags = [ "--ignore-scripts" ];

  meta = {
    description = "Nexus CLI for using Fireworks AI models in AI coding tools";
    homepage = "https://github.com/fw-ai-external/nexus-cli";
    license = lib.licenses.asl20;
    mainProgram = "nexus";
  };
})
