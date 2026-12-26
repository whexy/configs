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
  # dotfiles-switch-derivation DRV COMMAND...: switch to the system CI
  # evaluated as DRV, or run COMMAND, a full rebuild, when DRV cannot be
  # fetched or built. The announcement signs DRV's path, which Nix derives from
  # its content, so the cache cannot serve another system under it.
  switchDerivation = pkgs.writeShellApplication {
    name = "dotfiles-switch-derivation";
    runtimeInputs = [
      pkgs.coreutils
      config.nix.package
    ];
    text = ''
      drv=$1
      shift
      profile=/nix/var/nix/profiles/system

      # Asks only the cache CI uploads to; every other cache would answer
      # "missing" for each file first. An ordinary commit takes seconds. One
      # that changes most derivations, such as a nixpkgs update, takes longer
      # to fetch than to evaluate, so it is left to the full rebuild.
      if ! timeout 20 nix build --no-link \
        --option substituters ${lib.escapeShellArg (lib.head (import ../../../lib/ci-cache-settings.nix).extra-substituters)} "$drv" ||
        ! system=$(nix build --no-link --print-out-paths "$drv^out"); then
        echo "cannot use $drv from CI; evaluating the configuration here" >&2
        exec "$@"
      fi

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
