{
  pkgs,
  flake,
  ...
}:

let
  inherit (pkgs) lib;
  sources = lib.importJSON ./sources.json;
  platforms = {
    aarch64-darwin = "darwin-arm64";
    x86_64-linux = "linux-amd64";
  };
  urlTemplate = "https://github.com/doordash-oss/doordash-cli/releases/download/v{version}/dd-cli-v{version}-{platform}.tar.gz";
  binary = flake.lib.platformBinary {
    inherit
      pkgs
      sources
      urlTemplate
      platforms
      ;
  };
  inherit (binary) platform;
in
pkgs.stdenvNoCC.mkDerivation (finalAttrs: {
  pname = "doordash-cli";
  inherit (sources) version;

  inherit (binary) src;

  sourceRoot = "dd-cli-v${finalAttrs.version}-${platform}";

  installPhase = ''
    runHook preInstall
    install -Dm755 dd-cli-v${finalAttrs.version}-${platform} $out/bin/dd-cli
    runHook postInstall
  '';

  passthru.updater = flake.lib.updater {
    kind = "platform-binaries";
    versionSource = {
      type = "github";
      owner = "doordash-oss";
      repo = "doordash-cli";
    };
    inherit urlTemplate platforms;
  };

  meta = {
    description = "Terminal tool for ordering from DoorDash";
    homepage = "https://github.com/doordash-oss/doordash-cli";
    downloadPage = "https://github.com/doordash-oss/doordash-cli/releases";
    changelog = "https://github.com/doordash-oss/doordash-cli/releases/tag/v${finalAttrs.version}";
    license = lib.licenses.unfree;
    mainProgram = "dd-cli";
    platforms = binary.metaPlatforms;
    sourceProvenance = [ lib.sourceTypes.binaryNativeCode ];
  };
})
