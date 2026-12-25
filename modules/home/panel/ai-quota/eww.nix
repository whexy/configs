# Eww quota capsules (Linux).
#
# One poll fetches every provider. Compact Material 3 capsules show all quota
# windows as stacked tracks; clicking a capsule toggles the shared detail app.
{
  config,
  lib,
  perSystem,
  pkgs,
  ...
}:
let
  cfg = config.dotfiles.panel;
  aiQuotaPackage = perSystem.self.ai-quota-popup;

  inherit (aiQuotaPackage)
    accents
    apiUrl
    summaryFilter
    updateInterval
    ;
  providers = lib.filter (p: lib.elem p.name cfg.aiQuota.providers) aiQuotaPackage.providers;

  curl = lib.getExe pkgs.curl;
  jq = lib.getExe pkgs.jq;
  aiQuotaPopup = lib.getExe aiQuotaPackage;

  enabled = cfg.renderer == "eww" && cfg.aiQuota.enable;

  # summary.jq is a whole program over $provider and $ARGS, so it nests as a
  # function body and one jq run summarizes every provider.
  quotaFilter = pkgs.writeText "eww-ai-quota.jq" ''
    def summary($provider; $ARGS):
    ${builtins.readFile summaryFilter}
    ;
    . as $quota
    | [
        $ARGS.positional[]
        | split(":") as [$provider, $accent]
        | {($provider): ($quota | summary($provider; {named: {accent: $accent}}))}
      ]
    | add
  '';

  providerArgs = lib.concatMapStringsSep " " (
    p: lib.escapeShellArg "${p.name}:${p.accent.name}"
  ) providers;

  # Eww keeps the last value when the script fails, and logs why.
  quotaScript = pkgs.writeShellScript "eww-ai-quota" ''
    set -o pipefail
    ${curl} -fsS --max-time 10 ${lib.escapeShellArg apiUrl} |
      ${jq} -c -f ${quotaFilter} --args ${providerArgs}
  '';

  # Windows further from binding are drawn in fainter tones of the accent.
  trackRules = lib.concatMapAttrsStringSep "\n" (name: hex: ''
    .quota-track.${name} progress { background-color: ${hex}; }
    .quota-track.${name}Dim progress { background-color: rgba(${hex}, 0.7); }
    .quota-track.${name}Faint progress { background-color: rgba(${hex}, 0.45); }
  '') accents;

  providerDef = p: ''
    (defwidget ai-quota-${p.name} []
      (eventbox :cursor "pointer" :timeout "1s"
        :onclick "${aiQuotaPopup} --toggle ${p.name}"
        (box :space-evenly false
          :class "pill quota"
          :visible {jq(AI_QUOTA, ".\"${p.name}\".present")}
          (image :class "quota-icon" :path "${p.logo}"
            :image-width 16 :image-height 16 :preserve-aspect-ratio true)
          (box :class {"quota-tracks cols-"
              + jq(AI_QUOTA, ".\"${p.name}\".columns | length")}
            :orientation "h" :spacing 2
            :width 58 :space-evenly true :valign "center"
            (for column in {jq(AI_QUOTA, ".\"${p.name}\".columns // []")}
              (box :orientation "v" :spacing 2 :space-evenly false
                (for meter in {column.meters}
                  (progress :class {"quota-track " + (meter?.color ?: "missing")}
                    :orientation "h" :value {meter?.remaining ?: 0}))))))))
  '';
in
{
  config = lib.mkIf enabled {
    home.packages = [ aiQuotaPackage ];

    dotfiles.panel.eww = {
      defs = ''
        (defpoll AI_QUOTA :interval "${toString updateInterval}s"
          :initial '${
            builtins.toJSON (
              lib.genAttrs (map (p: p.name) providers) (_: {
                present = false;
              })
            )
          }'
          "${quotaScript}")
      ''
      + lib.concatMapStringsSep "\n" providerDef providers;

      left = lib.mkAfter (map (p: "ai-quota-${p.name}") providers);

      styles = ''
        // Material 3 compact status capsules. Each native progress bar is one
        // quota window; longer windows use lower-emphasis accent tones.
        .quota {
          color: $on-surface;
          padding: 2px 9px;
          transition: background-color 150ms ease;
        }

        .quota:hover {
          background-color: $surface-container-highest;
        }

        .quota-icon {
          margin-right: 8px;
        }

        .quota-tracks {
          min-width: 58px;
        }

        .quota-track,
        .quota-track trough {
          min-width: 0;
        }

        // GtkProgressBar carries a large intrinsic minimum width, so the pill
        // would otherwise grow with each account column. Divide the 58px track
        // area by the column count to keep every pill the same width.
        .quota-tracks.cols-1 .quota-track,
        .quota-tracks.cols-1 .quota-track trough {
          min-width: 58px;
        }

        .quota-tracks.cols-2 .quota-track,
        .quota-tracks.cols-2 .quota-track trough {
          min-width: 28px;
        }

        .quota-tracks.cols-3 .quota-track,
        .quota-tracks.cols-3 .quota-track trough {
          min-width: 18px;
        }

        .quota-track trough {
          min-height: 3px;
          border-radius: 2px;
          background-color: rgba(202, 196, 208, 0.18);
        }

        .quota-track progress {
          min-width: 0;
          min-height: 3px;
          border-radius: 2px;
        }

        .quota-track.missing { opacity: 0; }

        ${trackRules}
      '';
    };
  };
}
