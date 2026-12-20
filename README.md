<div align="center">

<picture> <img alt="NixOS logo"
    src="https://raw.githubusercontent.com/NixOS/nixos-artwork/refs/heads/master/logo/nix-snowflake-colours.svg"
    width="80"> </picture>

# Dotfiles

[![NixOS](https://img.shields.io/badge/NixOS-5277C3?style=for-the-badge&logo=nixos&logoColor=white)](https://nixos.org)
[![macOS](https://img.shields.io/badge/macOS-000000?style=for-the-badge&logo=apple&logoColor=white)](https://nix-darwin.com)
[![Home
Manager](https://img.shields.io/badge/Home%20Manager-5277C3?style=for-the-badge&logo=nixos&logoColor=white)](https://github.com/nix-community/home-manager)
[![Tailscale](https://img.shields.io/badge/Tailscale-000000?style=for-the-badge&logo=tailscale&logoColor=white)](https://tailscale.com)

<picture> <img alt="NixOS desktop"
    src="docs/dotfiles_nixOS.png"
    width="700"> </picture>

<picture> <img alt="macOS desktop"
    src="docs/dotfiles_macOS.png"
    width="700"> </picture>

</div>

My personal Nix configuration for all my machines: NixOS, Macs, WSL.

### Layout

The flake is built on [blueprint](https://github.com/numtide/blueprint), so
hosts and users are discovered from the directory layout. Custom host helpers
wire in caps, host metadata, platform packages, and Home Manager for each
integrated user.

### Capabilities and Features

Caps are preset modules that assign feature options. A host picks its caps and
then overrides individual options where needed.

Look up a setting by the feature it controls. [Host modules](modules/hosts)
configure the machine and [Home Manager modules](modules/home) configure
each user. Start with the feature's `default.nix` for its options. Host
modules keep platform-specific settings in `nixos.nix` and `darwin.nix`.

For example, [the host agents module](modules/hosts/agents) installs Claude
Code's managed settings, while [the home agents module](modules/home/agents)
configures the user's tools. Both read the [same rules](lib/agent-policy.nix).
[Terminal](modules/hosts/terminal) owns Rex's server and asks
[network](modules/hosts/network) to forward its port on WSL.

### Secrets and Remote access

Secrets are age-encrypted with agenix and only decrypted on the hosts that need
them.

Tailscale on everything, so I can safely expose services in private network.

### Automation

Woodpecker CI runs the pre-commit checks (treefmt, statix, nil, deadnix) and
evaluates configurations on every push to master.

Nightly, a GitHub App bot updates every `flake.lock` input and every package
that pins an upstream release, in one commit. The bot runs the same checks
before it pushes.

The [auto-upgrade daemon](packages/dotfiles-upgraded) follows successful CI
runs. Enable `dotfiles.autoUpgrade` on the host or in a standalone home.
