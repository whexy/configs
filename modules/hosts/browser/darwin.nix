# Browser Darwin configuration: Firefox via Homebrew cask (properly signed
# for 1Password integration; the home module only manages the profile).
#
# The cask also serves headless automation, so a Mac holds one Firefox.
{ config, lib, ... }:
let
  cfg = config.dotfiles.browser;
in
{
  config = {
    homebrew.casks = lib.optionals (cfg.firefox.enable || cfg.firefox.automation.enable) [ "firefox" ];
  };
}
