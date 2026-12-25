args@{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.snipaste;
  inherit (lib) types;
  configFile = "${config.home.homeDirectory}/.snipaste/config.ini";
  narrowNoBreakSpace = builtins.fromJSON ''" "'';

  # Qt's INI format quotes a string that holds a list separator, a comment
  # or an outer space.
  qtValue =
    value:
    if builtins.isBool value then
      lib.boolToString value
    else if builtins.isInt value then
      toString value
    else if builtins.match ''(.*[,;="\\].*|[[:space:]].*|.*[[:space:]])'' value != null then
      ''"${lib.escape [ "\\" "\"" ] value}"''
    else
      value;

  settingsFile = pkgs.writeText "snipaste-settings.json" (
    builtins.toJSON (lib.mapAttrs (_: lib.mapAttrs (_: qtValue)) cfg.settings)
  );
  merge = "${pkgs.python3.interpreter} -I ${./merge-ini.py}";
in
{
  options.dotfiles.snipaste = {
    enable = lib.mkOption {
      type = lib.types.bool;
      default = args.osConfig.dotfiles.snipaste.enable or false;
      defaultText = lib.literalExpression "osConfig.dotfiles.snipaste.enable or false";
      description = "Whether to enable Snipaste's settings (macOS).";
    };
    settings = lib.mkOption {
      type = types.attrsOf (
        types.attrsOf (
          types.oneOf [
            types.bool
            types.int
            types.str
          ]
        )
      );
      default = { };
      description = ''
        Keys to set in Snipaste's config.ini, by section. Keys not named here
        keep the value Snipaste stores.
      '';
    };
  };

  config = lib.mkIf (cfg.enable && pkgs.stdenv.hostPlatform.isDarwin) {
    dotfiles.snipaste.settings = lib.mapAttrs (_: lib.mapAttrs (_: lib.mkDefault)) {
      # Hyper+A, as Snipaste's hotkey editor records it: Qt's code for A with
      # all four modifiers, then the modifiers alone.
      Hotkey.snip = "503316545, 503316480";
      # Enter quick-saves the snip: Snipaste's output flag for Quick Save
      # (copying is 4, pinning 16).
      Snip.enter_key_output = 512;
      # Named as macOS names a screenshot in en_US, e.g.
      # "Screenshot 2026-11-28 at 9.08.55 PM.png" with a narrow no-break
      # space before PM.
      Output.quick_save_path = "${config.home.homeDirectory}/Downloads/Screenshot $yyyy-MM-dd 'at' h.mm.ss${narrowNoBreakSpace}AP$.png";
    };

    # Snipaste reads config.ini only when it starts, so a running Snipaste
    # quits before the file changes and starts again after.
    home.activation.snipasteConfig = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      snipasteConfig=${lib.escapeShellArg configFile}
      if ! ${merge} --check "$snipasteConfig" ${settingsFile}; then
        snipasteRunning=
        if /usr/bin/pgrep -qx Snipaste; then
          snipasteRunning=1
          run /Applications/Snipaste.app/Contents/MacOS/Snipaste exit
          if [[ ! -v DRY_RUN ]]; then
            for _ in $(seq 50); do
              /usr/bin/pgrep -qx Snipaste || break
              sleep 0.2
            done
          fi
        fi
        if [[ -n $snipasteRunning && ! -v DRY_RUN ]] && /usr/bin/pgrep -qx Snipaste; then
          warnEcho "Snipaste did not quit; the next activation retries its settings"
        else
          run ${merge} "$snipasteConfig" ${settingsFile}
          if [[ -n $snipasteRunning ]]; then
            run /usr/bin/open -g -a Snipaste \
              || warnEcho "Snipaste did not start again; open it to load its new settings"
          fi
        fi
      fi
    '';
  };
}
