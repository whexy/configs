{ pkgs }:

let
  python = pkgs.python3.withPackages (
    ps: with ps; [
      certifi
      numpy
      openai
      rich
      sounddevice
      websockets
    ]
  );
in
pkgs.stdenvNoCC.mkDerivation {
  pname = "live-translate";
  version = "1.0.0";
  src = pkgs.lib.fileset.toSource {
    root = ./.;
    fileset = ./live_translate.py;
  };

  nativeBuildInputs = [ pkgs.makeWrapper ];
  installPhase = ''
    runHook preInstall
    install -Dm644 live_translate.py $out/lib/live-translate/live_translate.py
    makeWrapper ${python}/bin/python3 $out/bin/live-translate \
      --add-flags "$out/lib/live-translate/live_translate.py"
    runHook postInstall
  '';

  meta = {
    description = "Live speech translation into Simplified Chinese in the terminal, with OpenAI";
    mainProgram = "live-translate";
    platforms = pkgs.lib.platforms.unix;
  };
}
