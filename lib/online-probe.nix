# Shell that defines `online`, which succeeds when any of the addresses answers
# a ping, or HTTPS on a network that filters pings. Its users need iputils and
# curl on PATH. Each address needs a certificate naming it, as the public
# resolvers' have, so that a captive portal does not count.
lib: targets: ''
  online() {
    local target
    for target in ${lib.escapeShellArgs targets}; do
      if ping -n -q -c 1 -W 5 "$target" >/dev/null 2>&1; then
        return 0
      fi
    done
    for target in ${lib.escapeShellArgs targets}; do
      if curl -s -o /dev/null --max-time 5 "https://$target/"; then
        return 0
      fi
    done
    return 1
  }
''
