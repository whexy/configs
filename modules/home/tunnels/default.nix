# Publishes loopback HTTP services on the public internet, each through a
# Cloudflare tunnel of its own, run as a user service with only that tunnel's
# token. terraform/tunnels owns the tunnels and their DNS records, and
# creates one for every service any home declares here.
args@{
  config,
  lib,
  pkgs,
  flake,
  ...
}:
let
  cfg = config.dotfiles.tunnels;

  tokenSecret = service: "cloudflared-${service.tunnel}";
  tokenPath = service: "cloudflared/${service.tunnel}.age";
  tokenFile = service: ../../../secrets + "/${tokenPath service}";

  # The script a tunnel's user service runs.
  publish =
    name: service:
    let
      # Locally configured tunnels: Cloudflare holds no ingress for them.
      tunnelConfig = (pkgs.formats.yaml { }).generate "${name}.yml" {
        ingress = [
          {
            inherit (service) hostname;
            service = "http://127.0.0.1:${toString service.port}";
          }
          { service = "http_status:404"; }
        ];
      };
    in
    pkgs.writeShellApplication {
      inherit name;
      runtimeInputs = [ pkgs.cloudflared ];
      # The token path is expanded at run time: agenix's home paths start with
      # a variable.
      text = ''
        # agenix may decrypt after this starts; failing lets the service retry.
        token="${config.age.secrets.${tokenSecret service}.path}"
        if [ ! -s "$token" ]; then
          echo "${name}: secret is not ready: $token" >&2
          exit 1
        fi
        exec cloudflared tunnel --no-autoupdate --config ${tunnelConfig} run --token-file "$token"
      '';
    };

  userService = flake.lib.userService {
    inherit lib;
    inherit (pkgs.stdenv.hostPlatform) isDarwin;
    inherit (config.home) homeDirectory;
  };
in
{
  options.dotfiles.tunnels = {
    hostName = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = args.osConfig.dotfiles.host.hostName or null;
      defaultText = lib.literalExpression "osConfig.dotfiles.host.hostName or null";
      description = ''
        Dotfiles host name each tunnel and its public name derive from.
        Standalone homes have no osConfig to supply it.
      '';
    };

    enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether this home runs the tunnels in `services`. Off only while the
        home has no post-quantum key to seal their tokens to: the tunnels
        still exist, since terraform/tunnels reads `services` from every home.
      '';
    };

    services = lib.mkOption {
      type = lib.types.attrsOf (
        lib.types.submodule (
          { config, ... }:
          {
            options = {
              service = lib.mkOption {
                type = lib.types.str;
                example = "t3";
                description = ''
                  Short name of the published service. The public name is
                  `flake.lib.publicHost` of it, and the tunnel is named
                  `<service>-<hostName>`, unique across every host.
                '';
              };
              port = lib.mkOption {
                type = lib.types.port;
                description = "Loopback port of the published service.";
              };
              description = lib.mkOption {
                type = lib.types.str;
                description = "What the tunnel publishes, completing \"Cloudflare tunnel publishing …\".";
              };
              tunnel = lib.mkOption {
                type = lib.types.str;
                readOnly = true;
                # Forced while assertions are collected, so a null hostName
                # must reach the assertion below.
                default = "${config.service}-${toString cfg.hostName}";
                description = "Cloudflare tunnel name.";
              };
              hostname = lib.mkOption {
                type = lib.types.str;
                readOnly = true;
                default = flake.lib.publicHost config.service cfg.hostName;
                description = "Public hostname.";
              };
            };
          }
        )
      );
      default = { };
      description = "Tunnels by the name of the user service that runs each.";
    };
  };

  config = lib.mkIf (cfg.enable && cfg.services != { }) (
    {
      age.secrets = lib.mapAttrs' (
        _: service: lib.nameValuePair (tokenSecret service) { file = tokenFile service; }
      ) cfg.services;

      dotfiles.linger.enable = lib.mkDefault true;

      assertions = [
        {
          assertion = cfg.hostName != null;
          message = "dotfiles.tunnels.services requires dotfiles.tunnels.hostName, which standalone homes set themselves.";
        }
      ]
      ++ lib.mapAttrsToList (name: service: {
        assertion = builtins.pathExists (tokenFile service);
        message = "${name}: no token for tunnel ${service.tunnel}: secrets/${tokenPath service} does not exist (modules/home/tunnels/README.md).";
      }) cfg.services;
    }
    // userService.units (
      lib.mapAttrs (name: service: {
        description = "Cloudflare tunnel publishing ${service.description} at ${service.hostname}";
        argv = [
          (lib.getExe (publish name service))
        ];
        wants = [ "agenix.service" ];
      }) cfg.services
    )
  );
}
