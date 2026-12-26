# Activation group: how much work a switch repeats.
{ lib, ... }:
{
  options.dotfiles.activation = {
    skipUnchanged.enable = lib.mkOption {
      type = lib.types.bool;
      default = true;
      description = ''
        Whether a switch skips the slow activation steps that have not changed
        since they last succeeded. A setting changed by hand then lasts until
        its step changes, macOS is updated, or the step is a week old (a day
        for Homebrew, whose updates come with it). To run every step on the
        next switch, delete /var/db/dotfiles-activation. Only has an effect on
        Darwin.
      '';
    };
  };
}
