# Provide a tailscale-wsl package whose `tailscale` command is the Windows
# client's CLI. WSL shares the Windows host's network stack, so the node is
# owned by Windows and a Linux-side tailscaled would only add a second one.
#
# Note: this is a SEPARATE package (tailscale-wsl), not an override of
# `tailscale`, so the real package stays available for anything that needs the
# daemon or its NixOS module.
_final: prev: {
  tailscale-wsl = prev.writeShellScriptBin "tailscale" ''
    set -euo pipefail
    source ${../lib/wsl-interop.bash}

    find_tailscale() {
      local found program_files
      # The Windows installer adds its directory to the system PATH.
      found=$(win_which tailscale.exe) || true
      if [[ ! -x $found ]] && program_files=$(win_env_path ProgramFiles); then
        found=$program_files/Tailscale/tailscale.exe
      fi
      echo "$found"
    }
    win_exec tailscale Tailscale tailscale.tailscale find_tailscale "$@"
  '';
}
