# Power group: keeping a machine awake and running unattended.
{ lib, ... }:
{
  options.dotfiles.power = {
    alwaysOn.enable = lib.mkEnableOption ''
      always-on server power management: never sleep, so the machine stays
      reachable over the network while its displays blank and its session
      locks (Darwin also restarts after a power failure or freeze and wakes
      on LAN)'';
    performance.enable = lib.mkEnableOption ''
      the performance CPU frequency governor instead of power saving; only has
      an effect on NixOS'';

    hardwareWatchdog.enable = lib.mkEnableOption ''
      the hardware watchdog (NixOS only): systemd pets it, so the machine
      resets itself if the kernel or PID 1 freezes, and a reboot that hangs
      on the way down is forced after 10 minutes. The kernel also reboots
      on a panic or oops, and on bare metal on a lockup. For unattended
      machines with a watchdog device'';
  };
}
