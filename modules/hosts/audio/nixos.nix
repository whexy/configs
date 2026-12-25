# Audio NixOS configuration: PipeWire with PulseAudio + ALSA compatibility
# shims and WirePlumber as the session manager. Required by the eww audio
# pill (pactl/wpctl) and by any desktop app that produces sound.
{ config, lib, ... }:
let
  cfg = config.dotfiles.audio;
in
{
  config = lib.mkIf cfg.enable {
    security.rtkit.enable = true;
    services.pipewire = {
      enable = true;
      alsa.enable = true;
      alsa.support32Bit = true;
      pulse.enable = true;
      wireplumber.extraConfig."51-bluez-headphones" = {
        "monitor.bluez.properties"."bluez5.roles" = [
          "a2dp_source"
          "hsp_ag"
          "hfp_ag"
        ];
        "monitor.bluez.rules" = [
          {
            matches = [ { "device.name" = "~bluez_card.*"; } ];
            actions.update-props."bluez5.auto-connect" = [
              "a2dp_source"
              "hsp_ag"
              "hfp_ag"
            ];
          }
        ];
      };
    };
  };
}
