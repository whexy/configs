# Monitoring group: Prometheus exporters and the Beszel agent.
{ config, lib, ... }:
{
  options.dotfiles.monitoring = {
    nodeExporter.enable = lib.mkEnableOption "the Prometheus node exporter (port 9100)";
    beszel.enable = lib.mkEnableOption "the Beszel monitoring agent (port 45876)";
    checkMachine = {
      enable = lib.mkEnableOption ''
        `check-machine`, which tells whether this host is ready for agents. It
        runs every hour, and a new agent session hears of what
        is wrong until one has told the owner (NixOS only)'';

      extraChecks = lib.mkOption {
        default = { };
        description = ''
          Checks of other features, by a short name. The command runs as the
          user, changes nothing, and prints one JSON object: `status` (`ok`,
          `WARN`, `FAIL`, `unknown` or `skipped`), `detail`, and for WARN and
          FAIL also `effect` and `fix`.
        '';
        type = lib.types.attrsOf (
          lib.types.submodule {
            options = {
              title = lib.mkOption {
                type = lib.types.str;
                description = "What it checks, in a few words.";
              };
              command = lib.mkOption {
                type = lib.types.listOf lib.types.str;
                description = "The program, by absolute path, and its arguments.";
              };
            };
          }
        );
      };

      knownProblems = lib.mkOption {
        type = lib.types.str;
        default = "known-problems.md";
        readOnly = true;
        internal = true;
        description = "The list of known problems, below /etc.";
      };
    };
  };

  config = lib.mkIf config.dotfiles.monitoring.beszel.enable {
    age.secrets.beszel-token.file = ../../../secrets/beszel-token.age;
  };
}
