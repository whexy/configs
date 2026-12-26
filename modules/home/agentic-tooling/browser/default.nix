# The browser agents check pages in: agent-browser, driving a headless Google
# Chrome that each agent session has to itself.
{
  config,
  lib,
  pkgs,
  perSystem,
  ...
}:
let
  # On Linux the package wraps the program to force its own Chromium.
  program = if pkgs.stdenv.hostPlatform.isLinux then ".agent-browser-wrapped" else "agent-browser";

  # agent-browser names its default session "default" for every caller, and
  # callers of one session navigate each other's page. One Codex process serves
  # many threads, so its thread comes before anything inherited from a parent.
  agent-browser = pkgs.writeShellApplication {
    name = "agent-browser";
    text = ''
      if [[ -z "''${AGENT_BROWSER_SESSION-}" ]]; then
        AGENT_BROWSER_SESSION="''${CODEX_THREAD_ID:-''${CLAUDE_CODE_SESSION_ID:-''${T3CODE_THREAD_ID:-''${AGENT_SCREEN_KEY:-default}}}}"
        export AGENT_BROWSER_SESSION="''${AGENT_BROWSER_SESSION//[^A-Za-z0-9_-]/-}"
      fi
      export AGENT_BROWSER_IDLE_TIMEOUT_MS="''${AGENT_BROWSER_IDLE_TIMEOUT_MS:-1200000}"
      # Nix pins the browser, so its release check has nothing to tell an agent.
      export AGENT_BROWSER_NO_VERSION_CHECK=1
      exec -a agent-browser ${pkgs.llm-agents.agent-browser}/bin/${program} "$@"
    '';
    runtimeEnv.AGENT_BROWSER_EXECUTABLE_PATH = lib.getExe pkgs.google-chrome;
  };
in
{
  config = lib.mkIf (config.dotfiles.agents.enable && config.dotfiles.agenticTooling.browser.enable) {
    home.packages = [ agent-browser ];
    dotfiles.agents.skills = import ./skills.nix { inherit pkgs perSystem; };
  };
}
