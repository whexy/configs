{
  pkgs,
  lib,
  gateways,
  tailnet,
  access,
  policy,
  mcpServers,
  # The session-start command, or null for none.
  sessionStart,
}:
{
  "$schema" = "https://opencode.ai/v2/config.json";
  # A gateway's provider ID prefixes the model.
  model = "cliproxyapi/claude-opus-5-5";
  # Session titles are OpenCode's small-model task.
  agents.title.model = "cliproxyapi/claude-sonnet-5-5";
  agents.plan.disabled = true;
  update = "disable";
  share = "disabled";
  # The plugin reads the agenix secrets itself because OpenCode's shared
  # background server outlives the launch that started it.
  plugins = [
    {
      package = "${./plugins/proxy}";
      options = {
        cfAccessIdPath = access.idPath;
        cfAccessSecretPath = access.secretPath;
        # Tailnet origins on the tailnet, else the public ones behind Access:
        # on a relay home, the plugin does not check who holds the relay's
        # port, so it stays on the public origins there.
        gateways = lib.mapAttrsToList (
          id: gateway:
          gateway
          // {
            inherit id;
            access = !tailnet;
          }
          // lib.optionalAttrs tailnet {
            baseUrl = gateway.tailnetUrl;
            catalogUrl = gateway.tailnetUrl + gateway.catalogPath;
          }
        ) gateways;
        # /bin/cat does not exist on NixOS.
        cat = "${pkgs.coreutils}/bin/cat";
        # The cluster's SearXNG, in the gateways' Cloudflare Access application.
        searchUrl = "https://search.clusters.work";
      };
    }
  ]
  ++ lib.optional (sessionStart != null) {
    package = "${./plugins/session-start}";
    options.command = sessionStart;
  };
  # Registered by the plugin above; models with hosted search do not see it.
  websearch.provider = "searxng";
  mcp.servers = mcpServers;

  # OpenCode's primary agent starts from an allow-all rule, and the last
  # matching rule wins.
  permissions = [
    {
      action = "shell";
      resource = "*";
      effect = "ask";
    }
  ]
  ++ map (resource: {
    action = "external_directory";
    inherit resource;
    effect = "allow";
  }) policy.readable
  ++ map (resource: {
    action = "edit";
    inherit resource;
    effect = "deny";
  }) policy.readOnly;

  # Keep providers auto-detected from ambient credentials (and OpenCode Zen)
  # out of the configured provider set.
  experimental.policies = [
    {
      action = "provider.use";
      resource = "*";
      effect = "deny";
    }
  ]
  ++ map (id: {
    action = "provider.use";
    resource = id;
    effect = "allow";
  }) (lib.attrNames gateways);
}
