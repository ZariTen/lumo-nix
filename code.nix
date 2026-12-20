{
  lib,
  stdenvNoCC,
  fetchurl,
  makeWrapper,
  xdg-utils,
}:

let
  releases = {
    x86_64-linux = {
      target = "x86_64-unknown-linux-musl";
      hash = "sha256-zQKIMeeNK5t5ifMQeP5DzZoQXCLAWJJmvM8a/MwCukU=";
    };
    aarch64-linux = {
      target = "aarch64-unknown-linux-musl";
      hash = "sha256-qhIrC3UYDmjznWJLRA6H8gCaSeZ8PAZKQS+lwCzB6sE=";
    };
  };
  release = releases.${stdenvNoCC.hostPlatform.system};
in
stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "lumo-code";
  version = "0.6.10";
  strictDeps = true;

  # Public source builds still require Proton's private Rust registry.
  src = fetchurl {
    url = "https://lumo.protondownload.com/code/${finalAttrs.version}/lumo-${release.target}.tar.gz";
    inherit (release) hash;
  };

  nativeBuildInputs = [ makeWrapper ];
  sourceRoot = ".";
  dontConfigure = true;
  dontBuild = true;
  dontStrip = true;
  dontPatchELF = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 lumo "$out/bin/lumo"
    wrapProgram "$out/bin/lumo" --suffix PATH : ${lib.makeBinPath [ xdg-utils ]}
    runHook postInstall
  '';

  meta = {
    description = "Proton Lumo's private terminal coding agent";
    homepage = "https://github.com/ProtonLumo/lumo-code";
    license = lib.licenses.gpl3Only;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
    platforms = builtins.attrNames releases;
    mainProgram = "lumo";
    # Keep the desktop's legacy `lumo` alias, but prefer the CLI if co-installed.
    priority = 4;
  };
})
