# Fontconfig defaults. The Noto CJK fonts are in NixOS's default font set.
{ config, lib, ... }:
let
  preferForChinese = family: font: ''
    <match>
      <test name="lang" compare="contains">
        <string>zh</string>
      </test>
      <test name="family">
        <string>${family}</string>
      </test>
      <edit name="family" mode="prepend">
        <string>${font}</string>
      </edit>
    </match>
  '';
in
{
  config = lib.mkIf config.dotfiles.fonts.enable {
    fonts.fontconfig = {
      defaultFonts.monospace = [ "FiraCode Nerd Font" ];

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
