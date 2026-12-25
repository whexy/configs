# Override 1password-cli to use Windows op.exe in WSL
# Dynamically locates op.exe via WinGet or PATH, with caching for performance
_final: prev: {
  _1password-cli = prev.writeShellScriptBin "op" ''
    set -euo pipefail
    source ${../lib/wsl-interop.bash}

    find_op() {
      local appdata found=
      # WinGet, the usual install.
      if appdata=$(win_env_path LOCALAPPDATA); then
        found=$(find "$appdata/Microsoft/WinGet/Packages" -maxdepth 2 -name op.exe -type f 2>/dev/null | head -1) || true
      fi
      if [[ -x $found ]]; then
        echo "$found"
      else
        win_which op.exe
      fi
    }
    win_exec op "1Password CLI" AgileBits.1Password.CLI find_op "$@"
  '';
}
