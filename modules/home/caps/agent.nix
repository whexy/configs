# agent home cap preset. The homes of these machines follow the system cap
# through osConfig for the rest.
{ lib, ... }:
{
  dotfiles = {
    agents.launcher.missingCommandHint.enable = lib.mkDefault true;
    t3code.backup.enable = lib.mkDefault true;
    agenticTooling.rea.enable = lib.mkDefault true;
  };
}
