# The daemon's command line, from its options (options.nix), and the agenix
# secrets it reads. A plain function shared by the NixOS, Darwin and home
# modules.
{
  lib,
  # flake.lib, for the values of fleet.nix.
  fleet,
  package,
  mode,
  # The module's dotfiles-upgraded options.
  cfg,
  # The flake output to switch to.
  configuration,
  # Origin of the announcement relay as this machine reaches it.
  relay ? fleet.rollout.relay,
  # The module's config.age.secrets, read only when it reports failures.
  ageSecrets,
  # Flags that follow --mode.
  modeFlags ? [ ],
}:
{
  secrets = lib.optionalAttrs cfg.reportFailures {
    upgrade-webhook-token.file = ../../secrets/upgrade-webhook-token.age;
  };

  # Nix's max-jobs and cores for the daemon's rebuild. Unattended builds land
  # at arbitrary times, so they stay below the machine's capacity (a build takes
  # up to their product in cores); a manual switch keeps the system's defaults.
  maxJobs = 2;
  cores = 2;

  argv = [
    (lib.getExe package)
    "--mode=${mode}"
  ]
  ++ modeFlags
  ++ [
    "--configuration=${configuration}"
    "--flake=${fleet.upstreamRef}"
    "--state-dir=${cfg.stateDir}"
    "--require-ci-pass=${lib.boolToString cfg.requireCiPass}"
  ]
  ++ lib.optionals cfg.notify.enable [
    "--notify-url=${relay}/${fleet.rollout.topic}"
    "--notify-mldsa-public-key=${lib.concatStringsSep "," fleet.rollout.mldsaPublicKeys}"
  ]
  ++ lib.optionals cfg.reportFailures [
    "--failure-webhook=${fleet.upgradeFailureWebhook}"
    "--failure-webhook-token-file=${ageSecrets.upgrade-webhook-token.path}"
  ];
}
