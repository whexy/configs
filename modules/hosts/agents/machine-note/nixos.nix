# The note every agent on this host starts with. Each line follows from the
# option it describes, so it cannot claim what the host lacks.
{ config, lib, ... }:
let
  cfg = config.dotfiles.agents.machineNote;
  inherit (config.dotfiles)
    autoUpgrade
    host
    monitoring
    platform
    power
    security
    storage
    virtualization
    ;
  container = platform.incusContainer.enable;
  kind =
    if container then
      "container on a server it shares with other machines"
    else if platform.wsl.enable then
      "WSL guest"
    else if platform.qemuGuest.enable || platform.incusVm.enable then
      "virtual machine"
    else
      "physical machine";
  tailnetOnly =
    config.networking.firewall.enable
    && lib.subtractLists [ "lo" ] config.networking.firewall.trustedInterfaces == [ "tailscale0" ];
  hasBackup = config.services.restic.backups != { } || config.services.borgbackup.jobs != { };

  lines =
    lib.optional security.passwordlessSudo.enable "`sudo` needs no password. Use it to look, and for changes that may be lost at the next restart: `systemctl edit --runtime`, `sysctl -w`."
    ++ [
      (
        "Lasting changes go into the flake github.com/whexy/dotfiles (`hosts/${host.hostName}`): `/etc` is generated from it, and edits there are lost."
        + lib.optionalString autoUpgrade.enable " This machine switches to each push to its master by itself, which can restart T3 Code."
      )
    ]
    ++ lib.optional tailnetOnly (
      "A port you open is reachable from the tailnet, not from other networks. "
      + (
        if virtualization.containerFirewall.hostPorts.enable then
          "Containers here reach it from 1024 up, unless it listens on 127.0.0.1 alone. "
        else
          "Containers here do not reach it. "
      )
      + "Ask me before you open one wider."
    )
    ++ lib.optional virtualization.docker.enable (
      if virtualization.containerFirewall.publishedPorts.enable then
        "A port published with `docker run -p` is reachable from this machine and the tailnet, not from other networks."
      else
        "`docker run -p` goes past the firewall, to every network of this machine. Write `-p 127.0.0.1:<port>:<port>`."
    )
    ++ [
      (
        if container then
          "The server blocks user namespaces here, except for the browsers in T3 Code, nixpkgs, `~/.cache/ms-playwright` and `node_modules/electron`. Their sandboxes work, so do not add `--no-sandbox`; a browser anywhere else fails to start."
        else
          "Browser and Electron sandboxes work. Do not add `--no-sandbox`."
      )
      (
        "Clone repositories into `${cfg.repositories}` and keep large builds in the worktree."
        + lib.optionalString storage.tmpAging.enable " Large temporary files go to `/tmp`, which loses what nobody used for 10 days; nothing cleans `~/.cache` or `~/.t3/scratch`."
      )
    ]
    ++ lib.optional power.hardwareWatchdog.enable "After a crash or a freeze the machine restarts by itself. What you had running does not."
    ++ lib.optional storage.homeSnapshots.enable "`/home/.snapshots` holds `/home` as it was at each hour of the last day. Copy a lost file back from there."
    ++ lib.optional (!hasBackup) "No backup leaves this machine. Push what must survive."
    ++ cfg.extraLines
    ++ lib.optional monitoring.checkMachine.enable "If the machine itself misbehaves, or a command dies with exit code 137 or 143, run `check-machine` and read `/etc/${monitoring.checkMachine.knownProblems}` before you debug it. `~/.knowledge/github.com/whexy/dotfiles/overview.md` lists more."
    ++ [
      "If this machine cost you time or made the result worse, say so in your answer, with what it lacked."
    ];
in
{
  config = lib.mkIf cfg.enable {
    dotfiles.agents.machineNote.text = ''
      # This machine: ${host.hostName}

      NixOS ${config.system.nixos.release}, a ${kind}.

      ${lib.concatMapStringsSep "\n" (line: "- ${line}") lines}
    '';
  };
}
