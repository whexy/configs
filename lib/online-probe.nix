# Shell that defines `online`, which succeeds when any of the addresses answers
# a ping. Its users need iputils on PATH.
lib: targets: ''
  online() {
    local target
    for target in ${lib.escapeShellArgs targets}; do
      if ping -n -q -c 1 -W 5 "$target" >/dev/null 2>&1; then
        return 0
      fi
    done
    return 1
  }
''
