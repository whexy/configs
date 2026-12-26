# The session-start command for the harnesses that take hooks from the system,
# which need no approval there, unlike those in the user's own files. The
# others get it in the home (modules/home/agents).
{ config, lib, ... }:
let
  command = config.dotfiles.agents.sessionStartCommand;
  hooks = builtins.toJSON {
    hooks.SessionStart = [
      {
        matcher = "startup|clear";
        hooks = [
          {
            type = "command";
            inherit command;
            timeout = 5;
          }
        ];
      }
    ];
  };
in
{
  config = lib.mkIf (command != null) {
    environment.etc = {
      "claude-code/managed-settings.d/60-session-start.json".text = hooks;
      "codex/hooks.json".text = hooks;
    };
  };
}
