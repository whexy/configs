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
    mode = "darwin";
    configuration = config.dotfiles.host.hostName;
    # launchd starts the system's current entrypoint again after each switch
    # (the signed launcher in darwin-launcher).
    modeFlags = [ "--exit-after-switch" ];
    ageSecrets = config.age.secrets;
  };
  switchDerivation = import ../../../packages/dotfiles-upgraded/switch-derivation.nix {
    inherit lib pkgs;
    nixPackage = config.nix.package;
    # /run/current-system changes only at the end of a successful activation.
    activate = ''
      profile=/nix/var/nix/profiles/system
      if [ "$system" = "$(readlink -f /run/current-system)" ] &&
        [ "$system" = "$(readlink -f "$profile")" ]; then
        echo "$system is already active"
        exit
      fi
      nix-env --profile "$profile" --set "$system"
      exec "$system/activate"
    '';
  };
  service = pkgs.writeShellScriptBin "dotfiles-upgraded-service" ''
    export PATH=${
      lib.makeBinPath [
        pkgs.gitMinimal
        config.nix.package
        config.system.build.darwin-rebuild
        switchDerivation
      ]
    }:/usr/bin:/bin:/usr/sbin:/sbin
    export HOME=/var/root
    # Throttles only this daemon's builds; the settings reach the nix-daemon
    # over the socket, which is what actually schedules them.
    export NIX_CONFIG=$'max-jobs = ${toString upgrader.maxJobs}\ncores = ${toString upgrader.cores}'
    exec ${lib.escapeShellArgs upgrader.argv}
  '';

  label = "org.nixos.dotfiles-upgraded";
  plist = "/Library/LaunchDaemons/${label}.plist";
  # Runs as a launchd job of its own, so it outlives the daemon it reloads. The
  # daemon holds the lock for the whole rebuild.
  reload = pkgs.writeShellScript "dotfiles-upgraded-reload" ''
    trap '/bin/launchctl remove ${label}-reload' EXIT
    ${lib.getExe pkgs.flock} ${cfg.stateDir}/lock /usr/bin/true
    /bin/launchctl bootout system/${label} || true
    # launchd refuses the job until the old one has finished exiting.
    for _ in {1..60}; do
      /bin/launchctl bootstrap system ${plist} && exit
      sleep 1
    done
  '';
in
{
  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ service ];

    age.secrets = upgrader.secrets;

    # nix-darwin unloads a daemon whose plist changed, which would kill the
    # switch this daemon is running. Installing the plist first leaves
    # nix-darwin nothing to change, and the reload waits for the switch to end.
    system.activationScripts.launchd.text = lib.mkBefore ''
      new_plist=${config.system.build.launchd}${plist}
      if [ -f ${plist} ] && ! cmp -s "$new_plist" ${plist}; then
        cp -f "$new_plist" ${plist}
        launchctl remove ${label}-reload 2>/dev/null || true
        launchctl submit -l ${label}-reload -- ${reload}
      fi
    '';

    # No store paths in this plist, so an ordinary upgrade does not reload the
    # daemon. The signed launcher starts the current system's entrypoint again
    # after each success.
    launchd.daemons.dotfiles-upgraded.serviceConfig = {
      ProgramArguments = [
        "/Applications/Dotfiles Updater.app/Contents/MacOS/dotfiles-updater-launcher"
      ];
      KeepAlive = true;
      RunAtLoad = true;
      StandardOutPath = "/var/log/dotfiles-upgraded.log";
      StandardErrorPath = "/var/log/dotfiles-upgraded.log";
      # Background confines the evaluation and the activation to a fraction of
      # a core's speed, which makes a switch about three times slower.
      ProcessType = "Standard";
      ExitTimeOut = 30;
    };
  };
}
