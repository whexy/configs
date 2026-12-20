{ config, lib, ... }:
{
  config = lib.mkIf config.dotfiles.tooling.docs.enable {
    documentation.dev.enable = true;
  };
}
