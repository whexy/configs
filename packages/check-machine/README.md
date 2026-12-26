# check-machine

Tells whether a machine is ready for coding agents: what it is, then one line
per check with the consequence and the fix of what is wrong. It changes nothing.
`check-machine --help` lists its options.

`dotfiles.monitoring.checkMachine`, which the `agent` cap turns on, installs it
with three things around it:

- `/etc/check-machine.json` says what the host should have, written from its
  configuration. On a host without it, the checks that need it say `unknown`.
- `check-machine.timer`, a user unit, saves a result in
  `~/.cache/check-machine` every hour.
- Every harness runs `check-machine --notice` when a session starts
  (`dotfiles.agents.sessionStartCommand`). It only reads that result, and
  prints one line when something is wrong that the owner has not been told.
  `check-machine --told` records that they were; a new event, a worse status
  or a problem that comes back is news again.

## Add a check

A feature adds its own in its gate, and `modules/hosts/monitoring/default.nix`
describes what the command prints:

```nix
dotfiles.monitoring.checkMachine.extraChecks.screens = {
  title = "agent screens";
  command = [ (lib.getExe package) "check" ];
};
```

A check of the machine itself is a function in `check_machine.py`. It raises
`Unknown` when it cannot find out, and never returns `ok` for that. A user
service, plain SSH and an agent's shell all run it, so it may not prompt, and
it must leave the user's browser profiles and a stopped Docker alone.
