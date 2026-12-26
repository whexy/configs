# T3 Code: its server, published on the tailnet and through a public tunnel,
# the desktop app, the t3-pair helper, the t3-mesh links between servers, and
# the SSH device host.
#
# This file declares the options and installs the package, the t3-pair helper
# and the device host's Node.js; the server, the desktop app, the mesh and the
# policy each have a file beside it.
args@{
  config,
  lib,
  pkgs,
  perSystem,
  ...
}:
let
  cfg = config.dotfiles.t3code;

  privacy = import ./privacy.nix { inherit lib pkgs; };

  # The server package contains only T3's server runtime. Provider CLIs
  # remain on the Home Manager profile PATH with their existing wrappers.
  server =
    perSystem.self.t3code-fork
      or (throw "dotfiles.t3code: whexy/t3code builds no T3 server for ${pkgs.stdenv.hostPlatform.system}");
in
{
  imports = [
    ./backup.nix
    ./mesh.nix
    ./policy.nix
    ./server.nix
    ./desktop.nix
  ];

  options.dotfiles.t3code = {
    enable = lib.mkEnableOption "T3 Code, the web GUI for coding agents";
    finalPackage = lib.mkOption {
      type = lib.types.package;
      internal = true;
      readOnly = true;
      default = privacy.wrap server;
      description = "The package with the privacy environment bound to its programs; what the home installs and runs.";
    };
    server = {
      enable = lib.mkOption {
        type = lib.types.bool;
        # Standalone homes have no osConfig to say whether this machine is
        # on the tailnet, so they enable the server themselves.
        default = args.osConfig.dotfiles.network.tailscale.enable or false;
        defaultText = lib.literalExpression "osConfig.dotfiles.network.tailscale.enable or false";
        description = ''
          Whether to run the T3 Code server. It listens on loopback only,
          for Tailscale Serve and the Cloudflare tunnel to publish.
        '';
      };
      tailnet.enable = lib.mkOption {
        type = lib.types.bool;
        default = args.osConfig.dotfiles.network.tailscale.enable or false;
        defaultText = lib.literalExpression "osConfig.dotfiles.network.tailscale.enable or false";
        description = ''
          Whether to publish the server on the tailnet through Tailscale
          Serve at `https://<MagicDNS name>:35338`.
        '';
      };
      relay.enable = lib.mkOption {
        type = lib.types.bool;
        default = config.dotfiles.tailnetRelay.enable && !cfg.server.tailnet.enable;
        defaultText = lib.literalExpression "config.dotfiles.tailnetRelay.enable && !config.dotfiles.t3code.server.tailnet.enable";
        description = ''
          Whether to publish the server on the tailnet through the home's
          tailnet relay, for a host that runs no Tailscale daemon, at
          `https://<relay hostName>:35338`. The server reports that URL to
          its clients as its tailnet route.
        '';
      };
    };
    pair.enable = lib.mkEnableOption "the t3-pair helper, which mints pairing URLs for T3 Code servers";
    desktop.enable = lib.mkEnableOption ''
      the T3 Code desktop app. Where this host runs the server, the app has
      no local environment of its own and connects to that server once
      paired with `t3-pair`
    '';
  };

  config = lib.mkIf cfg.enable {
    home.packages = [
      cfg.finalPackage
    ]
    ++ lib.optional cfg.pair.enable perSystem.self.t3-pair
    # A Mac that manages Xcode has the iOS simulators other T3 servers drive
    # over SSH: their probe and device tools run `node` from the
    # non-interactive SSH PATH. pkgs.nodejs rather than a pinned major:
    # editor.javascript installs it too, and two different nodes would collide
    # in the profile.
    ++ lib.optional (args.osConfig.dotfiles.tooling.xcodes.enable or false) pkgs.nodejs;
  };
}
