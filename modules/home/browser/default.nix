# Browser group: desktop browsers.
#
# Integrated homes follow the system browser group, which installs Firefox
# as a Homebrew cask on macOS; standalone homes set the automation switch.
args@{
  config,
  lib,
  pkgs,
  ...
}:
let
  osConfig = args.osConfig or null;
  cfg = config.dotfiles.browser.firefox;
  systemFirefox = osConfig.dotfiles.browser.firefox or null;
in
{
  options.dotfiles.browser = {
    firefox.automation = {
      enable = lib.mkOption {
        type = lib.types.bool;
        default = systemFirefox.automation.enable or false;
        defaultText = lib.literalExpression "osConfig.dotfiles.browser.firefox.automation.enable, or false without osConfig";
        description = "Whether to enable Firefox as a headless automation target for agents.";
      };
      mcp.enable = lib.mkEnableOption "Mozilla's Firefox DevTools MCP server for every agent, driving this browser";
    };
  };

  imports = [
    ./automation.nix
    ./firefox-devtools-mcp.nix
    ./firefox.nix
  ];

  config.assertions =
    lib.optional (osConfig != null && pkgs.stdenv.hostPlatform.isDarwin && cfg.automation.enable)
      {
        assertion = systemFirefox.enable || systemFirefox.automation.enable;
        message = "On macOS, Firefox is the Homebrew cask the system browser group installs; enable it with the system's dotfiles.browser.firefox options.";
      };
}
