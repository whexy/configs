{ lib, ... }:
{
  options.dotfiles.tooling = {
    docs.enable = lib.mkEnableOption "developer documentation (man pages for syscalls & libc, sections 2 and 3)";
    xcodes.enable = lib.mkEnableOption "the Xcodes app for installing and switching Xcode versions (macOS)";
  };
}
