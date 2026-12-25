# The model gateways agents reach: CLIProxyAPI.
#
# Each has a tailnet origin, and a public one behind a Cloudflare Access
# application, where every request also needs its service-token headers
# (`dotfiles.cloudflareAccess.serviceToken`). A home on the tailnet
# (`tailnet`) reaches the tailnet origins directly, one with a tailnet relay
# (`dotfiles.tailnetRelay`) through its relay, and a home on neither the
# public ones. OpenCode stays on the public origins of a relay home, because
# its plugin does not check who holds the relay's port.
# The API keys are agenix secrets; each consumer declares `secrets` in its own
# gate, reads the files at run time, and sends them its own way.
args@{
  config,
  lib,
  pkgs,
  flake,
  ...
}:
let
  cfg = config.dotfiles.llmGateways;
  relay = config.dotfiles.tailnetRelay;
  access = config.dotfiles.cloudflareAccess.serviceToken;
  # A shell fragment, expanded at run time (lib/secret-env.nix).
  secretPath = name: config.age.secrets.${name}.path;
  gateway = lib.types.submodule {
    options = {
      name = lib.mkOption {
        type = lib.types.str;
        description = "Display name.";
      };
      baseUrl = lib.mkOption {
        type = lib.types.str;
        description = "Public origin of the gateway's OpenAI- and Anthropic-compatible endpoints.";
      };
      tailnetUrl = lib.mkOption {
        type = lib.types.str;
        description = ''
          The gateway's tailnet origin, which serves the same endpoints with
          no Cloudflare Access in front.
        '';
      };
      apiKeyPath = lib.mkOption {
        type = lib.types.str;
        description = "agenix path of the gateway's API key.";
      };
      catalogPath = lib.mkOption {
        type = lib.types.str;
        description = ''
          Path of the gateway's Codex model catalog, whose records carry the
          display names, limits, and reasoning levels the OpenAI-shaped list
          omits. Agents list the gateway's models from it.
        '';
      };
      catalogUrl = lib.mkOption {
        type = lib.types.str;
        description = "The catalog on the public origin.";
      };
      searchRoutes = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        description = "Routes (`owned_by` in /v1/models) whose models search with a hosted search tool.";
      };
      relayPort = lib.mkOption {
        type = lib.types.port;
        description = "Loopback port of the gateway's tailnet relay forward.";
      };
    };
  };

  route = lib.types.submodule {
    options = {
      baseUrl = lib.mkOption {
        type = lib.types.str;
        description = "Origin of the gateway's endpoints on this route.";
      };
      catalogUrl = lib.mkOption {
        type = lib.types.str;
        description = "The gateway's catalog on this route.";
      };
      secrets = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        description = "Environment variable to the agenix path of its value, besides the gateway's API key.";
      };
      secretHeaders = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        description = "HTTP header to the variable in `secrets` holding its value.";
      };
      relayCheck = lib.mkOption {
        type = lib.types.attrs;
        description = ''
          `listeners`, the relay addresses on this route, and `listenerCheck`,
          the command a client runs on them before it sends credentials
          there; empty on the public route.
        '';
      };
      replacedBaseUrls = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        description = "The other routes' origins, which a saved selection may still name.";
      };
    };
  };

  relayUrl = gateway: "http://127.0.0.1:${toString gateway.relayPort}";
  otherOrigins =
    gateway: own:
    lib.filter (url: url != own) [
      gateway.baseUrl
      gateway.tailnetUrl
      (relayUrl gateway)
    ];

  # The access headers' values never reach the store: clients read the
  # variables from the agenix paths at run time.
  publicRoute = gateway: {
    inherit (gateway) baseUrl catalogUrl;
    secrets = {
      CF_ACCESS_CLIENT_ID = access.idPath;
      CF_ACCESS_CLIENT_SECRET = access.secretPath;
    };
    secretHeaders = {
      "CF-Access-Client-Id" = "CF_ACCESS_CLIENT_ID";
      "CF-Access-Client-Secret" = "CF_ACCESS_CLIENT_SECRET";
    };
    relayCheck = { };
    replacedBaseUrls = otherOrigins gateway gateway.baseUrl;
  };

  tailnetRoute = gateway: {
    baseUrl = gateway.tailnetUrl;
    catalogUrl = gateway.tailnetUrl + gateway.catalogPath;
    secrets = { };
    secretHeaders = { };
    relayCheck = { };
    replacedBaseUrls = otherOrigins gateway gateway.tailnetUrl;
  };

  relayRoute =
    id: gateway:
    let
      forward = relay.forwards.${id};
    in
    {
      baseUrl = forward.url;
      catalogUrl = forward.url + gateway.catalogPath;
      secrets = { };
      secretHeaders = { };
      relayCheck = {
        listeners = [ forward.address ];
        listenerCheck = relay.checker;
      };
      replacedBaseUrls = otherOrigins gateway forward.url;
    };
in
{
  options.dotfiles.llmGateways = {
    gateways = lib.mkOption {
      type = lib.types.attrsOf gateway;
      readOnly = true;
      description = "The gateways, keyed by the provider ID each agent registers them under.";
      defaultText = lib.literalMD "CLIProxyAPI";
      default = {
        cliproxyapi = rec {
          name = "CLIProxyAPI";
          baseUrl = "https://llm.clusters.work";
          tailnetUrl = "https://${flake.lib.tailnetHost "cpa"}";
          apiKeyPath = secretPath "ai-proxy-api-key";
          # `client_version` selects the Codex catalog over OpenAI's list.
          catalogPath = "/v1/models?client_version=${pkgs.llm-agents.codex.version}";
          catalogUrl = baseUrl + catalogPath;
          relayPort = 47301;
          # Antigravity drops the hosted search tool, and Chat Completions
          # upstreams turn a Messages search tool into a client function the
          # agent cannot run.
          searchRoutes = [
            "openai"
            "anthropic"
            "xai"
          ];
        };
      };
    };

    secrets = lib.mkOption {
      type = lib.types.attrsOf lib.types.attrs;
      readOnly = true;
      description = "The `age.secrets` every consumer of the gateways declares.";
      default = {
        ai-proxy-api-key.file = ../../../secrets/ai-proxy-api-key.age;
      };
    };

    tailnet.enable = lib.mkOption {
      type = lib.types.bool;
      default = args.osConfig.dotfiles.network.tailscale.enable or false;
      defaultText = lib.literalExpression "osConfig.dotfiles.network.tailscale.enable or false";
      description = ''
        Whether this home is on the tailnet, so that every agent reaches the
        gateways' tailnet origins directly, with no Cloudflare Access. A
        standalone home on the tailnet sets it itself.
      '';
    };

    routes = lib.mkOption {
      type = lib.types.attrsOf route;
      readOnly = true;
      default = lib.mapAttrs (
        id: gateway:
        if relay.enable then
          relayRoute id gateway
        else if cfg.tailnet.enable then
          tailnetRoute gateway
        else
          publicRoute gateway
      ) cfg.gateways;
      defaultText = lib.literalMD "each gateway's relay route where `dotfiles.tailnetRelay` is on, its tailnet route where `tailnet.enable` is set, otherwise its public route";
      description = "How Claude Code, Codex and agy reach each gateway, keyed like `gateways`.";
    };
  };

  config = lib.mkIf relay.enable {
    dotfiles.tailnetRelay.forwards = lib.mapAttrs (_: gateway: {
      port = gateway.relayPort;
      upstream = gateway.tailnetUrl;
    }) cfg.gateways;
  };
}
