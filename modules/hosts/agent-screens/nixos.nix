{
  config,
  lib,
  pkgs,
  perSystem,
  ...
}:
{
  config = lib.mkIf config.dotfiles.agentScreens.enable {
    # Mesa draws in software where there is no GPU; without it, X servers have
    # no GLX and programs that need OpenGL do not start.
    hardware.graphics.enable = true;

    dotfiles.monitoring.checkMachine.extraChecks.screens = {
      title = "agent screens";
      command = [
        (lib.getExe perSystem.self.agent-screen)
        "check"
      ];
    };

    # Where Playwright's `chrome` channel and other tools look for Chrome.
    systemd.tmpfiles.rules = [
      "L+ /opt/google/chrome/chrome - - - - ${lib.getExe pkgs.google-chrome}"
    ];
  };
}
