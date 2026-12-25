# Hosts and standalone homes share dotfiles.autoUpgrade. Each supplies the
# directory for the daemon's state.
{
  lib,
  # "host" or "home", what the daemon switches.
  subject,
  stateDir,
  # How the announcement relay is reached, completing a sentence.
  relayRoute ? "is on the tailnet",
}:
{
  enable = lib.mkEnableOption "the dotfiles-upgraded daemon, which switches this ${subject} to each upstream commit that passes CI";

  inherit stateDir;

  notify = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Subscribe to CI's signed announcements of commits that pass
        (flake.lib.rollout), so the ${subject} switches as soon as CI passes and
        asks GitHub only every 6 hours. The relay ${relayRoute};
        while it cannot be reached, the daemon polls GitHub every 10
        minutes, as it does without this.
      '';
    };
  };

  requireCiPass = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Only switch to commits whose GitHub commit status is success.
      Disabling this removes the only gate on what reaches this ${subject}.
    '';
  };

  reportFailures = lib.mkOption {
    type = lib.types.bool;
    default = true;
    description = ''
      Post each commit the daemon gives up switching to, with the end of
      the rebuild output, to the fleet's failure webhook
      (flake.lib.upgradeFailureWebhook), which opens a GitHub issue for
      the commit or adds this ${subject} to the open one.
    '';
  };
}
