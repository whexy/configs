# Vicinae: native command palette (app search, clipboard history, emoji,
# calculator, window switcher) replacing the fuzzel launcher and the
# cliphist clipboard picker.
#
# The daemon holds the search index and the clipboard history, so it runs as a
# session service; the niri binds in wm/niri.nix only send IPC commands to it.
args@{
  config,
  inputs,
  lib,
  pkgs,
  ...
}:
let
  osConfig = args.osConfig or null;
  cfg = config.dotfiles.launcher;
  inputServerEnabled = osConfig.dotfiles.launcher.inputServer.enable or false;
  storeExtensions = inputs.vicinae-extensions.packages.${pkgs.stdenv.hostPlatform.system};
in
{
  config = lib.mkIf (cfg.vicinae.enable && pkgs.stdenv.hostPlatform.isLinux) {
    programs.vicinae = {
      enable = true;
      systemd = {
        enable = true;
        target = "graphical-session.target";
      };

      settings = {
        # Theme ids are the file stems of the .toml themes bundled in the
        # package's share/vicinae/themes, found through XDG_DATA_DIRS, and of
        # the ones declared below. Dracula matches the waybar and mako palettes.
        theme = {
          dark.name = "dracula";
          light.name = "alucard";
        };

        # Root search only lists apps, commands and clipboard entries. The
        # file index is still reachable through the dedicated file search
        # command, without paying for an index query on every keystroke.
        search_files_in_root = false;
      };

      # Dracula's official light variant, which Vicinae does not bundle.
      # Colors: https://draculatheme.com/spec
      themes.alucard = {
        meta = {
          version = 1;
          name = "Alucard";
          description = "The light variant of Dracula";
          variant = "light";
        };
        colors = {
          core = {
            background = "#FFFBEB";
            foreground = "#1F1F1F";
            secondary_background = "#EFEDDC";
            border = "#CECCC0";
            accent = "#036A96";
          };
          accents = {
            blue = "#036A96";
            green = "#14710A";
            magenta = "#A3144D";
            orange = "#A34D14";
            purple = "#644AC9";
            red = "#CB3A2A";
            yellow = "#846E15";
            cyan = "#036A96";
          };
          list.item.selection = {
            background = "#CFCFDE";
            secondary_background = "#DEDCCF";
          };
          grid.item.background = "#ECE9DF";
        };
      };

      extensions = [
        storeExtensions.niri
        storeExtensions.nix
      ];
    };

    # The system volume commands shell out to pactl, which PipeWire's pulse
    # shim serves.
    home.packages = [ pkgs.pulseaudio ];

    # The daemon otherwise looks for the helper next to its own binary, where
    # it has no capabilities. Point it at the setcap wrapper that the system
    # launcher group installs.
    systemd.user.services.vicinae.Service.Environment = lib.mkIf inputServerEnabled [
      "VICINAE_INPUT_SERVER_BIN=/run/wrappers/bin/vicinae-input-server"
    ];
  };
}
