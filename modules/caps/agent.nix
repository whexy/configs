# agent cap preset: NixOS machines that coding agents work on unattended, on
# top of the dev cap.
{ config, lib, ... }:
let
  inherit (config.dotfiles.platform) incusContainer wsl;
  # Neither a container nor WSL boots a kernel this configuration controls.
  ownsKernel = !incusContainer.enable && !wsl.enable;
in
{
  dotfiles = {
    memory = {
      # A container sees its host's free memory, so other tenants' use would
      # get this one's agents killed.
      earlyoom.enable = lib.mkDefault (!incusContainer.enable);
      zramSwap.enable = lib.mkDefault ownsKernel;
      protectServices.enable = lib.mkDefault true;
    };
    power = {
      alwaysOn.enable = lib.mkDefault true;
      hardwareWatchdog.enable = lib.mkDefault ownsKernel;
    };
    # A generation that panics at boot would otherwise reboot forever.
    boot.assessment.enable = lib.mkDefault ownsKernel;
    agentScreens.enable = lib.mkDefault true;
    user.raiseOpenFiles.enable = lib.mkDefault true;
    agents.machineNote.enable = lib.mkDefault true;
    monitoring.checkMachine.enable = lib.mkDefault true;
    ssh.knownHosts.github.enable = lib.mkDefault true;
    virtualization.containerFirewall = {
      hostPorts.enable = lib.mkDefault true;
      publishedPorts.enable = lib.mkDefault (!wsl.enable);
    };
    compat = {
      # A container cannot register the binfmt entry, nor make the namespace
      # an AppImage runs in.
      appimage.enable = lib.mkDefault ownsKernel;
      fhsPaths.enable = lib.mkDefault true;
      nix-ld.wheels.enable = lib.mkDefault true;
    };
    network = {
      preferIpv4.enable = lib.mkDefault true;
      consoleAddress.enable = lib.mkDefault true;
      answerRefused.enable = lib.mkDefault true;
      tailscale.watchdog = {
        enable = lib.mkDefault true;
        peers = lib.mkDefault [
          "k8s-3"
          "vps-01"
          "vps-02"
        ];
      };
    };
  };
}
