# Hardware metadata shared by system and Home Manager modules.
# These are descriptive dotfiles options, not NixOS's hardware drivers.
{ config, lib, ... }:
let
  specs = import ../../../lib/gpu-options.nix { inherit lib; };
in
{
  options.dotfiles.hardware = {
    gpu = {
      # Platforms that pass a GPU through set it themselves.
      vendor = lib.mkOption (specs.vendor // { default = null; });
      videoEncoder = lib.mkOption (
        specs.videoEncoder
        // {
          default = config.dotfiles.hardware.gpu.vendor != null;
          defaultText = lib.literalExpression "config.dotfiles.hardware.gpu.vendor != null";
        }
      );
      libraryPath = lib.mkOption (specs.libraryPath // { default = [ ]; });
      environment = lib.mkOption (specs.environment // { default = { }; });
    };

    display = {
      macbookScreen = lib.mkEnableOption ''
        this machine is using a MacBook Retina panel, for which terminals and
        editors pick a font size
      '';

      dynamicIsland = lib.mkEnableOption ''
        this machine's built-in display has a Dynamic Island in place of a
        camera notch, as on the MacBook Pro with PROLED XDR Display
      '';
    };

    headless = lib.mkEnableOption ''
      this machine usually runs without a keyboard, pointing device, or
      display attached'';

    keyboards = lib.mkOption {
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            vendorId = lib.mkOption {
              type = lib.types.int;
              description = "USB or Bluetooth vendor ID.";
            };
            productId = lib.mkOption {
              type = lib.types.int;
              description = "USB or Bluetooth product ID.";
            };
            isPointingDevice = lib.mkOption {
              type = lib.types.bool;
              default = false;
              description = "Whether the device is also a pointing device.";
            };
          };
        }
      );
      default = [ ];
      description = "Physical keyboards consumed by tools such as Karabiner.";
    };

    monitors = lib.mkOption {
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            connector = lib.mkOption {
              type = lib.types.str;
              description = "Compositor output name, e.g. HDMI-A-1 or eDP-1.";
            };
            resolution = lib.mkOption {
              type = lib.types.nullOr (
                lib.types.submodule {
                  options = {
                    width = lib.mkOption {
                      type = lib.types.int;
                      description = "Horizontal resolution in pixels.";
                    };
                    height = lib.mkOption {
                      type = lib.types.int;
                      description = "Vertical resolution in pixels.";
                    };
                  };
                }
              );
              default = null;
              description = "Desired resolution; null lets the compositor choose.";
            };
            refreshRate = lib.mkOption {
              type = lib.types.nullOr lib.types.float;
              default = null;
              description = "Refresh rate in Hz; null chooses the highest available.";
            };
            scale = lib.mkOption {
              type = lib.types.nullOr lib.types.float;
              default = null;
              description = "Logical scale factor; null lets the compositor choose.";
            };
          };
        }
      );
      default = [ ];
      description = "Monitor declarations consumed by compositor configuration.";
    };
  };
}
