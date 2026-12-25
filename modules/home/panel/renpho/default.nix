# Renpho smart-scale pill for the status bars. ./weight.nix fetches the
# measurements that the zepbound site publishes behind Cloudflare Access.
{
  config,
  lib,
  ...
}:
{
  config = lib.mkIf config.dotfiles.panel.renpho.enable {
    dotfiles.cloudflareAccess.serviceToken.enable = true;
  };

  imports = [
    ./sketchybar.nix
    ./eww.nix
  ];
}
