{ config, lib, ... }:
let
  inherit (config.dotfiles.ssh) knownHosts;
  cfg = config.dotfiles.ssh.server;
in
{
  config = {
    dotfiles.network.wslServe.ssh =
      lib.mkIf
        (
          config.dotfiles.platform.wsl.enable
          && config.dotfiles.network.tailscale.enable
          && config.services.openssh.enable
        )
        {
          port = 22;
          target = "127.0.0.1:${toString (lib.head config.services.openssh.ports)}";
        };

    # From https://api.github.com/meta. RSA alone: Ed25519 and ECDSA signatures
    # are easy to forge from 2027-04-03.
    programs.ssh.knownHosts = lib.mkIf knownHosts.github.enable {
      "github.com".publicKey =
        "ssh-rsa AAAAB3NzaC1yc2EAAAADAQABAAABgQCj7ndNxQowgcQnjshcLrqPEiiphnt+VTTvDP6mHBL9j1aNUkY4Ue1gvwnGLVlOhGeYrnZaMgRK6+PKCUXaDbC7qtbW8gIkhL7aGCsOr/C56SJMy/BCZfxd1nWzAOxSDPgVsmerOBYfNqltV9/hWCqBywINIR+5dIg6JTJ72pcEpEjcYgXkE2YEFXV1JHnsKgbLWNlhScqb2UmyRkQyytRLtL+38TGxkxCflmO+5Z8CSSNY7GidjMIZ7Q4zMjA2n1nGrlTDkzwDCsw+wqFPGQA179cnfGWOWRVruj16z6XyvxvjJwbz0wQZ75XK5tKSb7FNyeIEs4TT4jk+S4dhPeAUC5y+bDYirYgM4GC7uEnztnZyaVWQ7B381AK4Qdrwt51ZqExKbQpTUNn+EjqoTwvqNj4kqx5QUCI0ThS/YkOxJCXmPUWZbhjpCg56i+2aB6CmK2JGhn57K5mj0MNdBXA4/WnwH6XoPWJzK5Nyu2zB3nAZp+S5hpQs+p1vN1/wsjk=";
    };

    services.openssh = lib.mkIf cfg.enable {
      enable = true;
      settings = lib.mkMerge [
        # Drop a session whose client stopped answering, such as a suspended
        # laptop, after about 90 s rather than whenever TCP gives up. Its
        # forwarded agent socket goes with it, so the agent router falls back
        # to a live agent and requests relayed to it end.
        {
          ClientAliveInterval = 30;
          ClientAliveCountMax = 3;
        }
        # Ed25519 and ECDSA signatures, and RSA under 3072 bits, are easy to
        # forge from 2027-04-03.
        {
          PubkeyAcceptedAlgorithms = "ssh-mldsa44-ed25519,rsa-sha2-512,rsa-sha2-256";
          RequiredRSASize = 3072;
        }
        {
          PermitRootLogin = "no";
          PasswordAuthentication = false;
          KbdInteractiveAuthentication = false;
        }
      ];
    };
  };
}
