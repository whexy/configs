# Keyboard group: system-level remappers, input methods, dictation and key
# repeat.
# The home keyboard group configures Karabiner and fcitx5 where these are on.
{ lib, ... }:
{
  options.dotfiles.keyboard = {
    kanata.enable = lib.mkEnableOption "kanata keyboard remapper (Linux)";
    fcitx5.enable = lib.mkEnableOption "fcitx5 input method framework (Linux)";
    dictation.enable = lib.mkEnableOption ''
      dictation on a tap of the right Super key in fcitx5, through
      wetype-asr: the Linux counterpart of WeType for macOS on the right
      Option key. Needs kanata, which turns the tap into the addon's key
      (Linux)'';
    repeat.enable = lib.mkEnableOption "fast key repeat in place of the press-and-hold accent menu (macOS)";
    karabiner.enable = lib.mkEnableOption "the Karabiner-Elements app (macOS)";
  };
}
