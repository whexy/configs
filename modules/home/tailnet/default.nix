# Whether this home's machine is a node of the tailnet itself. What a home
# publishes on or reaches through the tailnet follows it. A machine that must
# stay off the tailnet uses `dotfiles.tailnetRelay` instead.
args@{ lib, ... }:
{
  options.dotfiles.tailnet.enable = lib.mkOption {
    type = lib.types.bool;
    default = args.osConfig.dotfiles.network.tailscale.enable or false;
    defaultText = lib.literalExpression "osConfig.dotfiles.network.tailscale.enable or false";
    description = ''
      Whether this machine runs Tailscale. A standalone home has no osConfig
      to tell, so it sets this itself.
    '';
  };
}
