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
    ++ lib.optional tailnetOnly "A port you open is reachable from the tailnet, not from other networks or from containers here. Ask me before you open one wider."
    ++ lib.optional virtualization.docker.enable (
      if virtualization.docker.publishAddress == null then
        "`docker run -p` goes past the firewall, to every network of this machine. Write `-p 127.0.0.1:<port>:<port>`."
      else
        "`docker run -p` publishes on ${virtualization.docker.publishAddress}. Do not name another address: that goes past the firewall."
    )
    ++ [
      (
        if container then
          "The server blocks user namespaces here, so of all browsers only T3 Code's has a working sandbox. Check pages with it; use `--no-sandbox` elsewhere only for pages you wrote."
        else
          "Browser and Electron sandboxes work. Do not add `--no-sandbox`."
      )
      (
        "Clone repositories into `${cfg.repositories}` and keep large builds in the worktree."
        + lib.optionalString storage.tmpAging.enable " Large temporary files go to `/tmp`, which loses what nobody used for 10 days; nothing cleans `~/.cache` or `~/.t3/scratch`."
      )
    ]
    ++ lib.optional power.hardwareWatchdog.enable "After a crash or a freeze the machine restarts by itself. What you had running does not."
    ++ lib.optional (!hasBackup) "This machine makes no backup of anything. Push what must survive."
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
