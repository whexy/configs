{ lib, ... }:
{
  options.dotfiles.memory = {
    earlyoom.enable = lib.mkEnableOption ''
      earlyoom, which kills the process with the largest resident memory
      before the kernel starts thrashing (NixOS)'';

    zramSwap.enable = lib.mkEnableOption "compressed swap in RAM (zram, NixOS)";
  };
}
