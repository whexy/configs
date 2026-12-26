# Extra dev utilities: heavier or less frequently used tools.
{
  config,
  pkgs,
  lib,
  ...
}:
{
  config = lib.mkIf config.dotfiles.tooling.extras.enable {
    home.packages = with pkgs; [
      devenv
      qemu
      sd
      sqlite
      watchexec
      xh
      yazi
      (if stdenv.hostPlatform.isLinux then yq-go else yq)
    ];
  };
}
