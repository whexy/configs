# unkernel guest platform: a Linux kernel compiled to WebAssembly, which runs
# this host's aarch64 user space in a browser tab or under Node.
{ lib, ... }:
{
  options.dotfiles.platform.unkernel = {
    enable = lib.mkEnableOption "the unkernel guest platform, whose base system mounts this host's image under an overlay root and runs its init";
    wayland.enable = lib.mkEnableOption "running Wayland applications as browser tabs through the wland relay";
    apps = lib.mkOption {
      type = lib.types.listOf (
        lib.types.submodule {
          options = {
            name = lib.mkOption { type = lib.types.str; };
            command = lib.mkOption { type = lib.types.listOf lib.types.str; };
            wayland = lib.mkEnableOption "launching the application as a Wayland window";
          };
        }
      );
      default = [ ];
      description = "Applications offered by the browser launcher.";
    };
    snapshot.freshUnits = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      description = ''
        Units stopped, with their state and cache cleaned, before the
        launcher saves the booted machine, and started in each machine the
        page resumes from it, so that no two tabs share what they generate.
      '';
    };
  };
}
