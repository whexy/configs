{ config, lib, ... }:
let
  cfg = config.dotfiles.power;
  inherit (config.dotfiles) platform;
  isGuest = platform.qemuGuest.enable || platform.incusVm.enable;
in
{
  config = lib.mkMerge [
    (lib.mkIf cfg.alwaysOn.enable {
      # Refuse every sleep state, so a stray key, menu entry, or
      # `systemctl suspend` cannot take the machine off the network.
      systemd.sleep.settings.Sleep = {
        AllowSuspend = "no";
        AllowHibernation = "no";
        AllowHybridSleep = "no";
        AllowSuspendThenHibernate = "no";
      };

      services.logind.settings.Login = {
        HandleSuspendKey = "ignore";
        HandleHibernateKey = "ignore";
        HandleLidSwitch = "ignore";
        HandleLidSwitchExternalPower = "ignore";
        HandleLidSwitchDocked = "ignore";
      };

      # T3 Code holds a sleep inhibitor while agents work. Without a seat,
      # polkit denies it, and the server logs the failure at every retry.
      security.polkit.extraConfig = ''
        polkit.addRule(function (action, subject) {
          if (action.id == "org.freedesktop.login1.inhibit-block-sleep" &&
              subject.user == "${config.dotfiles.host.username}") {
            return polkit.Result.YES;
          }
        });
      '';
    })

    (lib.mkIf cfg.performance.enable {
      # With intel_pstate or amd-pstate in active mode, this governor also
      # pins the energy-performance preference to "performance".
      powerManagement.cpuFreqGovernor = "performance";
    })

    (lib.mkIf cfg.hardwareWatchdog.enable {
      # systemd's own default forces a hung reboot after 10 minutes.
      systemd.settings.Manager.RuntimeWatchdogSec = "1min";
      # A panic, oops or lockup reboots within seconds rather than waiting
      # for the hardware watchdog to notice.
      boot.kernel.sysctl = {
        "kernel.panic" = 10;
        "kernel.panic_on_oops" = 1;
      }
      # A guest whose hypervisor paused or starved it reports lockups too.
      // lib.optionalAttrs (!isGuest) {
        "kernel.softlockup_panic" = 1;
        "kernel.hardlockup_panic" = 1;
      };
    })
  ];
}
