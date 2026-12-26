{
  config,
  flake,
  lib,
  pkgs,
  perSystem,
  ...
}:
let
  cfg = config.dotfiles.autoUpgrade;

  upgrader = import ../../../packages/dotfiles-upgraded/args.nix {
    inherit lib cfg;
    fleet = flake.lib;
    package = perSystem.self.dotfiles-upgraded;
    mode = "nixos";
    configuration = config.dotfiles.host.hostName;
    ageSecrets = config.age.secrets;
  };
  switchDerivation = import ../../../packages/dotfiles-upgraded/switch-derivation.nix {
    inherit lib pkgs;
    nixPackage = config.nix.package.out;
    # Runs even for the system already active: /run/current-system changes
    # before the units restart, so it does not show that they did.
    activate = ''exec nixos-rebuild switch --store-path "$system"'';
  };
in
{
  config = lib.mkIf cfg.enable {
    age.secrets = upgrader.secrets;

    systemd.services.dotfiles-upgraded = {
      description = "Auto-upgrade this host from ${flake.lib.upstreamRef}";
      wantedBy = [ "multi-user.target" ];
      wants = [ "network-online.target" ];
      after = [ "network-online.target" ];

      # The daemon is usually what runs the switch that changes this unit, so
      # the switch reloads it, and the reload restarts the daemon once that
      # switch has finished (flake.lib.upgraderReload).
      reloadIfChanged = true;

      # As in nixos-upgrade.service: nixos-rebuild shells out to git for the
      # flake fetch and to tar/xz/gzip for substituted paths.
      path = [
        pkgs.gnutar
        pkgs.xz.bin
        pkgs.gzip
        pkgs.gitMinimal
        config.nix.package.out
        config.programs.ssh.package
        config.system.build.nixos-rebuild
        switchDerivation
      ];

      environment =
        config.nix.envVars
        // {
          inherit (config.environment.sessionVariables) NIX_PATH;
          HOME = "/root";

          # Caps only the rebuilds this daemon runs; a manual rebuild keeps
          # the system default. systemd turns the \n into a real newline.
          NIX_CONFIG = "max-jobs = ${toString upgrader.maxJobs}\ncores = ${toString upgrader.cores}";
        }
        // config.networking.proxy.envVars;

      serviceConfig = {
        ExecStart = lib.escapeShellArgs upgrader.argv;
        ExecReload = flake.lib.upgraderReload {
          systemd = config.systemd.package;
          inherit (pkgs) util-linux;
          inherit (cfg) stateDir;
          user = false;
        };
        Restart = "always";
        RestartSec = 30;
        StateDirectory = "dotfiles-upgraded";

        # As root, nixos-rebuild's Nix opens the store directly instead of
        # going through nix-daemon, so evaluation, substitution and every
        # build run in this unit's cgroup; only switch-to-configuration
        # leaves it. A rebuild the OOM killer takes is retried later.
        CPUWeight = 20;
        IOWeight = 20;
        OOMScoreAdjust = 500;
      };
    };
  };
}
