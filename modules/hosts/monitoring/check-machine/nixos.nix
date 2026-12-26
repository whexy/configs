# check-machine: its expectations of this host, the hourly run, and the line at
# the start of a session.
{
  config,
  flake,
  lib,
  pkgs,
  perSystem,
  ...
}:
let
  cfg = config.dotfiles.monitoring.checkMachine;
  inherit (config.dotfiles)
    autoUpgrade
    host
    platform
    power
    ;
  package = perSystem.self.check-machine;
  home = config.home-manager.users.${host.username}.dotfiles or { };
  t3code = home.t3code or { };

  expectations = {
    container = platform.incusContainer.enable;
    watchdog = power.hardwareWatchdog.enable;
    tailscale = config.services.tailscale.enable;
    tcpPorts = config.networking.firewall.allowedTCPPorts;
    mounts = lib.attrNames (
      lib.filterAttrs (
        _: fs:
        !(lib.any (option: lib.elem option fs.options) [
          "noauto"
          "x-systemd.automount"
        ])
      ) config.fileSystems
    );
    updateStatus = if autoUpgrade.enable then "${autoUpgrade.stateDir}/status.json" else null;
    t3Port =
      if (t3code.enable or false) && (t3code.server.enable or false) then flake.lib.t3.port else null;
    agents = lib.attrNames (home.agents.harnesses or { });
    mcpServers = home.agents.mcp.servers or { };
    knownProblems = "/etc/${cfg.knownProblems}";
    inherit (cfg) extraChecks;
  };
in
{
  config = lib.mkIf cfg.enable {
    dotfiles.agents.sessionStartCommand = "${lib.getExe package} --notice";

    environment = {
      systemPackages = [ package ];
      etc = {
        "check-machine.json".text = builtins.toJSON expectations;
        ${cfg.knownProblems}.source = ./known-problems.md;
      };
    };

    systemd.user = {
      services.check-machine = {
        description = "Check whether this machine is ready for agents";
        unitConfig.ConditionUser = host.username;
        serviceConfig = {
          Type = "oneshot";
          # The login shell's environment, which agents have too.
          ExecStart = "${pkgs.bashInteractive}/bin/bash -lc 'exec ${lib.getExe package} --save'";
          TimeoutStartSec = 180;
          Nice = 10;
          IOSchedulingClass = "idle";
          MemoryMax = "2G";
        };
      };
      timers.check-machine = {
        description = "Check this machine every hour";
        wantedBy = [ "timers.target" ];
        unitConfig.ConditionUser = host.username;
        timerConfig = {
          OnStartupSec = "10min";
          OnUnitActiveSec = "1h";
          RandomizedDelaySec = "5min";
        };
      };
    };
  };
}
