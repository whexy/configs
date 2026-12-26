# Browser Darwin configuration: Firefox via Homebrew cask (properly signed
# for 1Password integration; the home module only manages the profile).
{ config, lib, ... }:
{
  config = {
    homebrew.casks = lib.optional config.dotfiles.browser.firefox.enable "firefox";
  };
}
