# Fonts group: desktop fonts, fonts for rendering without a desktop, and
# fontconfig defaults.
{
  config,
  lib,
  perSystem,
  pkgs,
  ...
}:
{
  options.dotfiles.fonts = {
    enable = lib.mkEnableOption "desktop fonts (Nerd Fonts, and on NixOS the fallback for Chinese)";
    rendering.enable = lib.mkEnableOption "fonts for headless browsers and image tools: Latin, monospace, CJK and emoji; only has an effect on NixOS";
  };

  config = lib.mkIf config.dotfiles.fonts.enable {
    fonts.packages = [
      perSystem.self.perfect-dos-vga-437-nerd-font
      pkgs.nerd-fonts.fira-code
      pkgs.nerd-fonts.jetbrains-mono
    ];
  };
}
