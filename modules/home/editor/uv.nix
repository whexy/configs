# uv would otherwise take the Python from nixpkgs when it has none of its own.
# On Linux that Python cannot load prebuilt wheels: it does not start through
# nix-ld, so their libraries (libz, libstdc++) are missing. uv downloads its own
# Python on first use. A project, a variable or --python can still name another.
{ config, lib, ... }:
{
  config = lib.mkIf config.dotfiles.editor.python.enable {
    xdg.configFile."uv/uv.toml".text = ''
      python-preference = "only-managed"
    '';
  };
}
