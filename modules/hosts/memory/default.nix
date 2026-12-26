{ lib, ... }:
{
  options.dotfiles.memory = {
    earlyoom.enable = lib.mkEnableOption ''
      earlyoom, which kills the process with the largest resident memory
      before the kernel starts thrashing (NixOS)'';

    zramSwap.enable = lib.mkEnableOption "compressed swap in RAM (zram, NixOS)";

    protectServices.enable = lib.mkEnableOption ''
      memory reserved for the T3 Code server, sshd and tailscaled, so that
      agents are swapped out and killed before them (NixOS). It applies in
      full after a reboot'';
  };
}
