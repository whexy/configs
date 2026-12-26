# Known problems of the agent machines

Each was seen on one of these machines. Run its check before you apply its fix:
the same symptom can have another cause. Ask the owner before a fix that
deletes data, restarts something shared or changes the configuration. When you
find a new one, tell the owner, and save it with the `knowledge` skill in the
same four parts.

## Commands and jobs

### A command or background job dies with exit code 143 or 137

- Check, for a restart of T3 Code:
  `journalctl --user -u t3code -n 200 | grep -E 'Stopp|Started'`
- Check, for a machine out of memory:
  `journalctl -u earlyoom --since -1h | grep 'to process'`
- Check, for the job's own limit:
  `journalctl _TRANSPORT=kernel --since -1h | grep 'out of memory'`
- Fix: after a restart, start long work again as its own `systemd-run --user`
  unit. After a memory kill, use fewer workers, or raise the job's limit if
  `free -h` has room.
- Still open: in a container the kernel log is not visible. There,
  `cat /sys/fs/cgroup/memory.events` only counts the kills.

### Commands hang, and `kill -9` does not end them

- Check: `ps -eo pid,stat,wchan:30,comm | awk '$2 ~ /D/'` lists tasks that wait
  for the disk; `journalctl -k --grep 'blocked for more than'` names old ones.
- Fix: stop whatever writes heavily, and wait. A restart of the machine is the
  owner's decision.

### A redirect prints what it should hide

- Check: `echo "${BASH_VERSION:-zsh}"` prints `zsh`. There,
  `cmd 2>&1 >/dev/null | next` also passes on the normal output.
- Fix: run it with `bash -c`, or send it to another host with `bash -s`.

## Network

### SSH says "Host key verification failed" for a full name

- Check: `ssh-keygen -F <host>` finds a key, and
  `ssh-keygen -F <host>.at-basking.ts.net` does not.
- Fix: use the short name. Do not turn the check off.

### A container cannot reach a port on its host

- Check: the same address answers from the host itself, and times out from the
  container. The firewall drops it.
- Fix: run both in one Docker network, or start the container with
  `--network host`.

### Others can reach a container's port although the firewall is on

- Check: `docker ps --format '{{.Names}} {{.Ports}}'` shows `0.0.0.0:`. Docker
  forwards past the firewall.
- Fix: publish it as `-p 127.0.0.1:<port>:<port>`.

## Browser

### Chromium stops with a sandbox error in a container

- Check: `unshare -Ur true` fails with "Permission denied", and
  `systemd-detect-virt` prints `lxc`. The server allows user namespaces only to
  programs with an AppArmor profile.
- Fix: use T3 Code's browser, which has one.
- Still open: Playwright's and Electron's own Chromium have no working sandbox
  there.
