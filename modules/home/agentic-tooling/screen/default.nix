# A private screen for each agent session (packages/agent-screen): the service,
# its limits, and what ties a session's shell commands to its screen.
{
  config,
  lib,
  pkgs,
  perSystem,
  ...
}:
let
  cfg = config.dotfiles.agenticTooling.screen;
  inherit (perSystem.self) agent-screen;
  hook = "${agent-screen}/share/agent-screen/shell-hook.sh";

  # Every launch makes its own key, so an agent that another agent started gets
  # its own screen, not the one it inherited.
  prelude = key: ''
    if [ -n "''${AGENT_SCREEN_SEEN-}" ] && [ "''${DISPLAY-}" = "$AGENT_SCREEN_SEEN" ]; then
      unset DISPLAY
    fi
    unset AGENT_SCREEN_SEEN
    export AGENT_SCREEN_KEY=${key} BASH_ENV=${hook}
  '';
  perLaunch = "$(</proc/sys/kernel/random/uuid)";

  # The name models and scripts try first; nixpkgs has only `-stable`.
  chrome = pkgs.runCommand "google-chrome-command" { } ''
    mkdir -p $out/bin
    ln -s ${lib.getExe pkgs.google-chrome} $out/bin/google-chrome
  '';
in
{
  config = lib.mkIf (config.dotfiles.agents.enable && cfg.enable) {
    home.packages = [
      agent-screen
      chrome
      pkgs.google-chrome
      pkgs.xdg-utils
      pkgs.xterm
    ];

    age.secrets.agent-screen-password.file = ../../../../secrets/agent-screen-password.age;

    dotfiles.agents = {
      mcp.servers.desktop = {
        command = "${agent-screen}/bin/agent-screen-mcp";
        trusted = true;
      };
      harnesses = {
        # Bash skips BASH_ENV when its stdin is a socket, which Claude gives it.
        claude.prelude = prelude perLaunch + ''
          export CLAUDE_ENV_FILE=${hook}
        '';
        # One Codex process serves several threads, which the hook tells apart.
        codex.prelude = prelude "codex";
        opencode.prelude = prelude perLaunch;
      };
    };

    systemd.user = {
      sockets.agent-screens = {
        Unit.Description = "Private screens for agents";
        Socket = {
          ListenStream = "%t/agent-screens/control.sock";
          SocketMode = "0600";
          DirectoryMode = "0700";
        };
        Install.WantedBy = [ "sockets.target" ];
      };

      services.agent-screens = {
        Unit = {
          Description = "Private screens for agents";
          # A restart closes every live screen. The service exits when the last
          # one closes, and the next session starts the new version.
          X-SwitchMethod = "keep-old";
        };
        Service = {
          ExecStart = "${lib.getExe agent-screen} serve";
          MemoryLow = "64M";
          OOMScoreAdjust = 100;
        };
      };

      # All screens together stay behind T3 Code and what the user runs.
      slices.agent-screen = {
        Unit.Description = "Screens of agents";
        Slice = {
          CPUWeight = 10;
          IOWeight = 10;
          MemoryMax = "40%";
        };
      };
    };

    # Every agent-screen-<n>.slice: a runaway browser dies on its own screen.
    # Without the swap limit it would live on in swap and slow the machine.
    xdg.configFile."systemd/user/agent-screen-.slice.d/limits.conf".text = ''
      [Slice]
      MemoryMax=6G
      MemorySwapMax=1G
    '';
  };
}
