{ lib, ... }:
{
  config = lib.mkMerge [
    # Every Mac nix-darwin runs on here is Apple silicon.
    { dotfiles.hardware.gpu.vendor = lib.mkDefault "apple"; }

    # Auto-hide the macOS menu bar to free the top of the screen for
    # SketchyBar. Modern macOS needs both keys for "always hide";
    # the change only takes effect after logout/reboot (SystemUIServer does
    # not reload it live). AppleMenuBarVisibleInFullscreen is not a declared
    # nix-darwin option, so it goes through CustomUserPreferences.
    {
      system.defaults = {
        NSGlobalDomain._HIHideMenuBar = true;
        CustomUserPreferences.NSGlobalDomain.AppleMenuBarVisibleInFullscreen = false;
      };
    }
  ];
}
