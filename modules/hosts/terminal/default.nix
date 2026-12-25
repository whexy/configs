{ lib, ... }:
{
  options.dotfiles.terminal.rex.tailnet.enable = lib.mkEnableOption ''
    Rex for the primary user on the tailnet, at
    `https://<MagicDNS name>:7297`. On macOS, Tailscale Serve forwards to the
    Rex app's server, which cannot tell callers apart, so every tailnet
    device the ACL lets reach this host gets a shell as that user. On NixOS,
    Rex's login server serves the route and admits only the tailnet owner's
    login, as that user. On WSL, the Windows node serves it from the user's
    personal server, which cannot tell callers apart either
  '';
}
