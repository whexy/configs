# MCP servers every agent registers. A feature adds its server to
# `dotfiles.agents.mcp.servers`, and each agent takes the set in its own
# config's shape from `dotfiles.agents.mcp.rendered`: no two agents read the
# same one.
{ config, lib, ... }:
let
  cfg = config.dotfiles.agents;

  server = lib.types.submodule {
    options = {
      url = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Endpoint of a remote server, spoken to over streamable HTTP.";
      };
      command = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = null;
        description = "Executable of a local server, spoken to over stdio.";
      };
      args = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [ ];
        description = "Arguments of a local server's command.";
      };
      trusted = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Whether Claude Code and Codex may use every tool of the server without asking.";
      };
    };
  };

  remote = s: s.url != null;
  stdio = s: { inherit (s) command; } // lib.optionalAttrs (s.args != [ ]) { inherit (s) args; };

  formats = {
    # Claude names the transport of a remote server only.
    claude =
      s:
      if remote s then
        {
          type = "http";
          inherit (s) url;
        }
      else
        stdio s;

    # Codex tells the transports apart by `url` versus `command`.
    codex =
      s:
      (if remote s then { inherit (s) url; } else stdio s)
      // lib.optionalAttrs s.trusted { default_tools_approval_mode = "approve"; };

    opencode =
      s:
      if remote s then
        {
          type = "remote";
          inherit (s) url;
        }
      else
        {
          type = "local";
          command = [ s.command ] ++ s.args;
        };

    agy = s: if remote s then { serverUrl = s.url; } else stdio s;
  };
in
{
  options.dotfiles.agents = {
    mcp.servers = lib.mkOption {
      type = lib.types.attrsOf server;
      default = { };
      description = "MCP servers by name: `url` for a remote server, `command` for a local one.";
    };

    mcp.rendered = lib.mkOption {
      type = lib.types.attrsOf (lib.types.attrsOf lib.types.anything);
      readOnly = true;
      default = lib.mapAttrs (_: render: lib.mapAttrs (_: render) cfg.mcp.servers) formats;
      defaultText = lib.literalMD "`servers` in each agent's shape";
      description = "`servers` in the shape each agent's config takes, keyed by agent.";
    };
  };

  config.assertions = lib.mapAttrsToList (name: s: {
    assertion = (s.url == null) != (s.command == null);
    message = "dotfiles.agents.mcp.servers.${name} must set exactly one of url and command.";
  }) cfg.mcp.servers;
}
