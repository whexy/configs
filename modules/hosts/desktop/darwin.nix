{ config, lib, ... }:
{
  config = lib.mkIf config.dotfiles.desktop.enable {
    system.defaults = {
      menuExtraClock.Show24Hour = true;
      dock = {
        autohide = true;
        mru-spaces = false;
        show-process-indicators = false;
        show-recents = false;
        static-only = true;
      };
      finder = {
        AppleShowAllExtensions = true;
        FXEnableExtensionChangeWarning = false;
        FXPreferredViewStyle = "Nlsv";
        FXDefaultSearchScope = "SCcf";
        ShowPathbar = true;
        _FXSortFoldersFirst = true;
        _FXSortFoldersFirstOnDesktop = true;
      };
      CustomUserPreferences = {
        "com.apple.desktopservices" = {
          DSDontWriteNetworkStores = true;
          DSDontWriteUSBStores = true;
        };
      };
      spaces.spans-displays = false;
      trackpad.TrackpadThreeFingerDrag = true;
    };
  };
}
