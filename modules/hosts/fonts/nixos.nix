# Fontconfig defaults. The Noto CJK fonts are in NixOS's default font set.
{ config, lib, ... }:
let
  cfg = config.dotfiles.fonts;

  # A weak binding, the default, would lose to NixOS's default fonts.
  preferForChinese = family: font: ''
    <match>
      <test name="lang" compare="contains">
        <string>zh</string>
      </test>
      <test name="family">
        <string>${family}</string>
      </test>
      <edit name="family" mode="prepend" binding="same">
        <string>${font}</string>
      </edit>
    </match>
  '';
in
{
  config = lib.mkIf (cfg.enable || cfg.rendering.enable) {
    fonts.enableDefaultPackages = lib.mkIf cfg.rendering.enable true;
    fonts.fontconfig = {
      defaultFonts =
        if cfg.enable then
          { monospace = [ "FiraCode Nerd Font" ]; }
        else
          # Chinese text without a language tag otherwise gets Korean glyphs.
          {
            sansSerif = [
              "DejaVu Sans"
              "Noto Sans CJK SC"
            ];
            serif = [
              "DejaVu Serif"
              "Noto Serif CJK SC"
            ];
            monospace = [
              "DejaVu Sans Mono"
              "Noto Sans Mono CJK SC"
            ];
          };

      localConf = ''
        <?xml version="1.0"?>
        <!DOCTYPE fontconfig SYSTEM "urn:fontconfig:fonts.dtd">
        <fontconfig>
        ${preferForChinese "sans-serif" "Noto Sans CJK SC"}
        ${preferForChinese "serif" "Noto Serif CJK SC"}
        ${preferForChinese "monospace" "Noto Sans CJK SC"}
        </fontconfig>
      '';
    };
  };
}
