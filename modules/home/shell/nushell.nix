# Nushell base configuration
{
  config,
  lib,
  ...
}:
let
  cfg = config.dotfiles.shell;
in
{
  config = lib.mkIf cfg.nushell.enable {
    programs.nushell = {
      enable = true;
      loadSessionVariables = true;

      configFile.text = ''
        $env.config = {
          show_banner: false
          completions: { algorithm: "fuzzy" }
          history: { max_size: 10000 }
        }
      '';
    };
  };
}
