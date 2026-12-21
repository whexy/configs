{
  config,
  lib,
  pkgs,
  perSystem,
  flake,
  ...
}:
let
  wrapped = pkgs.writeShellScriptBin "live-translate" ''
    set -euo pipefail
    ${flake.lib.secretEnv.export {
      name = "live-translate";
      variable = "OPENAI_API_KEY";
      path = config.age.secrets.openai-api-key.path;
      required = true;
    }}
    exec ${lib.getExe perSystem.self.live-translate} "$@"
  '';
in
{
  config = lib.mkIf config.dotfiles.desktop.liveTranslate.enable {
    home.packages = [ wrapped ];
    age.secrets.openai-api-key.file = ../../../secrets/openai-api-key.age;
  };
}
