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
pkgs.writeShellApplication {
  name = "live-translate";
  text = ''exec ${python}/bin/python3 -I ${./live_translate.py} "$@"'';

  meta = {
    description = "Live speech translation into Simplified Chinese in the terminal, with OpenAI";
    mainProgram = "live-translate";
    platforms = pkgs.lib.platforms.unix;
  };
}
