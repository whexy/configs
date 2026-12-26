# A standalone home on a server that other admins have root on and that stays
# off the tailnet. Imported beside `standalone`; the home sets
# `dotfiles.tunnels.hostName`, which names its relay and Rex nodes too.
{ config, ... }:
let
  inherit (config.dotfiles.tunnels) hostName;
in
{
  dotfiles = {
    # The other admins could read what it decrypts, so it gets none of the dev
    # cap's account credentials (secrets/secrets.nix's devUsers) and no
    # cluster's kubeconfig. Its GitHub login is its own, from `gh auth login`.
    vcs.gh.token.enable = false;
    tooling = {
      appStoreConnect.enable = false;
      aws.enable = false;
      cloudflare.apiToken.enable = false;
      clustersWorkKey.enable = false;
      kube.enable = false;
      woodpecker.enable = false;
    };
    # The system's sshd stays as the other admins run it.
    ssh.userServer = {
      enable = true;
      inherit hostName;
    };
    # Its agents reach the tailnet gateways through this user's own relay, and
    # ssh reaches the server through the relay too.
    tailnetRelay = {
      enable = true;
      hostName = "${hostName}-relay";
      serves.ssh = {
        port = 22;
        target = config.dotfiles.ssh.userServer.address;
      };
    };
    terminal.rex.server = {
      enable = true;
      hostName = "${hostName}-rex";
    };
  };
}
