{ lib, ... }:
{
  options.dotfiles.memory = {
    earlyoom.enable = lib.mkEnableOption ''
      earlyoom, which kills the process with the largest resident memory
      before the kernel starts thrashing (NixOS)'';

    zramSwap.enable = lib.mkEnableOption "compressed swap in RAM (zram, NixOS)";

    diskSwap.size = lib.mkOption {
      type = lib.types.nullOr lib.types.ints.positive;
      default = null;
      example = 16;
      description = ''
        GiB of swap in a file on the root filesystem, used once zram is full,
        for a machine whose idle programs outgrow it; null makes none (NixOS).
        earlyoom then acts while a fifth of all swap is still free.
      '';
    };

    protectServices.enable = lib.mkEnableOption ''
      memory reserved for the T3 Code server, sshd and tailscaled, so that
      agents are swapped out and killed before them (NixOS). It applies in
      full after a reboot'';
  };
}
