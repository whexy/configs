{ config, lib, ... }:
let
  cfg = config.dotfiles.activation;

  stamps = "/var/db/dotfiles-activation";
  day = 24 * 60;

  # The nix-darwin steps worth skipping, each a few seconds of a switch, and
  # the minutes after which an unchanged one runs again.
  steps = {
    users.maxAge = 7 * day;
    userDefaults.maxAge = 7 * day;
    homebrew = {
      maxAge = day;
      # The step does nothing, successfully, until Homebrew is installed.
      dependsOn = "${config.homebrew.prefix}/bin/brew";
    };
  };

  # The order numbers put the wrapper outside whatever modules add to a step
  # with mkBefore and mkAfter.
  wrap =
    name:
    {
      maxAge,
      dependsOn ? "",
    }:
    {
      text = lib.mkMerge [
        (lib.mkOrder 1 ''
          if ! stepUnchanged ${name} ${toString maxAge} ${lib.escapeShellArg dependsOn}; then
          # >>> step ${name}
        '')
        (lib.mkOrder 9999 ''
          # <<< step ${name}
          stampStep ${name}
          fi
        '')
      ];
    };
in
{
  config = lib.mkIf cfg.skipUnchanged.enable {
    system.activationScripts = lib.mapAttrs wrap steps // {
      # A step's fingerprint is its own text in this script. The script stops at
      # a step that fails, so only one that succeeded is stamped.
      preActivation.text = lib.mkBefore ''
        stepUnchanged() {
          stepFingerprint=$(
            {
              sw_vers -buildVersion
              if [ -n "$3" ] && [ -e "$3" ]; then echo "$3"; fi
              sed -n "/^# >>> step $1\$/,/^# <<< step $1\$/p" "$systemConfig/activate"
            } | sha256sum
          ) || return 1
          [ -n "$(find ${stamps}/"$1" -mmin -"$2" 2>/dev/null)" ] || return 1
          [ "$(cat ${stamps}/"$1")" = "$stepFingerprint" ] || return 1
          echo "$1: unchanged, skipping" >&2
        }
        stampStep() {
          mkdir -p ${stamps}
          echo "$stepFingerprint" >${stamps}/"$1"
        }
      '';
    };
  };
}
