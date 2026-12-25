# Ghostty terminal configuration
args@{
  pkgs,
  lib,
  config,
  ...
}:
let
  osConfig = args.osConfig or null;
  cfg = config.dotfiles.terminal;
  inherit (pkgs.stdenv.hostPlatform) isDarwin;
  style = import ./style.nix;
in
{
  config = lib.mkIf cfg.ghostty.enable (
    let
      ghostty-pkg = cfg.ghostty.package;
      macbookScreen = osConfig.dotfiles.hardware.display.macbookScreen or false;

      # Ghostty has no action to switch themes, and its built-in light/dark
      # selection follows the OS theme. Instead, the theme lives in a small
      # mutable file (theme.conf, included via `config-file`) that the
      # ghostty-toggle-theme script rewrites before asking Ghostty to reload
      # its config. A keybind types that command into the shell, giving a
      # keyboard-driven, OS-independent theme toggle.
      inherit (style) darkTheme lightTheme;
      themeFile = "${config.xdg.configHome}/ghostty/theme.conf";
      modeFile = "${config.xdg.configHome}/ghostty/mode.conf";
      nostalgiaModeFile = style.nostalgia.file config.xdg.stateHome;
      modernFont = style.font;
      nostalgiaFont = "Perfect DOS VGA 437 Nerd Font";

      reloadGhostty = ''
        if [ "$(uname)" = "Darwin" ]; then
          if ! osascript -e 'tell application "System Events" to tell (first process whose bundle identifier is "com.mitchellh.ghostty") to keystroke "," using {command down, shift down}' 2>/dev/null; then
            echo "press cmd+shift+, in Ghostty to apply the new mode" >&2
          fi
        else
          systemctl reload --user app-com.mitchellh.ghostty.service
        fi
      '';

      # Neovim's default socket is nvim.<pid>.<counter>, in XDG_RUNTIME_DIR or,
      # without one, as on macOS, in $TMPDIR/nvim.<user>/<random>.
      notifyNeovim = ''
        find "''${XDG_RUNTIME_DIR:-''${TMPDIR:-/tmp}/nvim.$(id -un)}" -maxdepth 2 -type s -name 'nvim.*.*' 2>/dev/null \
          | while IFS= read -r socket; do
              pid="''${socket##*/nvim.}"
              pid="''${pid%%.*}"
              if [[ "$pid" =~ ^[0-9]+$ ]]; then
                kill -${style.nostalgia.signal} "$pid" 2>/dev/null || true
              fi
            done
      '';

      # The nostalgia file switches Neovim's colors along with Ghostty's font.
      ghosttyMode =
        name: font: setState:
        pkgs.writeShellScriptBin "ghostty-${name}" ''
          mode_file="''${GHOSTTY_MODE_FILE:-${modeFile}}"
          state_file="''${NOSTALGIA_MODE_FILE:-${nostalgiaModeFile}}"

          mkdir -p "$(dirname "$mode_file")" "$(dirname "$state_file")"
          printf 'font-family = %s\n' "${font}" > "$mode_file"
          ${setState}
          echo "ghostty mode -> ${name}"

          ${reloadGhostty}
          ${notifyNeovim}
        '';
      ghostty-nostalgia = ghosttyMode "nostalgia" nostalgiaFont '': > "$state_file"'';
      ghostty-modern = ghosttyMode "modern" modernFont ''rm -f "$state_file"'';

      ghostty-toggle-theme = pkgs.writeShellScriptBin "ghostty-toggle-theme" ''
        theme_file="''${GHOSTTY_THEME_FILE:-${themeFile}}"
        dark="${darkTheme}"
        light="${lightTheme}"

        current=$(sed -n 's/^[[:space:]]*theme[[:space:]]*=[[:space:]]*//p' "$theme_file" 2>/dev/null | head -n1)
        if [ "$current" = "$dark" ]; then
          next="$light"
        else
          next="$dark"
        fi

        printf 'theme = %s\n' "$next" > "$theme_file"
        echo "ghostty theme -> $next"

        ${reloadGhostty}
      '';

    in
    {
      home.packages = [
        ghostty-modern
        ghostty-nostalgia
        ghostty-toggle-theme
      ];

      # Mutable includes keep runtime mode switches outside Home Manager's
      # immutable Ghostty config while preserving the selected mode on rebuild.
      home.activation.ghosttyMutableConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
        # A theme that is no longer one of the pair falls back to the dark one.
        if ! grep -qxF -e "theme = ${darkTheme}" -e "theme = ${lightTheme}" "${themeFile}" 2>/dev/null; then
          mkdir -p "$(dirname "${themeFile}")"
          echo "theme = ${darkTheme}" > "${themeFile}"
        fi
        if [ ! -f "${modeFile}" ]; then
          mkdir -p "$(dirname "${modeFile}")"
          echo "font-family = ${modernFont}" > "${modeFile}"
        fi
      '';

      xdg.configFile."ghostty/themes/${lightTheme}".source = ./themes + "/${lightTheme}";

      programs.ghostty = {
        enable = true;
        package = ghostty-pkg;
        systemd.enable = !isDarwin;

        settings = {
          config-file = [
            themeFile
            modeFile
          ];
          font-size = style.fontSize macbookScreen;
          background-opacity = style.opacity;
          background-blur = true;

          # Allow OSC 9 / OSC 777 sequences (emitted by tools like OpenCode over SSH)
          # to trigger desktop notifications in Ghostty.
          desktop-notifications = true;

          notify-on-command-finish = "unfocused";
          notify-on-command-finish-action = "bell,notify";

          keybind =
            lib.optionals (!isDarwin) [
              "ctrl+shift+zero=set_font_size:23"
              "ctrl+shift+r=reset"
              "ctrl+shift+e=write_screen_file:open"
              "ctrl+shift+arrow_down=jump_to_prompt:1"
              "ctrl+shift+arrow_up=jump_to_prompt:-1"
              "ctrl+alt+t=text:ghostty-toggle-theme\\n"
            ]
            ++ lib.optionals isDarwin [
              "alt+left=unbind"
              "alt+right=unbind"
              "cmd+shift+zero=set_font_size:23"
              "cmd+shift+r=reset"
              "cmd+shift+e=write_screen_file:open"
              "cmd+shift+arrow_down=jump_to_prompt:1"
              "cmd+shift+arrow_up=jump_to_prompt:-1"
              "cmd+shift+comma=reload_config"
              "cmd+shift+t=text:ghostty-toggle-theme\\n"
            ];
        }
        // lib.optionalAttrs isDarwin {
          macos-option-as-alt = true;
          window-decoration = "auto";
        }
        // lib.optionalAttrs (!isDarwin) {
          window-decoration = "none";
        };
      };
    }
  );
}
