{ lib, ... }:
{
  options.dotfiles.agents = {
    claude.managedSettings.enable = lib.mkEnableOption "the system-wide Claude Code policy (flake.lib.agentPolicy.claude)";

    sessionStartCommand = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      description = ''
        A command every agent harness runs when a session starts (NixOS only).
        What it prints is added to the session. It must be fast and print
        nothing when there is nothing to say; a failure is ignored.
      '';
    };

    machineNote = {
      enable = lib.mkEnableOption ''
        a note about this machine in every agent's global rules, written from
        its configuration (NixOS only)'';

      repositories = lib.mkOption {
        type = lib.types.str;
        default = "~/Developer";
        description = "Where agents clone repositories on this machine.";
      };

      extraLines = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = ''
          Further facts, one Markdown list item each. Every session pays for
          them, so add only what an agent gets wrong before it looks.
        '';
      };

      text = lib.mkOption {
        type = lib.types.lines;
        default = "";
        internal = true;
        description = "The whole note, which the home's agents append to their rules.";
      };
    };
  };
}
