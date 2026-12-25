{
  config,
  flake,
  inputs,
  lib,
  ...
}:
let
  cfg = config.dotfiles.terminal.rex.tailnet;
  wsl = config.dotfiles.platform.wsl.enable;
in
{
  imports = [ inputs.rex.nixosModules.default ];

  config = lib.mkIf (config.dotfiles.network.tailscale.enable && cfg.enable) {
    # On WSL the Windows node forwards to the user's personal server.
    dotfiles.network.wslServe.rex = lib.mkIf wsl {
      port = flake.lib.rexPort;
      https = true;
      target = "127.0.0.1:${toString flake.lib.rexPort}";
    };

    # Only a local tailscaled can identify callers to the login server.
    services.rex.loginServer = lib.mkIf (!wsl) {
      enable = true;
      accounts.${config.dotfiles.host.username}.principals = [ "tailscale:whexy@github" ];
      tailscaleServe = {
        enable = true;
        httpsPort = flake.lib.rexPort;
      };
    };
  };
}
