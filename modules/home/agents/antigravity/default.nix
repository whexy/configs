# Google's Antigravity CLI, `agy`, on CLIProxyAPI's Antigravity accounts.
#
# agy reaches a gateway in Gemini API-key mode: `modelProvider = "gemini"` in
# its settings, the key in GEMINI_API_KEY and the origin in
# GOOGLE_GEMINI_BASE_URL. It then lists only its own Gemini models and asks
# for them without the effort suffix (`gemini-4-argon`), sending the effort as
# the request's thinking level. CLIProxyAPI serves those names as aliases of
# its Antigravity models, set in its live config on its volume
# (`oauth.model-alias.antigravity`), not in clusters-work; a model agy lists
# that has no alias there fails with `model_not_found`. That mode sends no
# headers of our own, so it cannot pass Cloudflare Access: agy takes the
# gateway's tailnet origin, or the relay where the home has one.
args@{
  config,
  lib,
  pkgs,
  flake,
  ...
}:
let
  sessionStart = args.osConfig.dotfiles.agents.sessionStartCommand or null;
  cfg = config.dotfiles.agents;
  gateways = config.dotfiles.llmGateways;
  relay = config.dotfiles.tailnetRelay;
  cliproxyapi = gateways.gateways.cliproxyapi;
  route = gateways.routes.cliproxyapi;

  # agy rewrites its settings file, so activation sets the one key it needs
  # and keeps the rest.
  geminiProvider = flake.lib.jsonKey {
    inherit pkgs;
    name = "agy-gemini-provider";
    document = "${config.home.homeDirectory}/.gemini/antigravity-cli/settings.json";
    key = "modelProvider";
    value = "gemini";
    mode = "600";
  };
in
{
  options.dotfiles.agents.antigravity.enable = lib.mkOption {
    type = lib.types.bool;
    default = gateways.tailnet.enable || relay.enable;
    defaultText = lib.literalExpression "config.dotfiles.llmGateways.tailnet.enable || config.dotfiles.tailnetRelay.enable";
    description = ''
      Whether to install the Antigravity CLI (`agy`). It needs CLIProxyAPI's
      tailnet origin or the tailnet relay.
    '';
  };

  config = lib.mkIf (cfg.enable && cfg.antigravity.enable) {
    dotfiles.agents.harnesses.agy = {
      package = pkgs.llm-agents.antigravity-cli;
      prelude =
        lib.optionalString relay.enable ''
          ${route.relayCheck.listenerCheck} ${lib.escapeShellArgs route.relayCheck.listeners} || exit 1
        ''
        + ''
          ${flake.lib.secretEnv.export {
            name = "agy";
            variable = "GEMINI_API_KEY";
            path = cliproxyapi.apiKeyPath;
            required = true;
          }}
          export GOOGLE_GEMINI_BASE_URL=${lib.escapeShellArg route.baseUrl}
        '';
      rules.file = ".gemini/GEMINI.md";
      skillsRoot = ".gemini/config/skills";
    };

    home = {
      # A store file, so `agy mcp add` cannot write to it.
      file.".gemini/config/mcp_config.json".text = builtins.toJSON {
        mcpServers = cfg.mcp.rendered.agy;
      };
      # agy takes a hook's output as JSON only.
      file.".gemini/config/hooks.json" = lib.mkIf (sessionStart != null) {
        text = builtins.toJSON {
          session-start.SessionStart = [
            {
              type = "command";
              command = "${pkgs.writeShellScript "agy-session-start" ''
                ${sessionStart} </dev/null | ${lib.getExe pkgs.jq} -Rs '
                  if . == "" then {} else
                    {injectSteps: [{systemMessage: {systemMessage: .}}]}
                  end'
              ''}";
              timeout = 5;
            }
          ];
        };
      };
      activation.agySettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        run ${lib.getExe geminiProvider}
      '';
    };
  };
}
