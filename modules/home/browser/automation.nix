# Firefox as an automation target (headless browser control for agents),
# independent of the profile-managed desktop browser in firefox.nix.
#
# Automation never touches the user's real profile: firefox-devtools-mcp runs
# Firefox under its own dedicated profile, so only the binary is needed here.
{
  config,
  lib,
  pkgs,
  ...
}:
{
  config = lib.mkIf config.dotfiles.browser.firefox.automation.enable {
    # When the desktop browser is enabled, programs.firefox already puts
    # Firefox on PATH; installing it twice would collide on bin/firefox.
    home.packages = lib.optional (
      !pkgs.stdenv.hostPlatform.isDarwin && !config.programs.firefox.enable
    ) pkgs.firefox;
  };
}
