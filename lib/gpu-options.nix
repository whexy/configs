# What the system and Home Manager both declare for dotfiles.hardware.gpu;
# each adds its own defaults.
{ lib }:
{
  vendor = {
    type = lib.types.nullOr (
      lib.types.enum [
        "amd"
        "apple"
        "nvidia"
      ]
    );
    description = "The vendor of the GPU that programs here draw and encode video on; null on a machine without one.";
  };
  videoEncoder = {
    type = lib.types.bool;
    description = "Whether that GPU has a hardware video encoder; NVIDIA's A100 has none.";
  };
  libraryPath = {
    type = lib.types.listOf lib.types.str;
    description = "Library directories a Nix program needs on LD_LIBRARY_PATH to reach the GPU's driver, where the driver is not built by Nix.";
  };
  environment = {
    type = lib.types.attrsOf lib.types.str;
    description = "Variables that steer a program onto that GPU, where the driver would otherwise pick another one.";
  };
}
