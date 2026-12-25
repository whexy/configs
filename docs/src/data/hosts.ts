export type Cap = "base" | "dev" | "headless-mac" | "gui" | "sysadmin";

export interface Host {
  /** Display name (flake target where applicable). */
  label: string;
  /** Hardware / role note shown on fleet cards. */
  hardware: string;
  caps: Cap[];
  /** Command shown in the builder. */
  cmd: string;
  nhCmd?: string;
  /** One-liner rendered under the command. */
  note: string;
}

export interface Category {
  label: string;
  hosts: Host[];
}

const flake = "github:whexy/dotfiles";
const nixos = (host: string) => ({
  cmd: `sudo nixos-rebuild switch --flake ${flake}#${host}`,
  nhCmd: `nh os switch --hostname ${host} ${flake}`,
});
const darwin = (host: string) => ({
  cmd: `sudo darwin-rebuild switch --flake ${flake}#${host}`,
  nhCmd: `nh darwin switch --hostname ${host} ${flake}`,
});
const home = (target: string) => ({
  cmd: `home-manager switch --flake ${flake}#${target}`,
  nhCmd: `nh home switch ${flake} --no-nom -c ${target} -b backup`,
});

export const categories: Category[] = [
  {
    label: "NixOS",
    hosts: [
      {
        label: "ellison",
        hardware: "home workstation",
        caps: ["base", "dev", "gui"],
        ...nixos("ellison"),
        note: "Home workstation. The daily driver. Gaming included.",
      },
      {
        label: "seeley",
        hardware: "lab desktop",
        caps: ["base", "dev"],
        ...nixos("seeley"),
        note: "Lab desktop that mostly serves as a headless server.",
      },
      {
        label: "mudd",
        hardware: "lab VM",
        caps: ["base", "dev"],
        ...nixos("mudd"),
        note: "Lab development VM.",
      },
      {
        label: "zoozve",
        hardware: "Incus VM",
        caps: ["base", "dev"],
        ...nixos("zoozve"),
        note: "Incus development VM with an encrypted root disk and guest agent.",
      },
      {
        label: "phobos",
        hardware: "Incus VM",
        caps: ["base", "dev"],
        ...nixos("phobos"),
        note: "Incus VM with LUKS-encrypted root and guest agent.",
      },
      {
        label: "neith",
        hardware: "Incus container",
        caps: ["base", "dev"],
        ...nixos("neith"),
        note: "Incus system container for development.",
      },
      {
        label: "deimos",
        hardware: "Incus container",
        caps: ["base", "dev"],
        ...nixos("deimos"),
        note: "Incus system container on mars.",
      },
      {
        label: "wsl",
        hardware: "NixOS-WSL",
        caps: ["base", "dev"],
        ...nixos("wsl"),
        note: "NixOS under WSL on Windows.",
      },
    ],
  },
  {
    label: "macOS",
    hosts: [
      {
        label: "chicago",
        hardware: "MacBook Pro",
        caps: ["base", "dev", "gui"],
        ...darwin("chicago"),
        note: "MacBook Pro via nix-darwin.",
      },
      {
        label: "sheridan",
        hardware: "Mac Mini",
        caps: ["base", "headless-mac", "gui"],
        ...darwin("sheridan"),
        note: "Mac Mini desktop via nix-darwin. Never sleeps.",
      },
    ],
  },
  {
    label: "Home Manager",
    hosts: [
      {
        label: "venus",
        hardware: "wenxuan @ /home/wenxuan",
        caps: ["base", "dev"],
        ...home("wenxuan@venus"),
        note: "Standalone Home Manager on venus.",
      },
      {
        label: "mars",
        hardware: "wenxuan @ /data/wenxuan",
        caps: ["base", "dev"],
        ...home("wenxuan@mars"),
        note: "Standalone Home Manager on mars.",
      },
      {
        label: "b3srv0",
        hardware: "root @ /root",
        caps: ["base", "sysadmin"],
        ...home("root@b3srv0"),
        note: "Root profile on the b3srv0 server, with AI agents.",
      },
      {
        label: "nas",
        hardware: "root @ /root",
        caps: ["base", "sysadmin"],
        ...home("root@nas"),
        note: "Root profile on the Proxmox host, with AI agents.",
      },
    ],
  },
  {
    label: "Images",
    hosts: [
      {
        label: "WSL tarball",
        hardware: "NixOS-WSL importable tarball",
        caps: ["base", "dev"],
        cmd: "just build-wsl",
        note: "Import with: wsl --import NixOS <path> result/wsl/nixos.wsl",
      },
      {
        label: "zoozve image",
        hardware: "Encrypted Incus image",
        caps: ["base", "dev"],
        cmd: "just build-incus-vm zoozve",
        note: "LUKS-encrypted qcow2 + Incus metadata. Import with incus image import.",
      },
      {
        label: "phobos image",
        hardware: "Encrypted Incus image",
        caps: ["base", "dev"],
        cmd: "just build-incus-vm phobos",
        note: "LUKS-encrypted qcow2 + Incus metadata. Import with incus image import.",
      },
      {
        label: "neith image",
        hardware: "Incus container image",
        caps: ["base", "dev"],
        cmd: "just build-incus-container neith",
        note: "Rootfs + Incus metadata tarballs. Import with incus image import.",
      },
      {
        label: "deimos image",
        hardware: "Incus container image",
        caps: ["base", "dev"],
        cmd: "just build-incus-container deimos",
        note: "Rootfs + Incus metadata tarballs. Import with incus image import.",
      },
    ],
  },
];

export const capNotes: Record<Cap, string> = {
  base: "The floor every machine stands on. zsh, tmux, neovim, btop — nothing more, nothing less.",
  dev: "The full development environment. Fancy NeoVim, LSPs, linters, formatters, direnv, agents.",
  "headless-mac":
    "Unattended Macs agents work on. Simulators and iOS releases; whatever macOS and Xcode ship stays theirs.",
  gui: "Desktop environments. ghostty, firefox, niri, fonts — plus dock, finder and Touch ID on macOS.",
  sysadmin:
    "Root profiles on servers. Inspection and network tools, kubectl, agents.",
};

export const stack: { name: string; note: string }[] = [
  { name: "neovim", note: "editor, heavily configured" },
  { name: "tmux", note: "terminal multiplexer" },
  { name: "zsh", note: "shell" },
  { name: "ghostty", note: "terminal emulator" },
  { name: "niri", note: "scrollable-tiling wayland compositor" },
  { name: "vicinae", note: "launcher, clipboard history and command palette" },
  { name: "eww", note: "status bar" },
  { name: "sketchybar", note: "status bar for macOS" },
  { name: "aerospace", note: "tiling wm for macOS" },
  { name: "paneru", note: "tiling wm for macOS, experimental" },
  { name: "karabiner", note: "keyboard remapping" },
  { name: "firefox", note: "browser, policies included" },
  { name: "beszel", note: "fleet monitoring" },
  { name: "agenix", note: "age-encrypted secrets" },
  { name: "disko", note: "declarative disk partitioning" },
  { name: "blueprint", note: "flake structure, zero boilerplate" },
  { name: "treefmt", note: "one formatter to rule them all" },
  { name: "nix-index-database", note: "comma for everything" },
  { name: "llm-agents", note: "opencode, claude-code & codex, pinned" },
];

/** Commands cycled through in the hero terminal. */
export const heroCommands: string[] = [
  nixos("ellison").cmd,
  darwin("chicago").cmd,
  home("wenxuan@mars").cmd,
];
