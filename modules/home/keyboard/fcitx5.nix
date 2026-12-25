# Fcitx5 input method configuration (Linux)
args@{ lib, ... }:
{
  config = lib.mkIf (args.osConfig.dotfiles.keyboard.fcitx5.enable or false) {
    # Rime configuration: use Xiaohe Shuangpin (flypy) with rime-ice
    xdg.dataFile."fcitx5/rime/default.custom.yaml".text = ''
      patch:
        __include: rime_ice_suggestion:/

        schema_list:
          - schema: double_pinyin_flypy
    '';

    # Fcitx5 global config: use Hangul key to toggle input methods.
    # Kanata emits Hangul (evdev 122) on CapsLock tap, so CapsLock = switch IM
    # (modules/hosts/keyboard/nixos.nix).
    xdg.configFile."fcitx5/config".text = ''
      [Hotkey/TriggerKeys]
      0=Hangul
    '';
  };
}
